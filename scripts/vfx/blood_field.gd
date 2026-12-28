class_name BloodField
extends MeshInstance3D
## The blood that lies in the world (spec v2.9 3): on the ground, walls,
## roofs, rubble, wrecks. What is kept is a list of marks (how each landing,
## run, pool or smear came about), only ever added to: nothing is deleted.
## Its picture is an atlas on the GPU of 8 m tiles, one per stained face of a
## brick of the world, which shaders/blood_field.glsl paints from the marks;
## this quad over the whole screen lays it over whatever is solid there
## (blood_overlay.gdshader). A tile that gives way to a nearer one is painted
## again from its marks when the eye comes back. All in map coordinates.

enum Kind { SPLAT, RUN, POOL, SMEAR }

const BRICK: float = 8.0  ## m; also in the overlay
const LIFT := Vector3(0.0, 4.0, 0.0)  ## m the bricks stand lower than the ground, which else lay on the border of two; also there
const TEXELS: int = 64  ## a tile's side, one of them on each edge shared with the next
const INNER: int = 62
const SIDE: int = 64  ## tiles along the atlas
const BOOK: int = 128  ## the book of tiles is a hash table BOOK x BOOK, a quarter full at most
const FLOATS: int = 20  ## a mark's
const TILES_A_FRAME: int = 128
const MARKS_A_FRAME: int = 1536
const NEAR: float = 420.0  ## m within which a tile that had to give way comes back
const LOOKS_A_FRAME: int = 400  ## faces without a tile asked whether they are near again
## The faces' axes, and which way a tile's texels run on them.
const AXES: Array[Vector3] = [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]
const RIGHTS: Array[Vector3] = [Vector3.RIGHT, Vector3.BACK, Vector3.BACK, Vector3.RIGHT, Vector3.RIGHT]
const DOWNS: Array[Vector3] = [Vector3.BACK, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]

var marks := PackedFloat32Array()
var time: float = 100.0  ## (what came at 0 is dry)
var _on: Dictionary[int, PackedInt32Array] = {}  ## a brick's face -> its marks
var _slots: Dictionary[int, int] = {}  ## -> its tile, while it has one
var _due: Dictionary[int, PackedInt32Array] = {}  ## -> marks still to be painted
var _blank: Dictionary[int, bool] = {}  ## tiles that start afresh
var _free := PackedInt32Array()
var _away: Dictionary[int, bool] = {}  ## faces whose tile another has
var _asked: Array[int] = []  ## those the round is on that asks which of them are near again
var _next: int = 0  ## where it is
var _near: Array[Vector2] = []  ## what it found: how far, which
var _farthest: Array[int] = []  ## the next tiles to give way, the farthest last
var _from := Vector3.INF  ## as seen from here
var _table: Image = null
var _table_tex: ImageTexture = null
var _turned: bool = false  ## the book changed
var _mat := ShaderMaterial.new()

var _rd: RenderingDevice = null  ## null without a renderer: only the marks are kept
var _shader := RID()
var _pipeline := RID()
var _buffer := RID()
var _atlas := RID()
var _set := RID()
var _shown: Texture2DRD = null


func _init() -> void:
	name = "Blood"
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	mesh = quad
	custom_aabb = AABB(Vector3.ONE * -2.0e4, Vector3.ONE * 4.0e4)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visible = false
	_table = Image.create_empty(BOOK, BOOK, false, Image.FORMAT_RGBAF)
	_table_tex = ImageTexture.create_from_image(_table)
	var f: FluidProfile = FluidProfile.get_profile(&"blood")
	_mat.shader = load("res://shaders/blood_overlay.gdshader") as Shader
	_mat.render_priority = -100  # under smoke, fire and glass
	for c: StringName in [&"fresh", &"venous", &"dried"]:
		_mat.set_shader_parameter(c, f.get(c))
	_mat.set_shader_parameter(&"times", Vector2(f.venous_time, f.dry_time))
	_mat.set_shader_parameter(&"book", _table_tex)
	material_override = _mat
	_rd = RenderingServer.get_rendering_device()
	if _rd:
		_shown = Texture2DRD.new()
		RenderingServer.call_on_render_thread(_make)
		_mat.set_shader_parameter(&"atlas", _shown)
	_empty()


