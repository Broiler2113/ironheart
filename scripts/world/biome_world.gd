class_name BiomeWorld
extends Node3D
## The arena's biome (spec v2 12.2): draws BiomeGen's features and runs
## their mechanics through BiomeSim. Peaks are rock frustums on the WORLD
## layer (elevation, canyon walls); snow slabs on their slopes slide as
## debris when a blast or a heavy step comes near; lake ice cracks and
## breaks under impacts and its water slows whoever wades in; vents warn,
## then erupt (fire blast, thrown rocks, fires) and grow their lava pools,
## which burn whoever stands in them; mud slows; the dam, once enough of it
## is shot away, floods the valley: the surge batters whoever is in it while
## the water rises, the water slows and puts the fires out.
## Registered as GameState.biome: Mech and MonsterAI read move_mult.

const TICK: float = 0.5
const SNOW := Color(0.9, 0.92, 0.96)
const ICE := Color(0.62, 0.78, 0.86)
const ICE_CRACKED := Color(0.82, 0.88, 0.92)
const ICE_WATER := Color(0.08, 0.14, 0.2)
const LAVA := Color(1.0, 0.36, 0.05)
const MUD := Color(0.22, 0.16, 0.09)
const WATER := Color(0.16, 0.26, 0.3, 0.75)
const WATER_SHADER: Shader = preload("res://shaders/river_water.gdshader")
const DETAIL_WATER_NRM: String = "res://assets/textures/materials/detail_concrete_normal.png"
const VENT_GLB: String = "res://assets/models/nature/biome_volcanic_vent.glb"
const NATURE: String = "res://assets/models/nature/"
## Skyline landmarks per biome: [GLB, count, min scale, max scale].
const LANDMARKS: Dictionary = {
	&"forest": [[NATURE + "rock_boulder_cluster.glb", 8, 2.0, 3.5], [NATURE + "biome_village_hut.glb", 5, 1.6, 2.2], [NATURE + "tree_conifer.glb", 24, 2.2, 3.4]],
	&"swamp": [[NATURE + "tree_swamp_cypress.glb", 22, 2.0, 3.0], [NATURE + "biome_village_hut.glb", 4, 1.6, 2.0]],
	&"mountains": [[NATURE + "rock_cliff_pillar.glb", 10, 3.0, 5.0], [NATURE + "rock_boulder_cluster.glb", 8, 2.5, 4.0]],
	&"tundra": [[NATURE + "biome_ice_floe.glb", 10, 2.5, 4.0], [NATURE + "tree_snow_pine.glb", 18, 2.2, 3.2]],
	&"volcanic": [[NATURE + "biome_volcanic_vent.glb", 6, 2.5, 4.0], [NATURE + "tree_burned.glb", 14, 2.0, 3.0]],
	&"desert": [[NATURE + "biome_oil_derrick.glb", 7, 1.8, 2.6], [NATURE + "rock_boulder_cluster.glb", 6, 2.5, 4.0]],
	&"dam": [[NATURE + "rock_cliff_pillar.glb", 8, 3.0, 4.5], [NATURE + "tree_conifer.glb", 16, 2.2, 3.2]],
	&"city": [[NATURE + "tree_broadleaf.glb", 14, 2.0, 2.8]],
}
## How far past the edge rubble the landmarks stand (min, max m).
const LANDMARK_BAND := Vector2(30.0, 110.0)
## Fires burn out under water this deep (m).
const DOUSE_DEPTH: float = 0.5

var def: BiomeDef = null
var sim: BiomeSim = null
var city: City = null
var dam: Building = null

var _dam_cells: int = 0
var _tick: float = 0.0
var _slabs: Array[MeshInstance3D] = []
var _ice: Array[MultiMesh] = []
var _lava: Array[MeshInstance3D] = []
var _water: MeshInstance3D = null
var _doused: bool = false
var _rng := RandomNumberGenerator.new()


