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
	var d: int = features["dam"]
	if d >= 0:
		dam = city.buildings[d]
		_dam_cells = dam.grid.alive_count
		_water = MeshUtil.add(MeshUtil.box_mesh(Vector3(city.layout.half_size * 2.0, 1.0, city.layout.half_size - BiomeGen.DAM_Z)),
			MeshUtil.unshaded(WATER, true), self, Vector3(0.0, -1.0, (city.layout.half_size + BiomeGen.DAM_Z) * 0.5))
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
		if level > DOUSE_DEPTH and not _doused:
			_douse()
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
	_doused = true
	for f: Fire in city.fires():
		if sim.water_depth(f.global_position) > 0.0:
			f.queue_free()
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
	mmi.material_override = MeshUtil.mat(City.snowed(def.edge, 0.4), 1.0)
	add_child(mmi)


func _build_slabs(slabs: Array[Dictionary]) -> void:
	var mat := MeshUtil.mat(City.snowed(SNOW.darkened(0.15)), 0.9)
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
	var rock := MeshUtil.mat(Color(0.1, 0.09, 0.08), 1.0)
	var glow := MeshUtil.mat(LAVA, 0.6, 0.0, LAVA, 3.0)
	var disc := MeshUtil.cylinder_mesh(1.0, 1.0, 0.1, 24)
	for v: int in vents.size():
		var at: Vector3 = _v3(vents[v])
		MeshUtil.add(cone, rock, self, at)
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
	mmi.material_override = MeshUtil.mat(MUD, 0.35)
	add_child(mmi)


static func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)
