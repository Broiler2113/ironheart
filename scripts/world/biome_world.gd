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
## the water rises, the water slows and puts the fires out. Water answers
## whatever touches it (`surface`, `splash`, `Ripples`): feet, falling debris,
## shots and blasts throw it up and send rings over it.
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
## Units wade this deep (m) in the reservoir and in the ponds' middles.
const WADING: float = 4.0
## In the water things slow down (1/s) and fall this fast (m/s2).
const DRAG: float = 3.0
const SINK: float = 6.0
## A leg that wades: the width (m) and force (1/s, per m/s) it pushes with,
## for a unit `TALL` m high, which leaves a splash of size 1 at each step in.
## About every BOW m of its way it throws up spray, most at BOW_FAST m/s.
const LEG: float = 3.6
const PUSH: float = 2.2
const TALL: float = 30.0
const BOW: float = 7.0
const BOW_FAST: float = 30.0
## How high (m) lakes and ponds, and mud pools, lie over the flat ground.
const LAKE_UP: float = 0.08
const MUD_UP: float = 0.1

var def: BiomeDef = null
var sim: BiomeSim = null
var city: City = null
var dam: Building = null
var ripples: Ripples = null  ## none on a dry map

var _dam_cells: int = 0
var _tick: float = 0.0
var _peak_rock: ShaderMaterial = null
var _fields: PackedVector4Array = []  ## the snow slabs on it, as its shader reads them
var _ice: Array[Image] = []  ## per lake: its cells' states, as the ice shader reads them
var _ice_maps: Array[ImageTexture] = []
var _lava: Array[MeshInstance3D] = []
var _water: MeshInstance3D = null
var _flood: Node3D = null  ## at its surface: what falls into it
var _basin: Node3D = null  ## the reservoir's water, until it has run out: at its surface
var _doused: bool = false
var _top: float = -INF  ## no water stands higher (m)
var _feet: Dictionary = {}  ## unit -> where its feet were a tick ago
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
		_flood = Node3D.new()
		_flood.position.y = -20.0
		add_child(_flood)
		_catch(Rect2(-reach, BiomeGen.RESERVOIR.end.y, reach * 2.0, reach), 0.0, 10.0, _flood)
		_build_reservoir()
		Events.building_damaged.connect(_on_building_damaged)
	if not waters().is_empty():
		ripples = Ripples.new()
		city.debris.registry.land = sim
		_top = BiomeGen.FULL if dam else _lake_up() + 1.0
	Events.explosion.connect(_on_explosion)
	Events.monster_footstep.connect(_on_footstep)
	GameState.biome = self


func _exit_tree() -> void:
	if ripples:
		ripples.close()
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
		out.append([_lake_up(), rc, def.ice_hp <= 0.0])
	for m: Dictionary in sim.features["mud"] as Array[Dictionary]:
		out.append([MUD_UP, Rect2(m["pos"] as Vector2, Vector2.ZERO).grow(float(m["radius"])), false])
	return out


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"biome_world.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	if ripples:
		_wade(delta)
		var cam: Camera3D = get_viewport().get_camera_3d()
		ripples.step(delta, _v2(cam.global_position) if cam else Vector2.ZERO)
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
		_flood.position.y = level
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


# --- water ----------------------------------------------------------------------------

## How high (m) open water stands at `p`; -INF on dry land.
func surface(p: Vector2) -> float:
	var top: float = -INF
	if sim.open_water(p):
		top = _lake_up()
	elif (sim.features["mud"] as Array[Dictionary]).any(func(m: Dictionary) -> bool: return p.distance_to(m["pos"] as Vector2) < float(m["radius"])):
		top = MUD_UP
	if _basin and BiomeGen.RESERVOIR.has_point(p):
		top = _basin.position.y
	elif _water and _water.visible and p.y > BiomeGen.RESERVOIR.end.y:
		top = _water.position.y
	return top


## Where the way from `a` to `b` goes into the water; INF: nowhere.
func crossing(a: Vector3, b: Vector3) -> Vector3:
	if ripples and b.y < _top and a.y > b.y:
		var level: float = surface(_v2(a.lerp(b, clampf((a.y - _lake_up()) / (a.y - b.y), 0.0, 1.0))))
		if a.y >= level and b.y < level:
			return a.lerp(b, (a.y - level) / (a.y - b.y))
	return Vector3.INF


## Something of `size` (1: a mech's foot) hits the water at `p`, or drives
## through it with `carry` m/s: it throws up spray and rings run out. Mud
## only heaves.
func splash(p: Vector2, size: float, carry := Vector3.ZERO) -> void:
	ripples.drop(p, size)
	var at := Vector3(p.x, surface(p), p.y)
	if at.y > -INF and (sim.features["mud"] as Array).is_empty():
		var big: bool = size > 0.25
		VfxManager.spawn(&"water_splash" if big else &"water_hit", at, Vector3.UP, pow(size, 0.6) if big else size * 8.0, carry)
		AudioManager.play_3d(&"water_splash" if big else &"water_hit", at, size)


## Water raises no dust: what would raise it at `pos` splashes instead. False
## on dry land.
func splashes(pos: Vector3, size: float) -> bool:
	if ripples == null or pos.y > surface(_v2(pos)) + 1.0:
		return false
	splash(_v2(pos), size)
	return true