func setup(p_city: City, p_def: BiomeDef, features: Dictionary) -> void:
	city = p_city
	def = p_def
	sim = BiomeSim.new(def, features, city.city_seed)
	_rng.seed = hash([city.city_seed, &"biome_fx"])
	_build_peaks(features["peaks"])
	_build_slabs(features["slabs"])
	_build_lakes()
	_build_vents(features["vents"])
	_build_mud(features["mud"])
	_build_landmarks()
	var d: int = features["dam"]
	if d >= 0:
		dam = city.buildings[d]
		_dam_cells = dam.grid.alive_count
		_water = MeshUtil.add(MeshUtil.box_mesh(Vector3(city.layout.half_size * 2.0, 1.0, city.layout.half_size - BiomeGen.DAM_Z)),
			_water_mat(), self, Vector3(0.0, -1.0, (city.layout.half_size + BiomeGen.DAM_Z) * 0.5))
		_water.visible = false
		Events.building_damaged.connect(_on_building_damaged)
	Events.explosion.connect(_on_explosion)
	Events.monster_footstep.connect(_on_footstep)
	GameState.biome = self


func _exit_tree() -> void:
	if GameState.biome == self:
		GameState.biome = null


func move_mult(pos: Vector3) -> float:
	return sim.move_mult(pos)


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"biome_world.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	if not GameState.in_fight():
		return
	for e: Vector2i in sim.step(delta):
		if e.y == BiomeSim.Erupt.WARNING:
			_warn(e.x)
		else:
			_erupt(e.x)
	if _water and sim.breached:
		var level: float = sim.flood_level()
		_water.position.y = level - 0.5
		_water.visible = level > 0.05
		if level > DOUSE_DEPTH:
			_douse()  # every frame: the water spreads as it rises and puts out fires lit since
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var vents: Array[Vector2] = sim.features["vents"]
	for v: int in vents.size():
		var info := DamageInfo.make(def.lava_dps * TICK, DamageInfo.Type.FIRE, _v3(vents[v]), Vector3.UP, self)
		Combat.explode(space, _v3(vents[v]) + Vector3.UP, sim.lava[v], info, Layers.MECH_HITBOX | Layers.MONSTER_HITBOX | Layers.PROPS, false)
	if sim.flood_level() > DOUSE_DEPTH and sim.flood_time < def.flood_rise:  # the surge batters; still water only slows
		for unit: Node3D in [GameState.mech, GameState.monster]:
			if is_instance_valid(unit) and sim.water_depth(unit.global_position) > DOUSE_DEPTH:
				var mask: int = Layers.MECH_HITBOX if unit == GameState.mech else Layers.MONSTER_HITBOX
				Combat.explode(space, unit.global_position + Vector3.UP * 4.0, 12.0,
					DamageInfo.make(def.flood_dps * TICK, DamageInfo.Type.KINETIC, unit.global_position, Vector3.UP, self), mask, false)


# --- events ---------------------------------------------------------------------------

func _on_explosion(pos: Vector3, radius: float, damage: float) -> void:
	_impact(pos, radius, damage)


func _on_footstep(pos: Vector3, strength: float) -> void:
	var body: float = (GameState.monster as Monster).stats.body_scale if GameState.monster is Monster else 1.0
	_impact(pos, 4.0, def.step_force * strength * body)


func _impact(pos: Vector3, radius: float, force: float) -> void:
	for c: Vector2i in sim.impact(Vector2(pos.x, pos.z), radius, force):
		_paint_ice(c)
		if sim.state(sim.ice[c.x][c.y]) == BiomeSim.Ice.BROKEN:
			var at: Vector2 = sim.cell_rect(c.x, c.y).get_center()
			VfxManager.spawn(&"debris_dust", Vector3(at.x, 0.5, at.y), Vector3.UP, 0.6)
	for i: int in sim.trigger(pos, radius, force):
		_avalanche(i)


func _on_building_damaged(b: Node, _cells: int) -> void:
	if b != dam or sim.breached or _dam_cells <= 0:
		return
	if 1.0 - float(dam.grid.alive_count) / float(_dam_cells) >= def.dam_breach:
		sim.breach()
		Events.comms.emit("The dam is breached. Floodwater is coming down the valley!", 5.0)
		AudioManager.play(&"siren")
		Events.camera_trauma.emit(0.5, dam.global_position)


