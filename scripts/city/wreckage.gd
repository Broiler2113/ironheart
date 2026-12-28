class_name Wreckage
extends Node3D
## Spec v2.8: what is broken of a building, in its own fragments
## (FractureSet): what still stands of a damaged cell, and what came off, on
## its way or lying for good where it fell. A fragment's whole flight follows
## from the numbers its cell's instance keeps (shaders/wreck.gdshaderinc), so
## a lying ruin costs nothing but its drawing. Nothing here is ever deleted.

const ALONE := Vector2i(9, 9)  ## `burst`: not part of anything bigger
const FLOATS: int = 20  ## an instance: transform, COLOR, INSTANCE_CUSTOM
const STANDS: float = 1.0e9  ## INSTANCE_CUSTOM.w of what still stands
const LIES: float = -1.0e6  ## and of what a saved record holds: down long ago
const WALLS: Array[String] = ["panel", "wall", "door"]  ## pieces that can come off as a stretch of wall
const SLABS: Array[String] = ["plate", "pillar_floor"]  ## and of floor
const ROOM_DETAIL: float = 0.4  ## of the others' distance, up to which a room's furniture is drawn as modelled
const CRUMB: float = 0.035  ## share of a piece: smaller bits seldom stay on one
const PULL: float = 14.0  ## m/s² on all rubble, as in the shader: a little over nature's, or it seems to float at this size

static var now: float = 0.0  ## s of play (global wreck_now)
static var _ticked: int = -1


## A cell's piece with fragments missing.
class Standing:
	var piece: FractureSet.Piece = null
	var batch: Batch = null
	var index: int = 0
	var xf: Transform3D = Transform3D.IDENTITY
	var look: float = 0.0
	var low: int = 0
	var high: int = 0
	var gone: float = 0.0  ## share of its volume


## The instances of one variant of one piece.
class Batch:
	var node: MultiMeshInstance3D = null
	var data: PackedFloat32Array = PackedFloat32Array()
	var count: int = 0
	var spare: PackedInt32Array = PackedInt32Array()
	var dirty: int = 1 << 30  ## the first row to send up
	var flies: float = 0.0  ## till when something of it does (`now`)
	var piece_name: String = ""


var kit: String = ""
var fit: Vector3 = Vector3.ONE  ## the grid's cell in kit cells
var flown: int = 0  ## cells' worth of fragments let go so far (tests)
var _looks: Dictionary[StringName, Variant] = {}  ## instance uniforms of every batch
var _batches: Dictionary[String, Batch] = {}
var _standing: Dictionary[int, Standing] = {}
var _box: AABB = AABB()  ## everything drawn lies in it


## `box`: the building's own room.
func setup(p_kit: String, cell: Vector3, box: AABB, looks: Dictionary[StringName, Variant]) -> void:
	kit = p_kit
	fit = Vector3(cell.x / Building.KIT_CELL.x, cell.y / Building.KIT_CELL.y, cell.x / Building.KIT_CELL.x)
	_box = box.grow(6.0)
	_looks = looks
	_looks[&"fit"] = Vector4(fit.x, fit.y, fit.z, 1.0 if kit == "dam" else 0.0)