func _exit_tree() -> void:
	if _rd:
		_mat.set_shader_parameter(&"atlas", null)
		RenderingServer.call_on_render_thread(_give_back)
		_rd = null


func _empty() -> void:
	marks.clear()
	_on.clear()
	_slots.clear()
	_due.clear()
	_blank.clear()
	_away.clear()
	_asked.clear()
	_near.clear()
	_next = 0
	_farthest.clear()
	_free.resize(SIDE * SIDE)
	for i: int in SIDE * SIDE:
		_free[i] = SIDE * SIDE - 1 - i
	_table.fill(Color(0.0, 0.0, 0.0, 0.0))
	_turned = true


## Mission end: its blood goes with it.
func clear() -> void:
	_empty()
	visible = false


func count() -> int:
	@warning_ignore("integer_division")
	return marks.size() / FLOATS


## Leaves a mark at `at` (scene) on a surface with normal `up`; `way`: which
## way it went. `slant`: 1 over the sine of the angle it came in at. `size`: a
## drop's radius, or half a run's or smear's width (m). `a`, `b`, `c`: see
## blood_field.glsl. `reach`: how far (m) off that plane still counts as the
## same surface. `wide`: how far (m) round `at` it can show. Its number.
func mark(kind: Kind, at: Vector3, up: Vector3, way: Vector3, slant: float, size: float, spread: float, seed_of: int,
		a: float, b: float, c: float, reach: float, wide: float) -> int:
	way = way.slide(up)
	way = way.normalized() if way.length_squared() > 1.0e-6 else up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.BACK).normalized()
	at += WorldOrigin.offset
	var id: int = count()
	marks.append_array([at.x, at.y, at.z, float(kind), up.x, up.y, up.z, reach, way.x, way.y, way.z, slant,
		size, spread, float(seed_of), time, a, b, c, 0.0])
	_cover(id, wide)
	return id


## A run or pool goes on: `a` its length or radius now, `done` once it rests.
func grow(id: int, a: float, done: bool, wide: float) -> void:
	marks[id * FLOATS + 15] = time
	marks[id * FLOATS + 16] = a
	if marks[id * FLOATS + 3] == float(Kind.RUN):
		marks[id * FLOATS + 18] = 1.0 if done else 0.0
	_cover(id, wide)


## Which faces of which bricks a mark shows on: a box round it (along a run:
## round its whole length), and the next one too where the surface runs along
## their border.
func _cover(id: int, wide: float) -> void:
	var o: int = id * FLOATS
	var at := Vector3(marks[o], marks[o + 1], marks[o + 2]) + LIFT
	var up := Vector3(marks[o + 4], marks[o + 5], marks[o + 6])
	var way := Vector3(marks[o + 8], marks[o + 9], marks[o + 10])
	var reach: float = minf(marks[o + 7], 1.5)
	var kind: int = int(marks[o + 3])
	var to: Vector3 = at + way * marks[o + 16] if kind == Kind.RUN or kind == Kind.SMEAR else at
	var round_it: Vector3 = Vector3.ONE * (wide + BRICK / INNER)
	for face: int in 5:
		var axis: Vector3 = AXES[face]
		if up.dot(axis) < 0.35:
			continue
		var thin: Vector3 = round_it * (Vector3.ONE - axis.abs()) + axis.abs() * minf(reach + wide * sqrt(maxf(1.0 - up.dot(axis) ** 2, 0.0)), wide + 1.5)
		var lo := Vector3i(((at.min(to) - thin) / BRICK).floor())
		var hi := Vector3i(((at.max(to) + thin) / BRICK).floor())
		for x: int in range(lo.x, hi.x + 1):
			for y: int in range(lo.y, hi.y + 1):
				for z: int in range(lo.z, hi.z + 1):
					_put(key(Vector3i(x, y, z), face), id)


static func key(b: Vector3i, face: int) -> int:
	return (((b.x + 512) + 1024 * (b.z + 512)) << 12) | ((b.y + 16) * 8 + face)


func _put(k: int, id: int) -> void:
	var there: PackedInt32Array = _on.get(k, PackedInt32Array())
	if not there.has(id):
		there.append(id)
		_on[k] = there
	if not _slots.has(k):
		if _away.has(k):
			return  # painted with all the others once it is back
		if not _take_tile(k):
			_away[k] = true
			return
	var due: PackedInt32Array = _due.get(k, PackedInt32Array())
	if not due.has(id):
		due.append(id)
		_due[k] = due


