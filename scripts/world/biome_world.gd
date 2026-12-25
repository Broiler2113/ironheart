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
const LAVA := Color(1.0, 0.36, 0.05)
const SETS: String = "res://assets/textures/materials/"
## A vent's cone (m): half its foot, half its mouth, its height.
const VENT := Vector3(12.0, 4.0, 10.0)
## The least snow on peaks that carry snow slabs (BiomeDef.slabs), all year.
const PEAK_SNOW: float = 0.4
## Snow slabs the rock's shader can show (crag.gdshader `fields`).
const FIELDS: int = 32
## The pools' sheets thin out short of their edge: this much wider reaches.
const SHORE: float = 1.1
## Fires burn out under water this deep (m).
const DOUSE_DEPTH: float = 0.5
## Units wade this deep (m) in the reservoir.
const WADING: float = 4.0
## How high (m) lakes and ponds, and mud pools, lie over the flat ground.
const LAKE_UP: float = 0.08
const MUD_UP: float = 0.1

var def: BiomeDef = null
var sim: BiomeSim = null
var city: City = null
var dam: Building = null

var _dam_cells: int = 0
var _tick: float = 0.0
var _peak_rock: ShaderMaterial = null
var _fields: PackedVector4Array = []  ## the snow slabs on it, as its shader reads them
var _ice: Array[Image] = []  ## per lake: its cells' states, as the ice shader reads them
var _ice_maps: Array[ImageTexture] = []
var _lava: Array[MeshInstance3D] = []
var _water: MeshInstance3D = null
var _basin: Node3D = null  ## the reservoir's water, until it has run out: at its surface
var _doused: bool = false
var _rng := RandomNumberGenerator.new()


func setup(p_city: City, p_def: BiomeDef, features: Dictionary) -> void:
	city = p_city
	def = p_def
	sim = BiomeSim.new(def, features, city.city_seed)
	_rng.seed = hash([city.city_seed, &"biome_fx"])
	_build_peaks(features["peaks"])
	_build_lakes()
	_build_vents(features["vents"])
	_build_mud(features["mud"])
	var d: int = features["dam"]
	if d >= 0:
		dam = city.buildings[d]
		_dam_cells = dam.grid.alive_count
		var reach: float = maxf(GameState.map_half, city.layout.half_size) + 400.0  # to the hills' foot
		_water = MeshUtil.add(piece("lake"), _river({&"lo": Vector3(-reach, -1.0, BiomeGen.RESERVOIR.end.y), &"soft": 30.0}), self)
		_water.scale = Vector3(reach, 1.0, reach)
		_water.visible = false
		_build_reservoir()
		Events.building_damaged.connect(_on_building_damaged)
	Events.explosion.connect(_on_explosion)
	Events.monster_footstep.connect(_on_footstep)
	GameState.biome = self


func _exit_tree() -> void:
	if GameState.biome == self:
		GameState.biome = null


func move_mult(pos: Vector3) -> float:
	return sim.move_mult(pos)


## What here mirrors the world (MirrorView): [how high it stands (m), where it
## is, whether the sun plays on what is in it].
func waters() -> Array[Array]:
	var out: Array[Array] = []
	if _water and _water.visible:
		out.append([_water.position.y, Rect2(-_water.scale.x, BiomeGen.RESERVOIR.end.y, _water.scale.x * 2.0, _water.scale.z), true])
	if _basin:
		out.append([_basin.position.y, BiomeGen.RESERVOIR, true])
	for rc: Rect2 in sim.features["lakes"] as Array[Rect2]:
		out.append([_lake_up(), rc, false])
	for m: Dictionary in sim.features["mud"] as Array[Dictionary]:
		out.append([MUD_UP, Rect2(m["pos"] as Vector2, Vector2.ZERO).grow(float(m["radius"])), false])
	return out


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
		_water.position.y = level
		_water.visible = level > 0.05
		if level > DOUSE_DEPTH:
			_douse()  # every frame: the water spreads as it rises and puts out fires lit since
		if _basin:
			_basin.position.y = sim.reservoir_level()
			if _basin.position.y <= 0.0:
				_basin.queue_free()
				_basin = null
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
	_fields[i].w = 0.0
	_peak_rock.set_shader_parameter(&"fields", _fields)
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
	create_tween().tween_property(_lava[v], "scale", _spread(sim.lava[v]), 1.5)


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

