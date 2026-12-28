class_name StainLayer
extends Node3D
## Permanent ground stains (spec v2.3 5.6). A decal leaving VfxManager's
## live pool on the ground is painted into its 256 m tile's stain map
## (RGBA8, colour over alpha, `res` px) instead of being dropped; a tile is
## a quad just above the ground wearing stain_tile.gdshader. Only stained
## tiles exist. A tile in a streamed-out chunk is packed (compressed) and
## comes back byte for byte. Past `budget_bytes` the farthest tile at the
## highest resolution is halved (never dropped). Sits at -WorldOrigin.offset
## (VfxManager moves it on origin shifts), so its space is map space.

const TILE: float = 256.0
const BRUSH: int = 128  ## px: brushes are cached at this size
const MAX_SIZE: float = 96.0  ## m: the biggest footprint one paint covers
const SHADER: Shader = preload("res://shaders/stain_tile.gdshader")
const LIFT: float = 0.05  ## m above the ground
const UPLOAD_GAP: float = 0.25  ## s between uploads of one tile

class Tile:
	var key := Vector2i.ZERO
	var res: int = 0
	var image: Image = null
	var tex: ImageTexture = null
	var mesh: MeshInstance3D = null
	var packed := PackedByteArray()
	var dirty: bool = false
	var uploaded: float = -INF


var res: int = 512
var budget_bytes: int = 256 * 1024 * 1024
var quad: Mesh = null  ## a 1 x 1 m plane (VfxManager's)
## Map chunk size when streaming; 0: every tile is in.
var chunk_size: float = 0.0
var painted: int = 0
var _tiles: Dictionary = {}  ## Vector2i -> Tile
var _brushes: Dictionary = {}  ## "path|tint" -> Image
var _loaded: Dictionary = {}  ## chunk -> true while streamed in
var _time: float = 0.0


## Paints `tex` tinted by `tint` over a size.x by size.y m footprint centred
## on `world` (global) whose x side runs along `along` (turned to the
## nearest quarter: brushes are a few texels wide at this resolution).
func paint(world: Vector3, size: Vector2, tex: Texture2D, tint: Color, along: Vector3 = Vector3.RIGHT) -> void:
	if tex == null or quad == null:
		return
	position = -WorldOrigin.offset  # local = map coordinates, whatever set the offset
	var p: Vector3 = to_local(world)
	size = size.min(Vector2(MAX_SIZE, MAX_SIZE))  # cost goes with texels: a 500 m brush stalls ~0.8 s
	var quarter: int = posmod(roundi(atan2(along.z, along.x) / (PI * 0.5)), 4)
	var brush: Image = brush_of(tex, tint)
	var r: float = maxf(size.x, size.y) * 0.5  # either way round
	var lo: Vector2i = _key(Vector2(p.x - r, p.z - r))
	var hi: Vector2i = _key(Vector2(p.x + r, p.z + r))
	for x: int in range(lo.x, hi.x + 1):
		for z: int in range(lo.y, hi.y + 1):
			_paint_tile(_tile(Vector2i(x, z)), Vector2(p.x, p.z), size, brush, quarter)
	painted += 1


func _key(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


func _tile(k: Vector2i) -> Tile:
	var t: Tile = _tiles.get(k) as Tile
	if t == null:
		t = Tile.new()
		t.key = k
		t.res = res
		t.image = Image.create_empty(res, res, false, Image.FORMAT_RGBA8)
		_tiles[k] = t
		_enforce_budget()
	if not t.packed.is_empty():
		_unpack(t)
	return t


func _paint_tile(t: Tile, centre: Vector2, size: Vector2, brush: Image, quarter: int) -> void:
	var texel: float = TILE / float(t.res)
	var b: Image = brush.duplicate() as Image
	var w: int = maxi(roundi(size.x / texel), 2)
	var h: int = maxi(roundi(size.y / texel), 2)
	if quarter % 2 == 1:
		var s: int = w
		w = h
		h = s
	if quarter == 1:
		b.rotate_90(CLOCKWISE)
	elif quarter == 2:
		b.rotate_180()
	elif quarter == 3:
		b.rotate_90(COUNTERCLOCKWISE)
	b.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var origin: Vector2 = Vector2(t.key) * TILE
	var at := Vector2i(roundi((centre.x - origin.x) / texel) - (w >> 1), roundi((centre.y - origin.y) / texel) - (h >> 1))
	t.image.blend_rect(b, Rect2i(0, 0, w, h), at)
	t.dirty = true
	set_process(true)


## A brush: the texture decompressed at BRUSH px, tinted.
func brush_of(tex: Texture2D, tint: Color) -> Image:
	var key: String = "%s|%s" % [tex.resource_path if tex.resource_path != "" else str(tex.get_rid()), tint.to_html()]
	if _brushes.has(key):
		return _brushes[key] as Image
	var src: Image = tex.get_image()
	if src == null:  # no texture data (headless): a solid square brush
		var solid := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
		solid.fill(tint)
		_brushes[key] = solid
		return solid
	var img: Image = src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	var aspect: float = float(img.get_width()) / float(img.get_height())
	img.resize(BRUSH if aspect >= 1.0 else maxi(roundi(BRUSH * aspect), 1), BRUSH if aspect <= 1.0 else maxi(roundi(BRUSH / aspect), 1), Image.INTERPOLATE_BILINEAR)
	for y: int in img.get_height():
		for x: int in img.get_width():
			img.set_pixel(x, y, img.get_pixel(x, y) * tint)
	_brushes[key] = img
	return img


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"stain_layer.process", probe_t0)