func _take_tile(k: int) -> bool:
	if _free.is_empty():
		_make_room()
	if _free.is_empty():
		return false
	_slots[k] = _free[-1]
	_free.remove_at(_free.size() - 1)
	_blank[k] = true
	_write(k, _slots[k])
	return true


## The farthest tiles give way, a few at a time, none nearer than `beyond` (m, squared).
func _make_room(beyond: float = 0.0) -> void:
	var eye: Vector3 = _eye()
	if _farthest.is_empty() or eye.distance_squared_to(_from) > BRICK * BRICK * 64.0:
		_farthest.clear()  # sorted once for the next 512 of them: it takes milliseconds
		_from = eye
		var far: Array[Vector2] = []  # how far, which
		var keys: Array[int] = _slots.keys()
		for i: int in keys.size():
			far.append(Vector2(middle(keys[i]).distance_squared_to(eye), i))
		far.sort()
		for f: Vector2 in far.slice(-512):
			_farthest.append(keys[int(f.y)])
	for i: int in mini(_farthest.size(), 64):
		var k: int = _farthest.pop_back()
		if not _slots.has(k) or middle(k).distance_squared_to(eye) <= beyond:
			continue
		_free.append(_slots[k])
		_slots.erase(k)
		_due.erase(k)
		_blank.erase(k)
		_away[k] = true
		_write(k, -2)


## Tiles that had to give way come back once the eye is near them again, the
## nearest first, in place of others at least half as far again. A frame asks
## only so many of them: a long fight leaves tens of thousands behind.
func _bring_back() -> void:
	var eye: Vector3 = _eye()
	if _next == 0:
		_asked = _away.keys()
	var to: int = mini(_next + LOOKS_A_FRAME, _asked.size())
	for i: int in range(_next, to):
		var d: float = middle(_asked[i]).distance_squared_to(eye)
		if d < NEAR * NEAR:
			_near.append(Vector2(d, i))
	_next = to
	if to < _asked.size():
		return
	_near.sort()
	for e: Vector2 in _near.slice(0, 64):
		if _free.is_empty():
			_make_room(maxf(e.x * 2.25, BRICK * BRICK * 9.0))
		if _free.is_empty():
			break
		var k: int = _asked[int(e.y)]
		if _away.erase(k) and _take_tile(k):
			_due[k] = _on[k].duplicate()
	_near.clear()
	_next = 0


func _eye() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	return (cam.global_position if cam else Vector3.ZERO) + WorldOrigin.offset


## The middle of the brick a key is of (map).
static func middle(k: int) -> Vector3:
	var ground: int = k >> 12
	var high: int = k & 4095
	@warning_ignore("integer_division")
	return (Vector3(ground % 1024 - 512, (high >> 3) - 16, ground / 1024 - 512) + Vector3.ONE * 0.5) * BRICK - LIFT


## The hash both the shaders and BloodGouts use (blood_shapes.gdshaderinc).
static func scramble(x: int) -> int:
	x = (x * 747796405 + 2891336453) & 0xFFFFFFFF
	x = (((x >> ((x >> 28) + 4)) ^ x) * 277803737) & 0xFFFFFFFF
	return (x >> 22) ^ x


## Where a face stands in the book: its own place, or the first free one.
func _place(k: int) -> Vector2i:
	var ground: int = k >> 12
	var high: int = k & 4095
	var h: int = scramble(ground ^ ((high << 20) & 0xFFFFFFFF))
	var open := Vector2i(-1, -1)
	for i: int in BOOK * BOOK:
		var at := Vector2i(h & 127, (h >> 7) & 127)
		var e: Color = _table.get_pixelv(at)
		if e.r == float(ground) and e.g == float(high) and e.b != 0.0:
			return at
		if e.b <= 0.0 and open.x < 0:
			open = at
		if e.b == 0.0:
			return open
		h += 1
	return open


## `tile` -2: it has none for now, but what stands behind it is still found.
func _write(k: int, tile: int) -> void:
	_table.set_pixelv(_place(k), Color(float(k >> 12) if tile >= 0 else -1.0, float(k & 4095), float(tile + 1), 0.0))
	_turned = true


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"blood_field.process", probe_t0)


