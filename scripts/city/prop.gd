class_name Prop
extends RefCounted
## A small breakable on the PROPS layer (spec 9.4): car, lamp post, tree, or
## a part of the gas station or substation (PropStats). At 0 HP it flattens,
## topples or blows up. Blasts reach the mech, the monster, buildings and
## other props (that is the chain); strong area hits throw cars as debris;
## explosions can leave fires and black out lights.
##
## A record, not a node (spec v2.3 2.6 rule 1): PropField draws it in a
## MultiMesh tile and gives it a PhysicsServer3D body whose collider is this
## object (meta damage_target), so Combat reaches it like any other target.

const FALL_TIME: float = 0.8
## Metres beyond which a prop is not drawn (a car is a few pixels there).
const VIS_RANGE: float = 450.0

static var _meshes: Dictionary = {}  ## Kind -> ArrayMesh
static var _bulb_on: StandardMaterial3D = null
static var _bulb_off: StandardMaterial3D = null

var stats: PropStats = null
var city: City = null
var field: PropField = null
var hp: float = 0.0
var broken: bool = false
var charred: bool = false
var lit: bool = true
var color: Color = Color.WHITE
var hop_count: int = 0
var sway_count: int = 0
## Where it stands in the field (the city's space) and in the world.
var position: Vector3 = Vector3.ZERO
var global_position: Vector3 = Vector3.ZERO
var rotation_y: float = 0.0
## Set by PropField: the body, the tile that draws it and its slot there
## (lamps: drawn lit in `mm`, unlit in `mm_off`).
var body: RID
var mm: MultiMesh = null
var mm_off: MultiMesh = null
var slot: int = -1

var _tilt: Basis = Basis.IDENTITY  ## world-space lean (fall, hop, sway)
var _squash: Vector3 = Vector3.ONE
var _lift: float = 0.0
var _hidden: bool = false
var _tint: Color = Color.WHITE
var _fuse: float = -1.0
var _fall: float = -1.0
var _fall_axis: Vector3 = Vector3.RIGHT
var _hop_y: float = 0.0
var _hop_vy: float = 0.0
var _hop_tilt_axis: Vector3 = Vector3.RIGHT
var _sway_ang: float = 0.0
var _sway_vel: float = 0.0
var _sway_axis: Vector3 = Vector3.RIGHT
var _rng := RandomNumberGenerator.new()


func setup(p_stats: PropStats, p_city: City, p_field: PropField, p_color: Color, p_seed: int, p_pos: Vector3, p_rot: float) -> void:
	stats = p_stats
	city = p_city
	field = p_field
	color = p_color
	_tint = color.lerp(Color.WHITE, 0.15)
	hp = stats.hp
	_rng.seed = p_seed
	position = p_pos
	rotation_y = p_rot
	global_position = field.global_transform * p_pos
	set_meta(&"damage_target", self)


func take_hit(info: DamageInfo, _collider: Object) -> int:
	if broken:
		return DamageInfo.Hit.BUILDING
	hp -= info.amount * info.building_mult
	if stats.throw_damage > 0.0 and info.radius > 0.0 and info.amount >= stats.throw_damage:
		_throw(info)
	elif hp <= 0.0:
		_break(info.position)
	return DamageInfo.Hit.BUILDING


## Fire under it (spec 6.5): it chars; a tree burns through and falls.
func scorch() -> void:
	if charred:
		return
	charred = true
	_tint = color.darkened(0.8)
	if stats.kind == PropStats.Kind.TREE and not broken:
		_break(global_position + Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)))
	draw()


## Lamp posts: bulb on or off (blackouts).
func set_lit(on: bool) -> void:
	lit = on
	if not on and mm_off:
		mm_off.visible_instance_count = -1
	draw()


## Writes this prop's look into its MultiMesh tile.
func draw() -> void:
	if mm == null:
		return
	var t := Transform3D(_tilt * Basis(Vector3.UP, rotation_y) * Basis.from_scale(_squash), position + Vector3(0.0, _lift, 0.0))
	var gone := Transform3D(Basis.from_scale(Vector3.ZERO), position)
	mm.set_instance_color(slot, _tint)
	if mm_off:
		mm_off.set_instance_color(slot, _tint)
		mm.set_instance_transform(slot, gone if _hidden or not lit else t)
		mm_off.set_instance_transform(slot, gone if _hidden or lit else t)
	else:
		mm.set_instance_transform(slot, gone if _hidden else t)


