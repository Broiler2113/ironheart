class_name ScatterField
extends Node3D
## A city's dressing (spec v2.3 4.2, 4.3): ScatterGen's pieces drawn as one
## MultiMesh per kind and group (a 256 m tile of the fight core, or a
## streamed chunk), each range-faded by its kind; no node, body or Prop per
## piece. Feet, blasts, falling sections and the mech's hull crush what they
## touch (T0 dressing flattens, a T1 crushable tips over away from it into a
## wreck) and roof pieces fall with what they stood on. Nothing is deleted:
## a streamed chunk out of range only hides its MultiMeshes, its pieces and
## their crushed state stay.

const TILE: float = 256.0
const CELL: float = 32.0  ## crush lookup cells (m)
const TIP: float = 1.45  ## a crushed T1 piece lies this far over (rad)
const FLAT: float = 0.15  ## a crushed T0 piece keeps this much of its height
const SWEEP_EVERY: int = 4  ## physics frames between hull sweeps
const HULL_RADIUS: float = 4.0  ## the mech's legs crush this far round


class Slot:
	var def: ScatterDef
	var key: Vector2i
	var pinned: bool  ## the fight core's: always shown
	var data: PackedFloat32Array  ## ScatterGen.STRIDE per piece
	var crushed: PackedByteArray
	var mm: MultiMesh
	var mmi: MultiMeshInstance3D
	var far: MultiMesh  ## the impostors past def.impostor, or null


var biome: StringName = &"city"
var slots: Array[Slot] = []
var crushed_count: int = 0
var _by_key: Dictionary = {}  ## Vector2i -> Array[int] (streamed slots)
var _cells: Dictionary = {}  ## Vector2i -> Array of [slot, PackedInt32Array pieces]
var _sweep: int = 0
static var _meshes: Dictionary = {}  ## model path or tree biome -> Mesh
static var _pending: Dictionary = {}  ## model paths requested but not yet taken


## Takes every model still loading: a threaded load never taken leaks its
## token at exit (short fights never reach some zones).
func _exit_tree() -> void:
	for path: String in _pending:
		ResourceLoader.load_threaded_get(path)
	_pending.clear()


func _ready() -> void:
	Events.explosion.connect(func(pos: Vector3, radius: float, _damage: float) -> void: crush(pos, radius))
	Events.mech_footstep.connect(func(pos: Vector3, _side: int) -> void: crush(pos, 3.0))
	Events.monster_footstep.connect(func(pos: Vector3, strength: float) -> void: crush(pos, 5.0 + 6.0 * strength))
	Events.monster_landed.connect(func(pos: Vector3) -> void: crush(pos, 30.0))


## The fight core's pieces (def -> ScatterGen instances), tiled and shown.
func add_core(placed: Dictionary) -> void:
	for d: ScatterDef in placed:
		var data: PackedFloat32Array = placed[d]
		var tiles: Dictionary = {}  ## Vector2i -> Array of piece starts
		for i: int in range(0, data.size(), ScatterGen.STRIDE):
			var k := Vector2i(floori(data[i] / TILE), floori(data[i + 2] / TILE))
			if not tiles.has(k):
				tiles[k] = []
			(tiles[k] as Array).append(i)
		for k: Vector2i in tiles:
			var part := PackedFloat32Array()
			for i: int in tiles[k] as Array:
				part.append_array(data.slice(i, i + ScatterGen.STRIDE))
			_add_slot(d, k, true, prepare(d, part))


## One kind of a streamed chunk's pieces (`prepared` from the worker), the
## first time the chunk comes in range.
func add_chunk(key: Vector2i, d: ScatterDef, prepared: Array) -> void:
	if not _by_key.has(key):
		_by_key[key] = [] as Array[int]
	(_by_key[key] as Array[int]).append(_add_slot(d, key, false, prepared))


## Shows a streamed chunk's kinds for its ring: everything near, only the
## kinds drawn past the near ring (trees) far, nothing out of range.
func set_ring(key: Vector2i, ring: int, near_radius: float) -> void:
	for s: int in _by_key.get(key, [] as Array[int]):
		var slot: Slot = slots[s]
		slot.mmi.visible = ring == ChunkStreamer.Ring.NEAR or (ring == ChunkStreamer.Ring.FAR and slot.def.visibility > near_radius)