## A piece of the terrain kit (tools/derive_terrain.py): `crag` and `heap`
## fill a unit box, `vent` and `vent_lava` are in metres, `pool` and `lake`
## are flat sheets of radius 1.
static func piece(id: String) -> ArrayMesh:
	return MeshUtil.from_scene(TreeKit.DIR + "terrain_kit.glb", id)


## A biome shader on its real maps (names in SETS).
static func _worn(shader: String, maps: Dictionary, values: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % shader)
	for k: StringName in maps:
		m.set_shader_parameter(k, load("%s%s.jpg" % [SETS, maps[k]]))
	for k: StringName in values:
		m.set_shader_parameter(k, values[k])
	return m


## The rock set `slug` with the relief and shades of the cliff scan, standing
## on the ground's `foot`.
static func _rock(slug: String, foot: Ground.Layer, snow: float, tint: Color = Color.WHITE) -> ShaderMaterial:
	return _worn("crag", {&"rock_albedo": slug + "_albedo", &"rock_normal": slug + "_normal", &"rock_orm": slug + "_orm", &"snow_albedo": "snow_02_albedo"},
		{&"scan_albedo": load(TreeKit.DIR + "crag_albedo.jpg"), &"scan_normal": load(TreeKit.DIR + "crag_normal.jpg"),
		&"layers": load(SETS + "ground_albedo.jpg"), &"foot": foot, &"tint": tint, &"own_rock": 1.0,
		&"snow": maxf(snow, WeatherManager.season_def().snow_cover)})


static func _river(values: Dictionary) -> ShaderMaterial:
	return _worn("river_water", {&"water_normal": "water_normal", &"water_foam": "water_foam"}, values)


## The reservoir: still, deep water behind the dam, whose face pours out where
## the dam is gone.
func _build_reservoir() -> void:
	var rc: Rect2 = BiomeGen.RESERVOIR
	var half: Vector2 = rc.size * 0.5
	_basin = Node3D.new()
	_basin.name = "Reservoir"
	_basin.position.y = BiomeGen.FULL
	add_child(_basin)
	var top := MeshUtil.add(piece("lake"), _river({&"lo": Vector3(-half.x, -1.0, -half.y), &"hi": Vector3(half.x, 1.0, half.y),
		&"speed": 0.5, &"shallow": Color(0.21, 0.29, 0.26), &"deep": Color(0.06, 0.12, 0.13)}), _basin, _v3(rc.get_center()))
	top.scale = Vector3.ONE * half.length() * 1.2
	var face := MeshUtil.add(piece("lake"), _river({&"lo": Vector3(-half.x, -BiomeGen.FULL, -1.0), &"hi": Vector3(half.x, 0.0, 1.0),
		&"speed": 16.0, &"churn": 0.5}), _basin, _v3(Vector2(0.0, rc.end.y)), Vector3(90.0, 0.0, 0.0))
	face.scale = Vector3.ONE * half.length() * 1.2
	var bed: StaticBody3D = _solid(_v3(rc.get_center()) + Vector3.DOWN * BiomeGen.FULL, half, half, BiomeGen.FULL - WADING, _basin)
	bed.collision_layer = Layers.SHALLOWS


## A frustum of rock to stand on and be stopped by.
func _solid(at: Vector3, base: Vector2, top: Vector2, h: float, parent: Node3D = self) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	body.position = at
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = Building.frustum_points(base, top, h)
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	return body


func _build_peaks(peaks: Array[Dictionary]) -> void:
	if peaks.is_empty():
		return
	_peak_rock = _rock("rock_face_03", Ground.Layer.STONES, PEAK_SNOW if def.slabs > 0 else 0.0, Color(0.72, 0.86, 1.02))
	for s: Dictionary in sim.features["slabs"]:
		var at: Vector3 = s["pos"]
		_fields.append(Vector4(at.x, at.y, at.z, def.slab_size.x))
	_fields.resize(FIELDS)
	_peak_rock.set_shader_parameter(&"fields", _fields)
	for p: Dictionary in peaks:
		var rc: Rect2 = p["rect"]
		var h: float = p["height"]
		_solid(_v3(rc.get_center()), rc.size * 0.5, rc.size * 0.5 * def.peak_top, h)
		var m := MeshUtil.add(piece("crag"), _peak_rock, self, _v3(rc.get_center()))
		m.basis = Basis.from_scale(Vector3(rc.size.x, h, rc.size.y)) * Basis(Vector3.UP, float(_rng.randi() % 4) * PI * 0.5)
		m.layers |= Layers.RENDER_MIRROR