func _break(from: Vector3) -> void:
	broken = true
	_collide(false)
	match stats.break_mode:
		PropStats.Break.FLATTEN:
			_squash = Vector3(1.08, 0.3, 1.04)
			draw()
			VfxManager.spawn(&"sparks", global_position + Vector3.UP, Vector3.UP, 0.8)
			if stats.kind == PropStats.Kind.CAR:
				VfxManager.spawn(&"glass_shards", global_position + Vector3.UP, Vector3.UP, 0.6)
			if _rng.randf() < stats.explode_chance:
				_arm()
		PropStats.Break.TOPPLE:
			var away: Vector3 = global_position - from
			away.y = 0.0
			if away.length_squared() < 0.01:
				away = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
			_fall_axis = Vector3.UP.cross(away.normalized()).normalized()
			_fall = 0.0
			if stats.kind == PropStats.Kind.LAMP and lit:  # the line it carried shorts out
				VfxManager.spawn(&"sparks", global_position + Vector3.UP * stats.size.y * 0.9, Vector3.UP, 1.2)
			set_lit(false)
			field.activate(self)
		PropStats.Break.EXPLODE:
			_arm()


func _collide(on: bool) -> void:
	PhysicsServer3D.body_set_collision_layer(body, Layers.PROPS if on else 0)


## Thrown by a blast: the body becomes a debris chunk.
func _throw(info: DamageInfo) -> void:
	broken = true
	_collide(false)
	_hidden = true
	draw()
	var away: Vector3 = global_position - info.position
	away.y = 0.0
	var spd: float = clampf(info.amount / stats.throw_damage * 9.0, 8.0, 28.0)
	city.debris.spawn(global_position + Vector3(0.0, stats.size.y * 0.5, 0.0), stats.size, away.normalized() * spd + Vector3.UP * spd * 0.7, color)


## Set off from afar (a gas blast chaining along the mains).
func detonate() -> void:
	if broken or not is_instance_valid(field) or not field.is_inside_tree():
		return
	broken = true
	_collide(false)
	_arm()


func _arm() -> void:
	_fuse = stats.blast_delay
	field.activate(self)


## Passing shockwave lifts parked cars briefly off the asphalt (spec v2.1 4.5).
func apply_shockwave_hop(away_dir: Vector3, strength: float) -> bool:
	if broken or stats == null or stats.kind != PropStats.Kind.CAR:
		return false
	var flat := Vector3(away_dir.x, 0.0, away_dir.z)
	if flat.length_squared() < 0.001:
		flat = Vector3.FORWARD
	_hop_tilt_axis = Vector3.UP.cross(flat.normalized()).normalized()
	_hop_vy = maxf(_hop_vy, clampf(strength * 6.5, 2.5, 11.0))
	hop_count += 1
	VfxManager.spawn(&"footstep_dust", global_position, Vector3.UP, 0.45)
	field.activate(self)
	return true


## Passing shockwave makes lamp posts and trees sway away from the blast (spec v2.1 4.5).
func apply_shockwave_sway(away_dir: Vector3, strength: float) -> bool:
	if broken or stats == null:
		return false
	if stats.kind != PropStats.Kind.LAMP and stats.kind != PropStats.Kind.TREE:
		return false
	var flat := Vector3(away_dir.x, 0.0, away_dir.z)
	if flat.length_squared() < 0.001:
		flat = Vector3.FORWARD
	_sway_axis = Vector3.UP.cross(flat.normalized()).normalized()
	_sway_vel += clampf(strength * 2.2, 0.55, 3.0)
	sway_count += 1
	field.activate(self)
	return true


## One physics step of whatever moves it; false once it is still again.
func step(delta: float) -> bool:
	if _fall >= 0.0:
		_fall = minf(_fall + delta / FALL_TIME, 1.0)
		_tilt = Basis(_fall_axis, deg_to_rad(86.0) * _fall * _fall)
		if _fall >= 1.0:
			_fall = -1.0
			VfxManager.spawn(&"rubble_puff", global_position + _fall_axis.cross(Vector3.UP) * stats.size.y * 0.6, Vector3.UP, 0.7)
	elif _hop_y > 0.0 or _hop_vy > 0.0:
		_hop_vy -= 24.0 * delta
		_hop_y += _hop_vy * delta
		if _hop_y <= 0.0:
			_hop_y = 0.0
			_hop_vy = 0.0
			_lift = 0.0
			_tilt = Basis.IDENTITY
		else:
			_lift = _hop_y
			_tilt = Basis(_hop_tilt_axis, clampf(_hop_y * 0.16, 0.0, 0.35))
	elif absf(_sway_ang) > 0.002 or absf(_sway_vel) > 0.002:
		var accel: float = -18.0 * _sway_ang - 3.2 * _sway_vel
		_sway_vel += accel * delta
		_sway_ang = clampf(_sway_ang + _sway_vel * delta, -0.45, 0.45)
		_tilt = Basis(_sway_axis, _sway_ang)
		if absf(_sway_ang) <= 0.002 and absf(_sway_vel) <= 0.002:
			_sway_ang = 0.0
			_sway_vel = 0.0
			_tilt = Basis.IDENTITY
	draw()
	if _fuse >= 0.0:
		_fuse -= delta
		if _fuse < 0.0:
			_explode()
	var hopping: bool = _hop_y > 0.0 or _hop_vy > 0.0
	var swaying: bool = absf(_sway_ang) > 0.002 or absf(_sway_vel) > 0.002
	return _fall >= 0.0 or _fuse >= 0.0 or hopping or swaying