## Pieces of a kind (or all), and how many of them are crushed.
func count(d: ScatterDef = null) -> Vector2i:
	var n := Vector2i.ZERO
	for slot: Slot in slots:
		if d == null or slot.def == d:
			n.x += pieces(slot.data)
			for b: int in slot.crushed:
				n.y += b
	return n


## Crushes the pieces within `radius` of `at` (world), on the ground or the
## roof it is near: returns how many.
func crush(at: Vector3, radius: float) -> int:
	var o: Vector3 = to_local(at)
	var n: int = 0
	var r2: float = radius * radius
	for cy: int in range(floori((o.z - radius) / CELL), floori((o.z + radius) / CELL) + 1):
		for cx: int in range(floori((o.x - radius) / CELL), floori((o.x + radius) / CELL) + 1):
			for e: Array in _cells.get(Vector2i(cx, cy), []):
				var slot: Slot = slots[e[0]]
				for i: int in e[1] as PackedInt32Array:
					if slot.crushed[i] != 0:
						continue
					var b: int = i * ScatterGen.STRIDE
					var dx: float = slot.data[b] - o.x
					var dz: float = slot.data[b + 2] - o.z
					if dx * dx + dz * dz > r2 or absf(slot.data[b + 1] - o.y) > radius + 1.0:
						continue
					_crush(slot, i, atan2(dx, dz))
					n += 1
	return n


## Roof pieces inside `box` (world) fall to the ground with what they stood
## on, wrecked.
func drop(box: AABB) -> void:
	var lo: Vector3 = to_local(box.position)
	var hi: Vector3 = to_local(box.end)
	for cy: int in range(floori(minf(lo.z, hi.z) / CELL), floori(maxf(lo.z, hi.z) / CELL) + 1):
		for cx: int in range(floori(minf(lo.x, hi.x) / CELL), floori(maxf(lo.x, hi.x) / CELL) + 1):
			for e: Array in _cells.get(Vector2i(cx, cy), []):
				var slot: Slot = slots[e[0]]
				for i: int in e[1] as PackedInt32Array:
					var b: int = i * ScatterGen.STRIDE
					var y: float = slot.data[b + 1]
					if y <= 0.0 or slot.crushed[i] != 0:
						continue
					var p := Vector3(slot.data[b], y, slot.data[b + 2])
					if p.x >= minf(lo.x, hi.x) and p.x <= maxf(lo.x, hi.x) and p.z >= minf(lo.z, hi.z) and p.z <= maxf(lo.z, hi.z) \
							and y >= minf(lo.y, hi.y) - 1.0 and y <= maxf(lo.y, hi.y) + 1.0:
						slot.data[b + 1] = 0.0
						_crush(slot, i, slot.data[b + 3])