## A slab slides: it breaks into chunks thrown down its slope.
func _avalanche(i: int) -> void:
	var slab: Dictionary = (sim.features["slabs"] as Array[Dictionary])[i]
	var pos: Vector3 = slab["pos"]
	var n: Vector3 = slab["normal"]
	_slabs[i].visible = false
	for k: int in def.avalanche_chunks:
		var jitter := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.0, 1.0), _rng.randf_range(-1.0, 1.0)) * def.slab_size * 0.4
		var size: Vector3 = def.slab_size * Vector3(0.3, 1.0, 0.3) * _rng.randf_range(0.7, 1.2)
		city.debris.spawn(pos + jitter, size, n * def.avalanche_speed * _rng.randf_range(0.7, 1.1) + Vector3.DOWN * 4.0, SNOW)
	VfxManager.spawn(&"dust_cloud", pos, Vector3.UP, 1.5)
	AudioManager.play_3d(&"building_collapse", pos)
	Events.camera_trauma.emit(0.35, pos)


func _warn(v: int) -> void:
	var at: Vector3 = _v3((sim.features["vents"] as Array[Vector2])[v])
	Events.comms.emit("Seismic spike under a vent. It's going to blow.", 4.0)
	VfxManager.attach(&"smoke_column", self, at + Vector3.UP * 10.0, Vector3.UP, def.eruption_warning + 4.0)
	AudioManager.play_3d(&"distant_boom", at)


func _erupt(v: int) -> void:
	var at: Vector3 = _v3((sim.features["vents"] as Array[Vector2])[v]) + Vector3.UP * 10.0
	var info := DamageInfo.make(def.eruption_damage, DamageInfo.Type.FIRE, at, Vector3.UP, self)
	info.poise = def.eruption_damage
	Combat.explode(get_world_3d().direct_space_state, at, def.eruption_radius, info,
		Layers.MECH_HITBOX | Layers.MONSTER_HITBOX | Layers.PROPS | Layers.BUILDINGS)
	VfxManager.spawn(&"explosion_large", at, Vector3.UP, 2.0)
	AudioManager.play_3d(&"hazard_explosion", at)
	for k: int in def.eruption_rocks:
		var dir := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
		city.debris.spawn(at + dir * 4.0, Vector3.ONE * _rng.randf_range(1.5, 3.5), dir * _rng.randf_range(8.0, 20.0) + Vector3.UP * _rng.randf_range(18.0, 30.0),
			Color(0.12, 0.1, 0.09))
	city.start_fire(at - Vector3.UP * 10.0 + Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * sim.lava[v],
		6.0, 40.0)
	_lava[v].scale = Vector3(sim.lava[v], 1.0, sim.lava[v])


func _douse() -> void:
	for f: Fire in city.fires():
		if sim.water_depth(f.global_position) > 0.0:
			f.queue_free()
	if _doused:
		return
	_doused = true
	if city.fire:
		var wet: PackedFloat32Array = city.fire.moisture
		wet.fill(1.0)
		city.fire.moisture = wet


# --- building ------------------------------------------------------------------------

func _build_peaks(peaks: Array[Dictionary]) -> void:
	if peaks.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "Peaks"
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	add_child(body)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Building.frustum_mesh(Building.frustum_points(Vector2(0.5, 0.5), Vector2(0.5, 0.5) * def.peak_top, 1.0))
	mm.instance_count = peaks.size()
	for i: int in peaks.size():
		var rc: Rect2 = peaks[i]["rect"]
		var h: float = peaks[i]["height"]
		var c: Vector3 = _v3(rc.get_center())
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(rc.size.x, h, rc.size.y)), c))
		var cs := CollisionShape3D.new()
		var shape := ConvexPolygonShape3D.new()
		shape.points = Building.frustum_points(rc.size * 0.5, rc.size * 0.5 * def.peak_top, h)
		cs.shape = shape
		cs.position = c
		body.add_child(cs)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "PeakRock"
	mmi.multimesh = mm
	var peak_slug: String = "volcanic_rock_tiles" if def.id == &"volcanic" else ("snow_02" if def.id == &"tundra" else "rock_face_03")
	var peak_tint: Color = City.snowed(def.edge, 0.4).lerp(Color.WHITE, 0.28)
	mmi.material_override = MeshUtil.pbr_mat(peak_slug, peak_tint, 0.96, 0.0, 0.08, true, false)
	add_child(mmi)