func _probed_process(delta: float) -> void:
	time += delta
	RenderingServer.global_shader_parameter_set(&"blood_now", time)
	visible = not _slots.is_empty() and Settings.gore != Settings.Gore.OFF
	if not _away.is_empty():
		_bring_back()
	if _turned:
		_turned = false
		_table_tex.update(_table)
	if visible:
		_mat.set_shader_parameter(&"now", time)
		_mat.set_shader_parameter(&"origin", WorldOrigin.offset)
	if not _due.is_empty():
		_paint()


## This frame's share of what is to be painted goes to the GPU.
func _paint() -> void:
	var jobs: Array[PackedByteArray] = []
	var data := PackedFloat32Array()
	for k: int in _due.keys():
		@warning_ignore("integer_division")
		var room: int = MARKS_A_FRAME - data.size() / FLOATS
		if jobs.size() >= TILES_A_FRAME or room <= 0:
			break
		var ids: PackedInt32Array = _due[k]
		var n: int = mini(ids.size(), room)
		jobs.append(_job(k, data, ids.slice(0, n)))
		if n < ids.size():
			_due[k] = ids.slice(n)
		else:
			_due.erase(k)
		_blank.erase(k)
	if _rd:
		RenderingServer.call_on_render_thread(_run.bind(jobs, data.to_byte_array()))


func _job(k: int, data: PackedFloat32Array, ids: PackedInt32Array) -> PackedByteArray:
	var tile: int = _slots[k]
	var face: int = (k & 4095) % 8
	var texel: float = BRICK / INNER
	var corner: Vector3 = middle(k) - Vector3.ONE * BRICK * 0.5 - (RIGHTS[face] + DOWNS[face]) * texel * 0.5
	@warning_ignore("integer_division")
	var push: PackedByteArray = PackedInt32Array([tile % SIDE * TEXELS, tile / SIDE * TEXELS, data.size() / FLOATS, ids.size()]).to_byte_array()
	var r: Vector3 = RIGHTS[face] * texel
	var d: Vector3 = DOWNS[face] * texel
	var a: Vector3 = AXES[face].abs()
	push.append_array(PackedFloat32Array([corner.x, corner.y, corner.z, texel, r.x, r.y, r.z, 0.0, d.x, d.y, d.z, 0.0,
		a.x, a.y, a.z, 1.0 if _blank.has(k) else 0.0]).to_byte_array())
	for id: int in ids:
		data.append_array(marks.slice(id * FLOATS, (id + 1) * FLOATS))
	return push


# --- on the render thread ---------------------------------------------------------

func _make() -> void:
	_shader = _rd.shader_create_from_spirv((load("res://shaders/blood_field.glsl") as RDShaderFile).get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	_buffer = _rd.storage_buffer_create(MARKS_A_FRAME * FLOATS * 4)
	var f := RDTextureFormat.new()
	f.width = TEXELS * SIDE
	f.height = TEXELS * SIDE
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	_atlas = _rd.texture_create(f, RDTextureView.new())
	var uniforms: Array[RDUniform] = []
	for b: int in 2:
		var u := RDUniform.new()
		u.binding = b
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER if b == 1 else RenderingDevice.UNIFORM_TYPE_IMAGE
		u.add_id(_buffer if b == 1 else _atlas)
		uniforms.append(u)
	_set = _rd.uniform_set_create(uniforms, _shader, 0)
	_shown.texture_rd_rid = _atlas


func _run(jobs: Array[PackedByteArray], data: PackedByteArray) -> void:
	if not _set.is_valid():
		return
	_rd.buffer_update(_buffer, 0, data.size(), data)
	var list: int = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _set, 0)
	for push: PackedByteArray in jobs:  # each has a tile of its own
		_rd.compute_list_set_push_constant(list, push, push.size())
		_rd.compute_list_dispatch(list, TEXELS >> 3, TEXELS >> 3, 1)
	_rd.compute_list_end()


func _give_back() -> void:
	var rd: RenderingDevice = RenderingServer.get_rendering_device()
	_shown.texture_rd_rid = RID()
	for rid: RID in [_atlas, _buffer, _shader] as Array[RID]:  # the set and the pipeline go with them
		rd.free_rid(rid)
	_set = RID()