func _physics_process(_delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(_delta)
	PerfProbe.stop(&"scatter_field.physics_process", probe_t0)


## The mech's legs crush what they wade through (it slides and dashes
## between footfalls).
func _probed_physics_process(_delta: float) -> void:
	_sweep += 1
	if _sweep % SWEEP_EVERY != 0:
		return
	var m: Node3D = GameState.mech
	if is_instance_valid(m) and (m as Mech).velocity.length_squared() > 4.0:
		crush(m.global_position, HULL_RADIUS)


func _crush(slot: Slot, i: int, away: float) -> void:
	slot.crushed[i] = 1
	if slot.def.tier == ScatterDef.Tier.CRUSHABLE:
		slot.data[i * ScatterGen.STRIDE + 3] = away  # it lies the way it was pushed
	var xf: Transform3D = _xform(slot.def, slot.data, i * ScatterGen.STRIDE, true)
	slot.mm.set_instance_transform(i, xf)
	if slot.far:
		slot.far.set_instance_transform(i, xf)
	crushed_count += 1


## [instances, MultiMesh buffer, crush cells] for a kind's pieces (thread
## safe: chunk workers make them).
static func prepare(d: ScatterDef, data: PackedFloat32Array) -> Array:
	var cells: Dictionary = {}  ## Vector2i -> PackedInt32Array
	for i: int in pieces(data):
		var c := Vector2i(floori(data[i * ScatterGen.STRIDE] / CELL), floori(data[i * ScatterGen.STRIDE + 2] / CELL))
		if not cells.has(c):
			cells[c] = []
		(cells[c] as Array).append(i)
	for c: Vector2i in cells:
		cells[c] = PackedInt32Array(cells[c] as Array)
	return [data, buffer(d, data, PackedByteArray()), cells]


func _add_slot(d: ScatterDef, key: Vector2i, pinned: bool, prepared: Array) -> int:
	var data: PackedFloat32Array = prepared[0]
	var slot := Slot.new()
	slot.def = d
	slot.key = key
	slot.pinned = pinned
	slot.data = data
	slot.crushed.resize(pieces(data))
	slot.mm = MultiMesh.new()
	slot.mm.transform_format = MultiMesh.TRANSFORM_3D
	slot.mm.mesh = mesh_for(d, biome)
	slot.mm.instance_count = slot.crushed.size()
	slot.mm.buffer = prepared[1]
	slot.mmi = MultiMeshInstance3D.new()
	slot.mmi.name = "%s_%d_%d%s" % [d.id, key.x, key.y, "" if pinned else "s"]
	slot.mmi.multimesh = slot.mm
	slot.mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if d.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slot.mmi.visibility_range_end = d.visibility + TILE * 0.7  # a group is culled as one: keep its far edge in
	slot.mmi.visibility_range_end_margin = d.visibility * 0.15
	slot.mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	slot.mmi.visible = pinned
	add_child(slot.mmi)
	var stand_in: Mesh = mesh_for(d, biome, true) if d.impostor > 0.0 else null
	if stand_in:  # spec v2.3 4.3: past `impostor` the group draws its stand-ins
		slot.far = MultiMesh.new()
		slot.far.transform_format = MultiMesh.TRANSFORM_3D
		slot.far.mesh = stand_in
		slot.far.instance_count = slot.crushed.size()
		slot.far.buffer = prepared[1]
		var far := MultiMeshInstance3D.new()
		far.name = slot.mmi.name + "_far"
		far.multimesh = slot.far
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		far.visibility_range_begin = d.impostor
		far.visibility_range_begin_margin = d.impostor * 0.1
		far.visibility_range_end = slot.mmi.visibility_range_end
		far.visibility_range_end_margin = slot.mmi.visibility_range_end_margin
		far.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		slot.mmi.visibility_range_end = d.impostor
		slot.mmi.visibility_range_end_margin = d.impostor * 0.1
		slot.mmi.add_child(far)  # shown and hidden with it
	var s: int = slots.size()
	slots.append(slot)
	var cells: Dictionary = prepared[2]
	for c: Vector2i in cells:
		if not _cells.has(c):
			_cells[c] = []
		(_cells[c] as Array).append([s, cells[c]])
	return s


## A MultiMesh buffer for `data` (thread safe: chunk workers make them).
static func buffer(d: ScatterDef, data: PackedFloat32Array, crushed: PackedByteArray) -> PackedFloat32Array:
	var n: int = pieces(data)
	var out := PackedFloat32Array()
	out.resize(n * 12)
	for i: int in n:
		var t: Transform3D = _xform(d, data, i * ScatterGen.STRIDE, i < crushed.size() and crushed[i] != 0)
		var o: int = i * 12
		out[o] = t.basis.x.x
		out[o + 1] = t.basis.y.x
		out[o + 2] = t.basis.z.x
		out[o + 3] = t.origin.x
		out[o + 4] = t.basis.x.y
		out[o + 5] = t.basis.y.y
		out[o + 6] = t.basis.z.y
		out[o + 7] = t.origin.y
		out[o + 8] = t.basis.x.z
		out[o + 9] = t.basis.y.z
		out[o + 10] = t.basis.z.z
		out[o + 11] = t.origin.z
	return out


static func _xform(d: ScatterDef, data: PackedFloat32Array, b: int, crushed: bool) -> Transform3D:
	var s: float = data[b + 4]
	var turn := Basis(Vector3.UP, data[b + 3])
	if crushed:
		if d.tier == ScatterDef.Tier.CRUSHABLE:
			turn = turn * Basis(Vector3.RIGHT, TIP)
		else:
			return Transform3D(turn.scaled_local(Vector3(s * 1.15, s * FLAT, s * 1.15)), Vector3(data[b], data[b + 1], data[b + 2]))
	return Transform3D(turn.scaled_local(Vector3.ONE * s), Vector3(data[b], data[b + 1], data[b + 2]))


## Where piece `i` of slot `s` stands, as drawn.
func piece_transform(s: int, i: int) -> Transform3D:
	var slot: Slot = slots[s]
	return _xform(slot.def, slot.data, i * ScatterGen.STRIDE, slot.crushed[i] != 0)


static func pieces(data: PackedFloat32Array) -> int:
	return floori(data.size() / float(ScatterGen.STRIDE))


## The kind's mesh: its GLB (the biome's tree for a tree) with every piece
## but the LOD_ stand-ins merged, one surface per material.
static func mesh_for(d: ScatterDef, p_biome: StringName, stand_in: bool = false) -> Mesh:
	var path: String = str(Prop.BIOME_TREES.get(p_biome, Prop.BIOME_TREES[&"city"])) if d.tree else d.model
	if not _meshes.has(path):
		var requested: bool = _pending.erase(path)
		var st: SceneState = ((ResourceLoader.load_threaded_get(path) if requested else load(path)) as PackedScene).get_state()
		_meshes[path] = _merge(_parts(st, false))
		_meshes[path + "#lod"] = _merge(_parts(st, true))
	return _meshes[path + ("#lod" if stand_in else "")] as Mesh


## One mesh of the parts, one surface per material (the part itself when it
## is the only one and untransformed); null for none.
static func _merge(parts: Array) -> Mesh:
	if parts.is_empty():
		return null
	if parts.size() == 1 and (parts[0][1] as Transform3D).is_equal_approx(Transform3D.IDENTITY):
		return parts[0][0]
	var am := ArrayMesh.new()
	for p: Array in parts:
		var m: Mesh = p[0]
		for surf: int in m.get_surface_count():
			MeshUtil.merged([[_surface(m, surf), p[1]]], m.surface_get_material(surf), am)
	return am


## Starts loading the kinds' models on the loader's own threads, so
## mesh_for finds them ready (a load from a pool worker leaks its token).
static func request(defs: Array[ScatterDef]) -> void:
	for d: ScatterDef in defs:
		if not d.tree and not _meshes.has(d.model) and not ResourceLoader.has_cached(d.model) \
				and ResourceLoader.load_threaded_get_status(d.model) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(d.model)
			_pending[d.model] = true


## [mesh, transform] of every MeshInstance3D in the scene but the LOD_
## stand-ins (only those with `stand_ins`), read from its state.
static func _parts(st: SceneState, stand_ins: bool) -> Array:
	var parts: Array = []
	var xf: Dictionary = {}  ## node path -> transform under the root
	for i: int in st.get_node_count():
		var t := Transform3D.IDENTITY
		var mesh: Mesh = null
		for p: int in st.get_node_property_count(i):
			match st.get_node_property_name(i, p):
				&"transform":
					t = st.get_node_property_value(i, p)
				&"mesh":
					mesh = st.get_node_property_value(i, p) as Mesh
		var path: NodePath = st.get_node_path(i)
		var up: NodePath = st.get_node_path(i, true)
		t = (xf.get(up, Transform3D.IDENTITY) as Transform3D) * t if i > 0 else Transform3D.IDENTITY
		xf[path] = t
		if mesh and st.get_node_type(i) == &"MeshInstance3D" and String(st.get_node_name(i)).begins_with("LOD_") == stand_ins:
			parts.append([mesh, t])
	return parts


## Surface `surf` of `m` alone (MeshUtil.merged takes surface 0).
static func _surface(m: Mesh, surf: int) -> Mesh:
	if surf == 0:
		return m
	var one := ArrayMesh.new()
	one.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.surface_get_arrays(surf))
	return one