func _explode() -> void:
	var at: Vector3 = global_position + Vector3(0.0, stats.size.y * 0.5, 0.0)
	var big: bool = stats.blast_radius >= 15.0
	var src: Node3D = field.blast_source(at)
	if stats.blast_type == DamageInfo.Type.SHOCK:
		VfxManager.spawn(&"electric_arcs", at, Vector3.UP, 3.0)
		VfxManager.spawn(&"explosion", at, Vector3.UP, 1.2)
	else:
		VfxManager.spawn(&"explosion_large" if big else &"explosion", at, Vector3.UP, clampf(stats.blast_radius / 12.0, 0.6, 2.5))
	VfxManager.decal(&"scorch", global_position, Vector3.UP, stats.blast_radius * 0.7)
	if ImpactDirector:
		ImpactDirector.trigger(&"explosion", &"gas_blast" if big else &"explosion_medium", at, Vector3.UP,
			maxf(stats.blast_damage, 400.0), &"building", src)
	Events.hazard_triggered.emit(StringName((PropStats.Kind.keys()[stats.kind] as String).to_lower()), at)
	AudioManager.play_world_delayed(&"hazard_explosion", at)
	if stats.break_mode == PropStats.Break.EXPLODE:
		_hidden = true
		for i: int in 2:
			var out := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
			city.debris.spawn(at, stats.size * 0.4, out * 10.0 + Vector3.UP * 12.0, color.darkened(0.4))
	else:
		_tint = color.darkened(0.75)
	draw()
	var info := DamageInfo.make(stats.blast_damage, stats.blast_type, at, Vector3.UP, src)
	info.poise = stats.blast_poise
	Combat.explode(field.get_world_3d().direct_space_state, at, stats.blast_radius, info,
		Layers.MECH_HITBOX | Layers.MONSTER_HITBOX | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS)
	if stats.fire_time > 0.0:
		city.start_fire(global_position, stats.fire_radius, stats.fire_time)
		# Spec 6.1 tanks: what was inside spills and burns where it runs.
		VfxManager.ground_stain(&"scorch", global_position, stats.fire_radius * 2.2, Color(0.06, 0.05, 0.05, 0.75))
	if stats.blackout_radius > 0.0:
		Events.power_failure.emit(at, stats.blackout_radius)


# --- shared meshes ------------------------------------------------------------------

const PROP_SLOTS: Dictionary = {
	PropStats.Kind.CAR: "city.prop.car",
	PropStats.Kind.LAMP: "city.prop.lamp_post",
	PropStats.Kind.TREE: "city.prop.tree",
	PropStats.Kind.FUEL_TANK: "city.prop.fuel_tank",
	PropStats.Kind.PUMP: "city.prop.fuel_pump",
	PropStats.Kind.CANOPY: "city.prop.canopy",
	PropStats.Kind.TRANSFORMER: "city.prop.transformer",
	PropStats.Kind.SHOP: "city.prop.shop",
}


static func _collect_glb_parts(node: Node, parent_xf: Transform3D, surf0: Array, surf1: Array, is_lamp: bool) -> void:
	var xf: Transform3D = parent_xf * (node as Node3D).transform if node is Node3D else parent_xf
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var n_low: String = mi.name.to_lower()
			var to_s1: bool = false
			if is_lamp:
				to_s1 = n_low.contains("head") or n_low.contains("bulb") or n_low.contains("lamp")
			else:
				to_s1 = n_low.contains("wheel") or n_low.contains("cabin") or n_low.contains("trunk") or n_low.contains("cradle") or n_low.contains("insulator") or n_low.contains("post") or n_low.contains("island") or n_low.contains("fin")
			if to_s1:
				surf1.append([mi.mesh, xf])
			else:
				surf0.append([mi.mesh, xf])
	for c: Node in node.get_children():
		_collect_glb_parts(c, xf, surf0, surf1, is_lamp)