## One dirty tile a frame goes up to the GPU (each at most every UPLOAD_GAP).
func _probed_process(delta: float) -> void:
	_time += delta
	position = -WorldOrigin.offset
	var waiting: bool = false
	for t: Tile in _tiles.values():
		if not t.dirty or not t.packed.is_empty():
			continue
		if _time - t.uploaded < UPLOAD_GAP:
			waiting = true
			continue
		_upload(t)
		return
	set_process(waiting)


func _upload(t: Tile) -> void:
	t.dirty = false
	t.uploaded = _time
	var up: Image = t.image.duplicate() as Image
	up.generate_mipmaps()
	if t.tex == null or t.tex.get_width() != t.res:
		t.tex = ImageTexture.create_from_image(up)
	else:
		t.tex.update(up)
	if t.mesh == null:
		var m := MeshInstance3D.new()
		m.name = "Stain_%d_%d" % [t.key.x, t.key.y]
		m.mesh = quad
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.layers = Layers.RENDER_WORLD
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		m.material_override = mat
		m.position = Vector3((float(t.key.x) + 0.5) * TILE, LIFT, (float(t.key.y) + 0.5) * TILE)
		m.scale = Vector3(TILE, 1.0, TILE)
		add_child(m)
		t.mesh = m
	(t.mesh.material_override as ShaderMaterial).set_shader_parameter(&"stain", t.tex)


## Uploads every dirty tile now (a test, a capture).
func flush() -> void:
	for t: Tile in _tiles.values():
		if t.dirty and t.packed.is_empty():
			_upload(t)


func tile_count() -> int:
	return _tiles.size()


func bytes() -> int:
	var n: int = 0
	for t: Tile in _tiles.values():
		n += t.packed.size() if not t.packed.is_empty() else t.res * t.res * 4
	return n


## The stain map's hash (packed or not); 0 when the tile has none.
func hash_tile(k: Vector2i) -> int:
	var t: Tile = _tiles.get(k) as Tile
	if t == null:
		return 0
	if not t.packed.is_empty():
		return hash(t.packed.decompress(t.res * t.res * 4, FileAccess.COMPRESSION_ZSTD))
	return hash(t.image.get_data())


## Spec 5.6: over budget, the farthest tile at the highest resolution halves.
func _enforce_budget() -> void:
	while bytes() > budget_bytes:
		var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
		var eye: Vector3 = to_local(cam.global_position) if cam else Vector3.ZERO
		var worst: Tile = null
		for t: Tile in _tiles.values():
			if t.packed.is_empty() and t.res > 64 and (worst == null or t.res > worst.res or (t.res == worst.res and _far(t, eye) > _far(worst, eye))):
				worst = t
		if worst == null:
			return
		worst.res = worst.res >> 1
		worst.image.resize(worst.res, worst.res, Image.INTERPOLATE_BILINEAR)
		worst.dirty = true


static func _far(t: Tile, eye: Vector3) -> float:
	return ((Vector2(t.key) + Vector2(0.5, 0.5)) * TILE).distance_to(Vector2(eye.x, eye.z))


# --- streaming (spec 5.5) ---------------------------------------------------------------

func stream_in(chunk: Vector2i) -> void:
	_loaded[chunk] = true
	var t: Tile = _tiles.get(_chunk_tile(chunk)) as Tile
	if t != null and not t.packed.is_empty():
		_unpack(t)


func stream_out(chunk: Vector2i) -> void:
	_loaded.erase(chunk)
	var t: Tile = _tiles.get(_chunk_tile(chunk)) as Tile
	if t == null or not t.packed.is_empty():
		return
	t.packed = t.image.get_data().compress(FileAccess.COMPRESSION_ZSTD)
	t.image = null
	t.tex = null
	if t.mesh:
		t.mesh.queue_free()
		t.mesh = null


## Tiles and chunks are both 256 m (WorldLayout.chunk_size).
func _chunk_tile(chunk: Vector2i) -> Vector2i:
	return chunk


func _unpack(t: Tile) -> void:
	t.image = Image.create_from_data(t.res, t.res, false, Image.FORMAT_RGBA8, t.packed.decompress(t.res * t.res * 4, FileAccess.COMPRESSION_ZSTD))
	t.packed = PackedByteArray()
	t.dirty = true
	set_process(true)


## Mission end: the mission's stains go with it (spec 5.1).
func clear() -> void:
	for t: Tile in _tiles.values():
		if t.mesh:
			t.mesh.queue_free()
	_tiles.clear()
	_loaded.clear()
	painted = 0