func _build_slabs(slabs: Array[Dictionary]) -> void:
	var mat := MeshUtil.pbr_mat("snow_02", City.snowed(SNOW.darkened(0.08)), 0.88, 0.0, 0.12, true, false)
	var mesh := MeshUtil.box_mesh(def.slab_size)
	for s: Dictionary in slabs:
		var n: Vector3 = s["normal"]
		var slope: float = atan2(0.5 * (1.0 - def.peak_top), 1.0)  # a rough lean down the slope
		var m := MeshUtil.add(mesh, mat, self, s["pos"] as Vector3)
		m.basis = Basis(Vector3.UP.cross(n).normalized(), slope) * Basis(Vector3.UP, atan2(n.x, n.z))
		_slabs.append(m)


func _build_lakes() -> void:
	var lakes: Array[Rect2] = sim.features["lakes"]
	for l: int in lakes.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = MeshUtil.box_mesh(Vector3.ONE)
		mm.instance_count = sim.ice[l].size()
		_ice.append(mm)
		for c: int in sim.ice[l].size():
			_paint_ice(Vector2i(l, c))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Ice%d" % l
		mmi.multimesh = mm
		var mat := MeshUtil.mat(Color.WHITE, 0.15, 0.1)
		mat.vertex_color_use_as_albedo = true
		mmi.material_override = mat
		add_child(mmi)


## Draws one ice cell for its state: whole, cracked (paler), broken (open
## water, sunk).
func _paint_ice(c: Vector2i) -> void:
	var rc: Rect2 = sim.cell_rect(c.x, c.y)
	var st: BiomeSim.Ice = sim.state(sim.ice[c.x][c.y])
	var h: float = 0.1 if st == BiomeSim.Ice.BROKEN else 0.5
	var size := Vector3(rc.size.x - 0.15, h, rc.size.y - 0.15)
	_ice[c.x].set_instance_transform(c.y, Transform3D(Basis.from_scale(size), Vector3(rc.get_center().x, h * 0.5, rc.get_center().y)))
	_ice[c.x].set_instance_color(c.y, [ICE, ICE_CRACKED, ICE_WATER][st] as Color)


func _build_vents(vents: Array[Vector2]) -> void:
	if vents.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "Vents"
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	add_child(body)
	var cone := Building.frustum_mesh(Building.frustum_points(Vector2(12.0, 12.0), Vector2(4.0, 4.0), 10.0))
	var rock := MeshUtil.pbr_mat("volcanic_rock_tiles", Color(0.28, 0.25, 0.23), 0.96, 0.0, 0.12, true, false)
	var glow := MeshUtil.mat(LAVA, 0.55, 0.0, LAVA, 3.6)
	var disc := MeshUtil.cylinder_mesh(1.0, 1.0, 0.1, 24)
	var xfs: Array[Transform3D] = []
	for v: int in vents.size():
		xfs.append(Transform3D(Basis.IDENTITY, _v3(vents[v])))
	if _glb_multimesh(VENT_GLB, xfs, "VentCaldera", {"caldera": rock, "lava": glow}) == 0:  # no kit: the plain cone
		for v: int in vents.size():
			MeshUtil.add(cone, rock, self, _v3(vents[v]))
	for v: int in vents.size():
		var at: Vector3 = _v3(vents[v])
		var cs := CollisionShape3D.new()
		var shape := ConvexPolygonShape3D.new()
		shape.points = Building.frustum_points(Vector2(12.0, 12.0), Vector2(4.0, 4.0), 10.0)
		cs.shape = shape
		cs.position = at
		body.add_child(cs)
		var pool := MeshUtil.add(disc, glow, self, at + Vector3.UP * 0.3)
		pool.scale = Vector3(sim.lava[v], 1.0, sim.lava[v])
		_lava.append(pool)


func _build_mud(mud: Array[Dictionary]) -> void:
	if mud.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = MeshUtil.cylinder_mesh(1.0, 1.0, 0.1, 20)
	mm.instance_count = mud.size()
	for i: int in mud.size():
		var r: float = mud[i]["radius"]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(r, 1.0, r)), _v3(mud[i]["pos"] as Vector2) + Vector3.UP * 0.3))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Mud"
	mmi.multimesh = mm
	mmi.material_override = MeshUtil.pbr_mat("brown_mud_02", Color(0.62, 0.5, 0.4), 0.35, 0.0, 0.15, true, false)
	add_child(mmi)