## Surface 0 takes the prop's paint; Surface 1 takes secondary metal/bark/lamp bulb.
static func _mesh(kind: int) -> ArrayMesh:
	if _meshes.has(kind):
		return _meshes[kind] as ArrayMesh
	var dark := MeshUtil.pbr_mat("metal_plate_02", Color(0.22, 0.24, 0.26), 0.55, 0.55, 0.4)
	var bark := MeshUtil.pbr_mat("brown_leather", Color(0.38, 0.26, 0.16), 0.92, 0.0, 0.5)
	var concrete := MeshUtil.pbr_mat("hangar_concrete_floor", Color(0.75, 0.74, 0.72), 0.92, 0.0, 0.25)

	# Prefer real A6 Blender GLB merged into our exact 2-surface ArrayMesh batching layout.
	var slot_id: String = str(PROP_SLOTS.get(kind, ""))
	if slot_id != "" and ContentRegistry.has_asset(slot_id):
		var gpath: String = ContentRegistry.resolve_path(slot_id)
		if gpath.ends_with(".glb") and ResourceLoader.exists(gpath):
			var ps: PackedScene = load(gpath) as PackedScene
			if ps != null:
				var inst: Node = ps.instantiate()
				var s0: Array = []
				var s1: Array = []
				_collect_glb_parts(inst, Transform3D.IDENTITY, s0, s1, kind == PropStats.Kind.LAMP)
				inst.free()
				if not s0.is_empty():
					var gam: ArrayMesh = MeshUtil.merged(s0, null)
					if not s1.is_empty():
						var sec_mat: Material = bark if kind == PropStats.Kind.TREE else (concrete if kind == PropStats.Kind.CANOPY else dark)
						MeshUtil.merged(s1, sec_mat, gam)
					_meshes[kind] = gam
					return gam

	var am: ArrayMesh
	match kind:
		PropStats.Kind.CAR:
			am = MeshUtil.merged([[MeshUtil.box_mesh(Vector3(2.0, 0.8, 4.6)), _at(0.0, 0.55, 0.0)]], null)
			MeshUtil.merged([[MeshUtil.box_mesh(Vector3(1.8, 0.65, 2.4)), _at(0.0, 1.25, -0.2)]], dark, am)
		PropStats.Kind.LAMP:
			am = MeshUtil.merged([[MeshUtil.cylinder_mesh(0.14, 0.2, 10.0, 6), _at(0.0, 5.0, 0.0)],
				[MeshUtil.box_mesh(Vector3(0.2, 0.2, 2.2)), _at(0.0, 9.85, -1.0)]], null)
			MeshUtil.merged([[MeshUtil.box_mesh(Vector3(0.6, 0.25, 0.9)), _at(0.0, 9.65, -2.0)]], null, am)
		PropStats.Kind.TREE:
			am = MeshUtil.merged([[_sphere(3.0), _at(0.0, 6.5, 0.0)]], null)
			MeshUtil.merged([[MeshUtil.cylinder_mesh(0.35, 0.5, 4.5, 6), _at(0.0, 2.25, 0.0)]], bark, am)
		PropStats.Kind.FUEL_TANK:
			am = MeshUtil.merged([[MeshUtil.cylinder_mesh(1.8, 1.8, 10.0, 16), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 2.1, 0.0))]], null)
			MeshUtil.merged([[MeshUtil.box_mesh(Vector3(2.8, 0.6, 0.8)), _at(0.0, 0.3, 3.5)], [MeshUtil.box_mesh(Vector3(2.8, 0.6, 0.8)), _at(0.0, 0.3, -3.5)]], concrete, am)
		PropStats.Kind.PUMP:
			am = MeshUtil.merged([[MeshUtil.box_mesh(Vector3(1.2, 2.2, 0.8)), _at(0.0, 1.1, 0.0)]], null)
			MeshUtil.merged([[MeshUtil.box_mesh(Vector3(0.9, 0.5, 0.85)), _at(0.0, 1.7, 0.0)]], dark, am)
		PropStats.Kind.CANOPY:
			var parts: Array = [[MeshUtil.box_mesh(Vector3(20.0, 1.0, 12.0)), _at(0.0, 0.5, 0.0)]]
			am = MeshUtil.merged(parts, null)
			parts = []
			for p: Vector2 in [Vector2(-8.0, -4.5), Vector2(8.0, -4.5), Vector2(-8.0, 4.5), Vector2(8.0, 4.5)]:
				parts.append([MeshUtil.cylinder_mesh(0.35, 0.35, 6.5, 8), _at(p.x, -3.25, p.y)])
			MeshUtil.merged(parts, concrete, am)
		PropStats.Kind.TRANSFORMER:
			am = MeshUtil.merged([[MeshUtil.box_mesh(Vector3(5.0, 4.0, 4.0)), _at(0.0, 2.0, 0.0)],
				[MeshUtil.box_mesh(Vector3(5.6, 3.0, 0.4)), _at(0.0, 2.0, 2.2)], [MeshUtil.box_mesh(Vector3(5.6, 3.0, 0.4)), _at(0.0, 2.0, -2.2)]], null)
			var ins: Array = []
			for x: float in [-1.5, 0.0, 1.5]:
				ins.append([MeshUtil.cylinder_mesh(0.22, 0.3, 2.0, 8), _at(x, 5.0, 0.0)])
			MeshUtil.merged(ins, MeshUtil.mat(Color(0.75, 0.62, 0.5), 0.4), am)
		_:
			am = MeshUtil.merged([[MeshUtil.box_mesh(Vector3(14.0, 5.0, 7.0)), _at(0.0, 2.5, 0.0)]], null)
			MeshUtil.merged([[MeshUtil.box_mesh(Vector3(12.0, 2.2, 0.2)), _at(0.0, 2.0, -3.55)]], dark, am)
	_meshes[kind] = am
	return am


