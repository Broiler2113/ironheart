class_name PropField
extends Node3D
## Every Prop of a City without a node per prop (spec v2.3 2.6 rule 1):
## MultiMesh tiles per kind draw them, each has a PhysicsServer3D body (its
## collider is the Prop record), and only the few that move (falling,
## hopping, swaying, a lit fuse) are stepped here.

const TILE: float = 256.0  ## m; a tile is culled and range-faded as one (one draw call per kind)
const TREE_RANGE: float = 700.0  ## m trees are drawn out to (ScatterDef's woods)

var props: Array[Prop] = []
var hazards: Array[Prop] = []  ## the ones that blow up (the radar marks them)
var _active: Array[Prop] = []
var _new: Array[Prop] = []  ## added since the last build()
var _shapes: Dictionary = {}  ## PropStats -> box shape RID
var _tiles: Dictionary = {}  ## Vector2i -> Array[Prop], for ring queries
var _source: Node3D = null


func _init() -> void:
	set_notify_transform(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		for p: Prop in props:
			p.place()


## A prop at `pos` (this field's space). Call build() once the batch is in.
func add(st: PropStats, city: City, color: Color, p_seed: int, pos: Vector3, rot: float) -> Prop:
	var p := Prop.new()
	p.setup(st, city, self, color, p_seed, pos, rot)
	if not _shapes.has(st):
		var shape: RID = PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(shape, st.size * 0.5)
		_shapes[st] = shape
	p.body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(p.body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(p.body, _shapes[st] as RID, Transform3D(Basis.IDENTITY, Vector3(0.0, st.size.y * 0.5, 0.0)))
	p.place()
	PhysicsServer3D.body_set_collision_layer(p.body, Layers.PROPS)
	PhysicsServer3D.body_set_collision_mask(p.body, 0)
	PhysicsServer3D.body_attach_object_instance_id(p.body, p.get_instance_id())
	PhysicsServer3D.body_set_space(p.body, get_world_3d().space)
	props.append(p)
	_new.append(p)
	if st.break_mode == PropStats.Break.EXPLODE:
		hazards.append(p)
	var key := Vector2i(floori(pos.x / TILE), floori(pos.z / TILE))
	if not _tiles.has(key):
		_tiles[key] = [] as Array[Prop]
	(_tiles[key] as Array[Prop]).append(p)
	return p


## Draws every prop added since the last build: one MultiMesh per tile and
## mesh (lamps twice: lit and unlit bulbs; trees twice: near and far).
func build() -> void:
	var groups: Dictionary = {}  ## [tile, mesh key] -> Array[Prop]
	for p: Prop in _new:
		var tile := Vector2i(floori(p.position.x / TILE), floori(p.position.z / TILE))
		var key: Array = [tile, _mesh_key(p)]
		if not groups.has(key):
			groups[key] = [] as Array[Prop]
		(groups[key] as Array[Prop]).append(p)
	_new.clear()
	for key: Array in groups:
		var list: Array[Prop] = groups[key]
		var st: PropStats = list[0].stats
		var lamp: bool = st.kind == PropStats.Kind.LAMP
		var tree: bool = st.kind == PropStats.Kind.TREE  # its far cards cast its shadow (`foliage`)
		var on: MultiMesh = _tile(list, _mesh_for(list[0], true), st.casts_shadow and not tree)
		var off: MultiMesh = _tile(list, _mesh_for(list[0], false), st.casts_shadow) if lamp or tree else null
		if lamp:
			off.visible_instance_count = 0  # no draw call until a lamp goes dark (Prop.set_lit)
		for i: int in list.size():
			list[i].mm = on
			list[i].mm_off = off
			list[i].slot = i
			list[i].draw()


func _tile(list: Array[Prop], mesh: Mesh, shadow: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = list.size()
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A tile is TILE wide: keep its far edge out to the per-prop range.
	mmi.visibility_range_end = (Prop.VIS_RANGE if list[0].stats.kind != PropStats.Kind.TREE else TREE_RANGE) + TILE * 0.7
	add_child(mmi)
	return mm


static func _mesh_key(p: Prop) -> String:
	return "%d_%d" % [p.stats.kind, p.variant]


static var _tile_meshes: Dictionary = {}  ## mesh key + lit -> ArrayMesh


## The prop's mesh (trees: the biome's, or its far cards when not `lit`;
## lamps: the bulb material on the glass and bulb).
static func _mesh_for(p: Prop, lit: bool) -> Mesh:
	if p.stats.kind == PropStats.Kind.TREE:
		return TreeKit.mesh(p.city.biome.id if p.city and p.city.biome else &"city", not lit)
	var key: String = "%s_%s" % [_mesh_key(p), lit]
	if not _tile_meshes.has(key):
		var am := Prop._mesh(p.stats.kind, p.variant).duplicate() as ArrayMesh
		if p.stats.kind == PropStats.Kind.LAMP and lit:
			for si: int in am.get_surface_count():
				var n: String = am.surface_get_material(si).resource_name
				if n.contains("glass") or n.contains("bulb"):
					am.surface_set_material(si, Prop.bulb())
		_tile_meshes[key] = am
	return _tile_meshes[key] as ArrayMesh


## Props whose ground distance from `origin` is within [r0, r1] (only the
## tiles the ring crosses are scanned).
func in_ring(origin: Vector3, r0: float, r1: float) -> Array[Prop]:
	var out: Array[Prop] = []
	var o: Vector3 = global_transform.affine_inverse() * origin
	var reach: int = ceili(r1 / TILE)
	var ot := Vector2i(floori(o.x / TILE), floori(o.z / TILE))
	var diag: float = TILE * 1.42
	for tx: int in range(ot.x - reach, ot.x + reach + 1):
		for tz: int in range(ot.y - reach, ot.y + reach + 1):
			var key := Vector2i(tx, tz)
			if not _tiles.has(key):
				continue
			var d: float = Vector2((tx + 0.5) * TILE - o.x, (tz + 0.5) * TILE - o.z).length()
			if d + diag * 0.5 < r0 or d - diag * 0.5 > r1:
				continue
			for p: Prop in _tiles[key] as Array[Prop]:
				var pd: float = Vector2(p.position.x - o.x, p.position.z - o.z).length()
				if pd >= r0 and pd <= r1:
					out.append(p)
	return out


## Steps `p` every physics frame until it is still.
func activate(p: Prop) -> void:
	if not _active.has(p):
		_active.append(p)


## A node standing at `at`: the source of a prop's blast (the mech's shield
## reads where a blast came from).
func blast_source(at: Vector3) -> Node3D:
	if _source == null:
		_source = Node3D.new()
		_source.name = "BlastSource"
		add_child(_source)
	_source.global_position = at
	return _source


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"prop_field.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	var i: int = 0
	while i < _active.size():
		if _active[i].step(delta):
			i += 1
		else:
			_active.remove_at(i)


func _exit_tree() -> void:
	for p: Prop in props:
		PhysicsServer3D.free_rid(p.body)
		if p.light.is_valid():
			RenderingServer.free_rid(p.light)
		p.remove_meta(&"damage_target")  # it points at itself: a RefCounted cycle
	for shape: RID in _shapes.values():
		PhysicsServer3D.free_rid(shape)
	props.clear()
	hazards.clear()
	_active.clear()
	_new.clear()
	_tiles.clear()
	_shapes.clear()