## Skyline set dressing beyond the city (A9 biome kits): scattered around the
## full 360 degrees so it reads as a distant expanse, not an edge fence. Out
## of reach, no collision, one MultiMesh per GLB part so a biome costs a few draws.
func _build_landmarks() -> void:
	var kit: Array = LANDMARKS.get(def.id, []) as Array
	if kit.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([city.city_seed, &"landmarks"])
	var reach: float = city.layout.half_size
	var mats: Dictionary = {
		"caldera": MeshUtil.pbr_mat("volcanic_rock_tiles", Color(0.28, 0.25, 0.23), 0.96, 0.0, 0.10, true, false),
		"lava": MeshUtil.mat(LAVA, 0.55, 0.0, LAVA, 3.4),
		"cliff": MeshUtil.pbr_mat("rock_face_03", Color(0.62, 0.60, 0.58), 0.96, 0.0, 0.08, true, false),
		"boulder": MeshUtil.pbr_mat("rock_face_03", Color(0.58, 0.56, 0.54), 0.96, 0.0, 0.12, true, false),
		"ice": MeshUtil.pbr_mat("snow_02", Color(0.76, 0.88, 0.96), 0.28, 0.05, 0.10, true, false),
	}
	for entry: Array in kit:
		var path: String = entry[0]
		var count: int = entry[1]
		var lo: float = entry[2]
		var hi: float = entry[3]
		var xfs: Array[Transform3D] = []
		for k: int in count:
			var a: float = rng.randf_range(-PI, PI)
			var out: float = reach + rng.randf_range(LANDMARK_BAND.x, LANDMARK_BAND.y)
			var p := Vector3(cos(a) * out, 0.0, sin(a) * out)
			var s: float = rng.randf_range(lo, hi)
			xfs.append(Transform3D(Basis(Vector3.UP, rng.randf_range(-PI, PI)).scaled(Vector3.ONE * s), p))
		_glb_multimesh(path, xfs, "Landmark_" + path.get_file().get_basename(), mats)


## Instances every mesh part of the GLB at each transform. Returns the number
## of MultiMeshInstance3D nodes made (0 when the GLB is missing).
func _glb_multimesh(path: String, xfs: Array[Transform3D], node_name: String, mat_map: Dictionary = {}) -> int:
	if xfs.is_empty() or not ResourceLoader.exists(path):
		return 0
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return 0
	var inst: Node = ps.instantiate()
	var parts: Array = []
	_collect_parts(inst, Transform3D.IDENTITY, parts)
	inst.free()
	for i: int in parts.size():
		var mesh: Mesh = parts[i][0]
		var part_xf: Transform3D = parts[i][1]
		var pname: String = String(parts[i][2]).to_lower()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = xfs.size()
		for k: int in xfs.size():
			mm.set_instance_transform(k, xfs[k] * part_xf)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d" % [node_name, i]
		mmi.multimesh = mm
		for key: String in mat_map:
			if pname.contains(key):
				mmi.material_override = mat_map[key] as Material
				break
		add_child(mmi)
	return parts.size()


static func _collect_parts(node: Node, parent_xf: Transform3D, out: Array) -> void:
	var xf: Transform3D = parent_xf * (node as Node3D).transform if node is Node3D else parent_xf
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null and not String(node.name).begins_with("LOD_"):
		out.append([(node as MeshInstance3D).mesh, xf, String(node.name)])
	for c: Node in node.get_children():
		_collect_parts(c, xf, out)


## Inland river / floodwater surface (no coast or ocean maps anywhere).
func _water_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WATER_SHADER
	m.set_shader_parameter("shallow_color", WATER)
	if ResourceLoader.exists(DETAIL_WATER_NRM):
		m.set_shader_parameter("detail_normal_tex", load(DETAIL_WATER_NRM) as Texture2D)
		m.set_shader_parameter("has_detail_normal", true)
	return m


static func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)