const BIOME_TREES: Dictionary = {
	&"forest": "res://assets/models/nature/tree_conifer.glb",
	&"mountains": "res://assets/models/nature/tree_conifer.glb",
	&"dam": "res://assets/models/nature/tree_conifer.glb",
	&"tundra": "res://assets/models/nature/tree_snow_pine.glb",
	&"volcanic": "res://assets/models/nature/tree_burned.glb",
	&"desert": "res://assets/models/nature/tree_burned.glb",
	&"swamp": "res://assets/models/nature/tree_swamp_cypress.glb",
	&"city": "res://assets/models/nature/tree_broadleaf.glb",
}
static var _biome_trees: Dictionary = {}  ## biome id -> ArrayMesh


## The A9 tree for this biome, merged into the prop's 2-surface layout
## (surface 0 canopy takes the paint, surface 1 trunk takes bark). The
## distant LOD_Billboard card is left out: props already cut off at VIS_RANGE.
static func _tree_mesh_for_biome(id: StringName) -> ArrayMesh:
	if _biome_trees.has(id):
		return _biome_trees[id] as ArrayMesh
	var am: ArrayMesh = null
	var gpath: String = str(BIOME_TREES.get(id, ""))
	if gpath != "" and ResourceLoader.exists(gpath):
		var ps: PackedScene = load(gpath) as PackedScene
		if ps != null:
			var inst: Node = ps.instantiate()
			for lod: Node in inst.find_children("LOD_Billboard*", "", true, false):
				lod.get_parent().remove_child(lod)
				lod.free()
			var s0: Array = []
			var s1: Array = []
			_collect_glb_parts(inst, Transform3D.IDENTITY, s0, s1, false)
			inst.free()
			if not s0.is_empty():
				am = MeshUtil.merged(s0, null)
				if not s1.is_empty():
					MeshUtil.merged(s1, MeshUtil.pbr_mat("brown_leather", Color(0.38, 0.26, 0.16), 0.92, 0.0, 0.5), am)
	if am == null:
		am = _mesh(PropStats.Kind.TREE)
	_biome_trees[id] = am
	return am


static func _at(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, z))


static func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 10
	m.rings = 6
	return m


## The paint every prop's surface 0 wears; each instance's colour tints it.
static func paint() -> StandardMaterial3D:
	if _paint_mat == null:
		_paint_mat = MeshUtil.pbr_mat("metal_plate_02", Color.WHITE, 0.65, 0.25, 0.35)
		_paint_mat.vertex_color_use_as_albedo = true
		_paint_mat.vertex_color_is_srgb = true
	return _paint_mat


static var _paint_mat: StandardMaterial3D = null


static func bulb(on: bool) -> StandardMaterial3D:
	if _bulb_on == null:
		_bulb_on = MeshUtil.mat(Color(1.0, 0.85, 0.6), 0.4, 0.0, Color(1.0, 0.8, 0.5), 5.0)
		_bulb_off = MeshUtil.mat(Color(0.2, 0.2, 0.2), 0.4)
	return _bulb_on if on else _bulb_off