## Every leg in the water pushes it along; a foot that comes down into it splashes.
func _wade(delta: float) -> void:
	for unit: Node3D in [GameState.mech, GameState.monster] + GameState.enemy_mechs:
		if not is_instance_valid(unit) or not (unit is Mech or unit is Monster):  # the shooting range's dummy has no feet
			continue
		var feet: PackedVector3Array = (unit as Mech).body.feet() if unit is Mech else (unit as Monster).body.feet()
		var was: PackedVector3Array = _feet.get(unit, feet)
		_feet[unit] = feet
		var size: float = ((unit as Monster).stats.height if unit is Monster else TALL) / TALL
		for i: int in feet.size():
			var p: Vector2 = _v2(feet[i])
			var top: float = surface(p)
			if feet[i].y >= top:
				continue
			var way: Vector3 = (feet[i] - was[i]) / delta
			if was[i].y >= top:
				splash(p, size * clampf(-way.y / 12.0, 0.3, 2.0))
			var push: Vector2 = _v2(way)
			if push.length_squared() > 1.0:
				ripples.stir(p, LEG * pow(size, 0.7), 0.0, push * PUSH, clampf(push.length() / BOW_FAST, 0.0, 0.8))
				if _rng.randf() < push.length() * delta / (BOW * size):
					splash(p + push.normalized() * LEG * size, size * clampf(push.length() / BOW_FAST, 0.0, 1.0), _v3(push) * 0.4)


## What falls in at `rc`, whose water stands `top` m high and is `deep`,
## splashes; it sinks slowly, unless it falls on ice (`still`).
func _catch(rc: Rect2, top: float, deep: float, parent: Node3D = self, still: bool = true) -> void:
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = Layers.DEBRIS
	area.monitorable = false
	if still:
		area.linear_damp_space_override = Area3D.SPACE_OVERRIDE_COMBINE
		area.linear_damp = DRAG
		area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
		area.gravity = SINK
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(rc.size.x, deep, rc.size.y)
	cs.shape = box
	area.add_child(cs)
	area.position = _v3(rc.get_center()) + Vector3.UP * (top - deep * 0.5)
	area.body_entered.connect(_on_fallen_in)
	parent.add_child(area)


func _on_fallen_in(body: Node3D) -> void:
	var b := body as RigidBody3D
	if b and b.linear_velocity.y < -3.0 and surface(_v2(b.global_position)) > -INF:
		splash(_v2(b.global_position), clampf(pow(b.mass / 0.4, 1.0 / 3.0) * 0.35 * clampf(b.linear_velocity.y / -15.0, 0.4, 1.4), 0.15, 3.0))


# --- events ---------------------------------------------------------------------------

func _on_explosion(pos: Vector3, radius: float, damage: float) -> void:
	_impact(pos, radius, damage)
	if ripples and damage > 40.0 and absf(pos.y - surface(_v2(pos))) < radius * 0.5:
		splash(_v2(pos), clampf(radius * 0.2, 0.5, 4.0))


func _on_footstep(pos: Vector3, strength: float) -> void:
	var body: float = (GameState.monster as Monster).stats.body_scale if GameState.monster is Monster else 1.0
	_impact(pos, 4.0, def.step_force * strength * body)


func _impact(pos: Vector3, radius: float, force: float) -> void:
	for c: Vector2i in sim.impact(Vector2(pos.x, pos.z), radius, force):
		_paint_ice(c)
		if sim.state(sim.ice[c.x][c.y]) == BiomeSim.Ice.BROKEN:
			var at: Vector2 = sim.cell_rect(c.x, c.y).get_center()
			VfxManager.spawn(&"debris_dust", Vector3(at.x, 0.5, at.y), Vector3.UP, 0.6)
			var m: Node3D = GameState.mech
			if is_instance_valid(m) and Vector2(m.global_position.x, m.global_position.z).distance_to(at) < 30.0:
				Comms.say(&"ice")
	for i: int in sim.trigger(pos, radius, force):
		_avalanche(i)


func _on_building_damaged(b: Node, _cells: int) -> void:
	if b != dam or sim.breached or _dam_cells <= 0:
		return
	if 1.0 - float(dam.grid.alive_count) / float(_dam_cells) >= def.dam_breach:
		sim.breach()
		Comms.say(&"dam_breach")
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
	Comms.say(&"avalanche")


func _warn(v: int) -> void:
	var at: Vector3 = _v3((sim.features["vents"] as Array[Vector2])[v])
	Comms.say(&"eruption")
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
	_catch(rc, 0.0, BiomeGen.FULL, _basin)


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
		pond.set_shader_parameter(&"water_foam", load(SETS + "water_foam.jpg"))
		pond.set_shader_parameter(&"bed", Ground.BIOMES[def.id][0])
	for l: int in lakes.size():
		if pond:
			_lake(lakes[l], pond)
			_catch(lakes[l], _lake_up(), WADING + _lake_up())
			continue
		_ice.append(Image.create(sim.ice_dims[l].x, sim.ice_dims[l].y, false, Image.FORMAT_L8))
		_ice_maps.append(ImageTexture.create_from_image(_ice[l]))
		_lake(lakes[l], _worn("ice_lake", {&"ice_albedo": "lake_ice_albedo", &"ice_normal": "lake_ice_normal",
			&"snow_albedo": "snow_02_albedo", &"water_normal": "water_normal", &"water_foam": "water_foam"},
			{&"cells": _ice_maps[l], &"corner": lakes[l].position, &"span": Vector2(sim.ice_dims[l]) * def.ice_cell}))
		_catch(lakes[l], _lake_up() + 1.0, 1.0, self, false)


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
		&"mud_albedo": "brown_mud_02_albedo", &"mud_normal": "brown_mud_02_normal", &"water_foam": "water_foam"})
	add_child(mmi)


static func _spread(radius: float) -> Vector3:
	return Vector3(radius * SHORE, 1.0, radius * SHORE)


static func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)


static func _v2(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)