## Lakes under ice, or, where the biome has none (`ice_hp`), open ponds.
func _build_lakes() -> void:
	var lakes: Array[Rect2] = sim.features["lakes"]
	var pond: ShaderMaterial = null
	if not lakes.is_empty() and def.ice_hp <= 0.0:
		pond = Ground.worn("pond")
		pond.set_shader_parameter(&"water_normal", load(SETS + "water_normal.jpg"))
		pond.set_shader_parameter(&"bed", Ground.BIOMES[def.id][0])
	for l: int in lakes.size():
		if pond:
			_lake(lakes[l], pond)
			continue
		_ice.append(Image.create(sim.ice_dims[l].x, sim.ice_dims[l].y, false, Image.FORMAT_L8))
		_ice_maps.append(ImageTexture.create_from_image(_ice[l]))
		_lake(lakes[l], _worn("ice_lake", {&"ice_albedo": "lake_ice_albedo", &"ice_normal": "lake_ice_normal",
			&"snow_albedo": "snow_02_albedo", &"water_normal": "water_normal"},
			{&"cells": _ice_maps[l], &"corner": lakes[l].position, &"span": Vector2(sim.ice_dims[l]) * def.ice_cell}))


func _lake(rc: Rect2, wears: ShaderMaterial) -> void:
	var sheet := MeshUtil.add(piece("lake"), wears, self, _v3(rc.get_center()) + Vector3.UP * _lake_up())
	sheet.scale = Vector3(rc.size.x * 0.5, 1.0, rc.size.y * 0.5)


## A city's lies on a block's slab.
func _lake_up() -> float:
	return LAKE_UP + (WorldGen.Pieces.PAD if def.archetypes.is_empty() else 0.0)


## Shows one ice cell's state: whole, cracked, broken (open water).
func _paint_ice(c: Vector2i) -> void:
	var wide: int = sim.ice_dims[c.x].x
	_ice[c.x].set_pixel(c.y % wide, floori(float(c.y) / float(wide)), Color.WHITE * (0.5 * float(sim.state(sim.ice[c.x][c.y]))))
	_ice_maps[c.x].update(_ice[c.x])


func _build_vents(vents: Array[Vector2]) -> void:
	if vents.is_empty():
		return
	var rock: ShaderMaterial = _rock("basalt", Ground.Layer.ASH, 0.0, Color(1.9, 1.45, 1.32))
	var lava: ShaderMaterial = _worn("lava_pool", {&"flow_albedo": "lava_flow_albedo", &"flow_normal": "lava_flow_normal",
		&"flow_emission": "lava_flow_emission", &"crust_albedo": "lava_crust_albedo", &"crust_normal": "lava_crust_normal",
		&"crust_emission": "lava_crust_emission"})
	for v: int in vents.size():
		var at: Vector3 = _v3(vents[v])
		_solid(at, Vector2.ONE * VENT.x, Vector2.ONE * VENT.y, VENT.z)
		MeshUtil.add(piece("vent"), rock, self, at).rotation.y = float(_rng.randi() % 4) * PI * 0.5
		MeshUtil.add(piece("vent_lava"), lava, self, at)
		var pool := MeshUtil.add(piece("pool"), lava, self, at + Vector3.UP * 0.12)
		pool.scale = _spread(sim.lava[v])
		_lava.append(pool)
		var glow := OmniLight3D.new()
		glow.light_color = LAVA
		glow.light_energy = 8.0
		glow.omni_range = 70.0
		glow.position = at + Vector3.UP * 16.0
		add_child(glow)
		VfxManager.lights.add(glow, 3.0)


func _build_mud(mud: Array[Dictionary]) -> void:
	if mud.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = piece("pool")
	mm.instance_count = mud.size()
	for i: int in mud.size():
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(_spread(float(mud[i]["radius"]))),
			_v3(mud[i]["pos"] as Vector2) + Vector3.UP * MUD_UP))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Mud"
	mmi.multimesh = mm
	mmi.material_override = _worn("bog", {&"slime_albedo": "slime_albedo", &"slime_normal": "slime_normal",
		&"mud_albedo": "brown_mud_02_albedo", &"mud_normal": "brown_mud_02_normal"})
	add_child(mmi)


static func _spread(radius: float) -> Vector3:
	return Vector3(radius * SHORE, 1.0, radius * SHORE)


static func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)