func _process(_delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	tick()
	for b: Batch in _batches.values():
		if b.dirty < b.count:
			MotionBlur.fill(b.node.multimesh, b.data, b.dirty * FLOATS)
			b.node.multimesh.visible_instance_count = b.count
			b.dirty = 1 << 30
		if now < b.flies:
			MotionBlur.stir(b.node)
	PerfProbe.stop(&"wreckage.process", probe_t0)


## The clock of all wreckage, once a frame.
static func tick() -> void:
	var f: int = Engine.get_process_frames()
	if f == _ticked:
		return
	_ticked = f
	now += (Engine.get_main_loop() as SceneTree).root.get_process_delta_time()
	RenderingServer.global_shader_parameter_set(&"wreck_now", now)
	RenderingServer.global_shader_parameter_set(&"ambient_time", GameState.shader_time)


func set_look(id: StringName, value: Variant) -> void:
	_looks[id] = value
	for b: Batch in _batches.values():
		b.node.set_instance_shader_parameter(id, value)


func stands(slot: int) -> bool:
	return _standing.has(slot)


func standing_count() -> int:
	return _standing.size()


## A cell's piece, whole until `strip` takes from it. `sky`: it lies under the sky.
func stand(slot: int, piece_name: String, xf: Transform3D, look: float, sky: bool, variant: int = -1) -> void:
	var s := Standing.new()
	if variant < 0:
		var cell: Vector3 = (xf.origin / (fit * Vector3(Building.KIT_CELL.x, Building.KIT_CELL.y, Building.KIT_CELL.x))).floor()
		variant = posmod(roundi(cell.x + 2.0 * cell.y + cell.z), FractureSet.VARIANTS)  # never its neighbour's
	s.piece = FractureSet.piece(kit, piece_name, variant)
	s.batch = _batch(piece_name, variant, s.piece)
	s.index = _new_instance(s.batch)
	s.xf = xf
	s.look = clampf(look, 0.0, 0.999) + (2.0 if sky else 0.0)
	s.low = s.piece.low
	s.high = s.piece.high
	_standing[slot] = s
	_write(s.batch, s.index, xf, Color(0.0, 0.0, 0.0, 0.0), Color(s.low, s.high, s.look, STANDS))


## The fragments of `slot` nearest to `p` (building space) come off until
## `share` of its volume is gone; those `keep` says yes to (their places in
## building space) stay. A cell that still `bears` its neighbours on these sides
## keeps enough to reach them all. Returns the share that came off now.
func strip(slot: int, p: Vector3, share: float, vel: Vector3, ground: float, keep: Callable = Callable(), bears: Array[Vector3] = []) -> float:
	var s: Standing = _standing.get(slot)
	if s == null or s.gone >= share:
		return 0.0
	var order: Array[Vector2] = []
	for i: int in s.piece.at.size():
		if (s.low >> i & 1) if i < 24 else (s.high >> (i - 24) & 1):
			var at: Vector3 = s.xf * (s.piece.at[i] * fit)
			if not keep.is_valid() or not keep.call(at):
				order.append(Vector2(at.distance_squared_to(p), i))
	order.sort()
	var feet: Array[int] = _feet(s, bears)
	var left: int = s.low | s.high << 24
	if not _joins(s.piece, left, feet):
		feet = []
	var low: int = 0
	var high: int = 0
	var off: float = 0.0
	for o: Vector2 in order:
		if s.gone + off >= share:
			break
		var i: int = int(o.y)
		if not feet.is_empty() and not _joins(s.piece, left & ~(1 << i), feet):
			continue
		left &= ~(1 << i)
		off += s.piece.share[i]
		if i < 24:
			low |= 1 << i
		else:
			high |= 1 << (i - 24)
	if off <= 0.0:
		return 0.0
	s.gone += off
	s.low &= ~low
	s.high &= ~high
	_launch(s.batch, s.xf, s.look, low, high, vel, ground)
	if s.low == 0 and s.high == 0:
		_drop(slot, s)
	else:
		var wound: Vector3 = s.xf.affine_inverse() * p
		_write(s.batch, s.index, s.xf, Color(wound.x, wound.y, wound.z, minf(s.gone * 1.6, 1.0)) if kit != "dam" else Color(s.xf.origin.x, s.xf.origin.y, 0.0, 0.0),
			Color(s.low, s.high, s.look, STANDS))
	return off


## What of `slot` no longer reaches any of the sides that hold it comes down.
func loosen(slot: int, holds: Array[Vector3], vel: Vector3, ground: float) -> void:
	var s: Standing = _standing.get(slot)
	if s == null:
		return
	var all: int = s.low | s.high << 24
	var kept: int = s.piece.holding(all, _feet(s, holds).reduce(func(a: int, b: int) -> int: return a | b, 0))
	_shed(slot, s, all & ~kept, vel, ground)


## What stood on, or hung from, the parts of `floors` (the slot of the floor
## under a room or over it) that are gone comes down out of the room `slot`;
## `none`: there is nothing left of that floor.
func unseat(slot: int, floors: int, hung: bool, vel: Vector3, ground: float, none: bool = false) -> void:
	var s: Standing = _standing.get(slot)
	var f: Standing = _standing.get(floors)
	if s == null or (f == null and not none):
		return
	var loose: int = 0
	var left: int = 0 if f == null else f.low | f.high << 24
	for i: int in s.piece.at.size():
		if hung != (s.piece.at[i].y > 0.9):
			continue
		var under: int = -1 if f == null else _under(f, s.xf * s.piece.at[i])
		if under < 0 or not left >> under & 1:
			loose |= 1 << i
	_shed(slot, s, loose & (s.low | s.high << 24), vel, ground)


## Which fragment of the floor `f` is under (or over) `p`, -1: none.
func _under(f: Standing, p: Vector3) -> int:
	var under: int = -1
	var near: float = INF
	for k: int in f.piece.at.size():
		var d: Vector3 = f.xf * f.piece.at[k] - p
		if absf(d.y) < 2.0 and Vector2(d.x, d.z).length_squared() < near:
			near = Vector2(d.x, d.z).length_squared()
			under = k
	return under


## Whether the floor `slot` is not gone at `p` (building space).
func floor_holds(slot: int, p: Vector3) -> bool:
	var f: Standing = _standing.get(slot)
	var under: int = -1 if f == null else _under(f, p)
	return under < 0 or bool((f.low | f.high << 24) >> under & 1)


## The partition of the room `slot` on the side `way` (building space) falls, with what hangs on it; `quiet`: there never was one.
func open_side(slot: int, way: Vector3, quiet: bool, vel: Vector3, ground: float) -> void:
	var s: Standing = _standing.get(slot)
	if s == null:
		return
	var loose: int = 0
	for i: int in s.piece.at.size():
		if s.piece.at[i].dot(way * s.xf.basis) > 2.3:
			loose |= 1 << i
	_shed(slot, s, loose & (s.low | s.high << 24), vel, ground, quiet)


func _shed(slot: int, s: Standing, loose: int, vel: Vector3, ground: float, quiet: bool = false) -> void:
	if loose == 0:
		return
	var low: int = loose & 0xffffff
	var high: int = loose >> 24
	if not quiet:
		_launch(s.batch, s.xf, s.look, low, high, vel, ground)
	if (s.low | s.high << 24) == loose:
		_drop(slot, s)
		return
	s.low &= ~low
	s.high &= ~high
	for i: int in s.piece.at.size():
		if loose >> i & 1:
			s.gone += s.piece.share[i]
	var o: int = s.index * FLOATS
	_write(s.batch, s.index, s.xf, Color(s.batch.data[o + 12], s.batch.data[o + 13], s.batch.data[o + 14], s.batch.data[o + 15]), Color(s.low, s.high, s.look, STANDS))


## Per side (building space) the fragments that reach it.
func _feet(s: Standing, sides: Array[Vector3]) -> Array[int]:
	var out: Array[int] = []
	for d: Vector3 in sides:
		var some: int = s.piece.at_side(s.low | s.high << 24, d * s.xf.basis)
		if some != 0:
			out.append(some)
	return out


## One way leads through the fragments `of` to all `feet`.
static func _joins(p: FractureSet.Piece, of: int, feet: Array[int]) -> bool:
	if feet.is_empty():
		return true
	var one: int = feet[0] & of
	var got: int = p.holding(of, one & -one)
	return feet.all(func(f: int) -> bool: return f & got != 0)


## All that is left of `slot` comes down, now and then still in one piece.
func fell(slot: int, vel: Vector3, ground: float) -> void:
	var s: Standing = _standing.get(slot)
	if s != null:
		_let_fly(s.batch, s.piece, s.xf, s.look, s.low, s.high, vel, ground, Vector2i.ZERO if hash(slot) % 2 == 0 else ALONE)
		_drop(slot, s)


## A whole piece comes off at `xf` (building space): in bits, or as part of a
## stretch of wall or floor whose middle lies `off` half cells from its own
## (along the wall and up; across the floor). All of a stretch must come off in
## the same step with the same `look`, turn and `vel`.
func burst(piece_name: String, xf: Transform3D, look: float, vel: Vector3, ground: float, off: Vector2i = ALONE, variant: int = -1) -> void:
	if variant < 0:
		variant = absi(hash(Vector2(look, xf.origin.x + xf.origin.z * 3.0))) % FractureSet.VARIANTS
	var p: FractureSet.Piece = FractureSet.piece(kit, piece_name, variant)
	_let_fly(_batch(piece_name, variant, p), p, xf, clampf(look, 0.0, 0.999), p.low, p.high, vel, ground, off)


## Of a stretch the crumbs come loose, and what does not belong to the wall or the floor itself.
func _let_fly(b: Batch, p: FractureSet.Piece, xf: Transform3D, look: float, low: int, high: int, vel: Vector3, ground: float, off: Vector2i) -> void:
	var wall: bool = b.piece_name in WALLS
	if off == ALONE or kit == "dam" or not (wall or b.piece_name in SLABS):
		_launch(b, xf, look, low, high, vel, ground)
		return
	var l: int = 0
	var h: int = 0
	for i: int in p.at.size():
		var in_it: bool = p.at[i].z < -1.7 if wall else p.at[i].y < -0.7
		if in_it and (p.share[i] > CRUMB or hash(Vector2(xf.origin.x, i)) % 3 > 0):
			if i < 24:
				l |= 1 << i
			else:
				h |= 1 << (i - 24)
	var code: int = 1 + off.x + 3 + 8 * (off.y + 3) + (0 if wall else 64)
	_launch(b, xf, floorf(fposmod(look, 1.0) * 256.0) / 256.0 + 4.0 * code, low & l, high & h, vel, ground)
	if (low & ~l) != 0 or (high & ~h) != 0:
		_launch(b, xf, look, low & ~l, high & ~h, vel, ground)


func _launch(b: Batch, xf: Transform3D, look: float, low: int, high: int, vel: Vector3, ground: float) -> void:
	flown += 1
	var up: float = maxf(xf.origin.y - ground, 0.0)
	var t: float = (absf(vel.y) + sqrt(vel.y * vel.y + 2.0 * PULL * up)) / PULL
	var far: float = Vector2(vel.x, vel.z).length() * t * 1.7 + 8.0
	var to := AABB(Vector3(xf.origin.x - far, minf(xf.origin.y, 0.0) - 4.0, xf.origin.z - far), Vector3(far * 2.0, absf(xf.origin.y) + 16.0, far * 2.0))
	if not _box.encloses(to):
		_box = _box.merge(to)
		for o: Batch in _batches.values():
			o.node.multimesh.custom_aabb = _box
	b.flies = maxf(b.flies, now + t + 1.5)
	_write(b, _new_instance(b), xf, Color(_pair(vel.x / 64.0, vel.z / 64.0), vel.y, _pair(xf.origin.x / 256.0, xf.origin.z / 256.0), ground - xf.origin.y),
		Color(low, high, look, now))


## Two numbers of -1 to 1 in one float (apart() in the shader).
static func _pair(a: float, b: float) -> float:
	return roundf((clampf(a, -1.0, 1.0) + 1.0) * 2047.5) * 4096.0 + roundf((clampf(b, -1.0, 1.0) + 1.0) * 2047.5)


func _drop(slot: int, s: Standing) -> void:
	_standing.erase(slot)
	s.batch.spare.append(s.index)
	_write(s.batch, s.index, s.xf, Color(0.0, 0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0, STANDS))


func _batch(piece_name: String, variant: int, p: FractureSet.Piece) -> Batch:
	var key: String = "%s:%d" % [piece_name, variant]
	var b: Batch = _batches.get(key)
	if b != null:
		return b
	b = Batch.new()
	b.piece_name = piece_name
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = p.mesh
	mm.custom_aabb = _box
	b.node = MultiMeshInstance3D.new()
	b.node.name = "Broken_%s_%d" % [piece_name, variant]
	b.node.multimesh = mm
	if piece_name in BuildingArchetype.ROOMS:
		b.node.lod_bias = ROOM_DETAIL
	for id: StringName in _looks:
		b.node.set_instance_shader_parameter(id, _looks[id])
	add_child(b.node)
	_batches[key] = b
	return b


## An empty batch of every piece of the kit (City.warm).
func warm() -> void:
	for key: String in FractureSet.names(kit):
		_batch(key, 0, FractureSet.piece(kit, key, 0))


func _new_instance(b: Batch) -> int:
	if not b.spare.is_empty():
		var i: int = b.spare[-1]
		b.spare.resize(b.spare.size() - 1)
		return i
	if b.count == b.node.multimesh.instance_count:
		var room: int = maxi(b.count * 2, 16)
		b.data.resize(room * FLOATS)
		b.node.multimesh.instance_count = room
		b.dirty = 0
	b.count += 1
	return b.count - 1


func _write(b: Batch, i: int, t: Transform3D, color: Color, custom: Color) -> void:
	var o: int = i * FLOATS
	var d: PackedFloat32Array = b.data
	d[o] = t.basis.x.x
	d[o + 1] = t.basis.y.x
	d[o + 2] = t.basis.z.x
	d[o + 3] = t.origin.x
	d[o + 4] = t.basis.x.y
	d[o + 5] = t.basis.y.y
	d[o + 6] = t.basis.z.y
	d[o + 7] = t.origin.y
	d[o + 8] = t.basis.x.z
	d[o + 9] = t.basis.y.z
	d[o + 10] = t.basis.z.z
	d[o + 11] = t.origin.z
	d[o + 12] = color.r
	d[o + 13] = color.g
	d[o + 14] = color.b
	d[o + 15] = color.a
	d[o + 16] = custom.r
	d[o + 17] = custom.g
	d[o + 18] = custom.b
	d[o + 19] = custom.a
	b.data = d
	b.dirty = mini(b.dirty, i)


# --- saved with the building's chunk ---------------------------------------------------

func record() -> Dictionary:
	var out: Dictionary = {"box": _box, "stands": {}, "batches": {}}
	for slot: int in _standing:
		var s: Standing = _standing[slot]
		out["stands"][slot] = [s.batch.node.name, s.index, s.low, s.high, s.gone]
	for key: String in _batches:
		var b: Batch = _batches[key]
		var d: PackedFloat32Array = b.data.slice(0, b.count * FLOATS)
		for i: int in b.count:
			if d[i * FLOATS + 19] < STANDS * 0.5:
				d[i * FLOATS + 19] = LIES
		out["batches"][key] = d
	return out


func restore(from: Dictionary) -> void:
	_box = from["box"]
	for key: String in from["batches"]:
		var part: PackedStringArray = key.split(":")
		var b: Batch = _batch(part[0], int(part[1]), FractureSet.piece(kit, part[0], int(part[1])))
		b.data = (from["batches"][key] as PackedFloat32Array).duplicate()
		b.count = floori(b.data.size() / float(FLOATS))
		b.node.multimesh.instance_count = b.count
		b.dirty = 0
	for slot: int in from["stands"]:
		var a: Array = from["stands"][slot]
		var part: PackedStringArray = (a[0] as String).trim_prefix("Broken_").rsplit("_", true, 1)
		var s := Standing.new()
		s.piece = FractureSet.piece(kit, part[0], int(part[1]))
		s.batch = _batches["%s:%s" % [part[0], part[1]]]
		s.index = a[1]
		s.low = a[2]
		s.high = a[3]
		s.gone = a[4]
		var o: int = s.index * FLOATS
		var d: PackedFloat32Array = s.batch.data
		s.xf = Transform3D(Basis(Vector3(d[o], d[o + 4], d[o + 8]), Vector3(d[o + 1], d[o + 5], d[o + 9]), Vector3(d[o + 2], d[o + 6], d[o + 10])), Vector3(d[o + 3], d[o + 7], d[o + 11]))
		s.look = d[o + 18]
		_standing[slot] = s
