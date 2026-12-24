class_name Arena
extends Node3D
## The fight arena: environment, ground, bounds, city, mech, monster, HUD
## and the fight flow (intro, pause, end screens). Registers live references
## in GameState.

## Playable city half extent: 1.28 km square. The visual horizon extends far
## past it (data/world/horizon.tres), so the city reads as boundless.
const MECH_START := Vector3(0.0, 0.0, 170.0)
const DUMMY_POS := Vector3(0.0, 0.0, 60.0)
const MONSTER_START := Vector3(0.0, 0.0, -60.0)
## Frames the loading screen covers (shader compiles, VfxManager.prewarm).
const LOADING_FRAMES: int = 6
## The most seconds spent on the far city's stand-ins before the fight shows
## (what is left comes in while it runs).
const FAR_LOAD: float = 5.0

var env_nodes: Dictionary = {}
var mech: Mech = null
var projectiles: ProjectileManager = null
var hud: Hud = null
var monster: Monster = null
var city: City = null
## Weapons-range mode: a static target dummy instead of the monster.
var use_target_dummy: bool = false
## False for the flat greybox arena (spec v2 M1): no city.
var build_city: bool = true
## Draws the weather and runs its clock during the fight.
var weather: WeatherView = null
## Play the intro before the fight (scenarios start straight in).
var play_intro: bool = true
## The monster's stats; null = the run's generated monster for this
## mission (MonsterGenerator) during a run, else the hand-made one.
var monster_stats: MonsterStats = null
## Enemy mechs to fight instead of the monster (SquadBuilder specs; the
## balance duels and their smoke scenario). Empty: the usual opponent.
var enemy_squad: Array[Dictionary] = []
## The biome; null: a capture's "biome:<id>", else the run node's, else the city.
var biome: BiomeDef = null
## A run's mission: its objective (null outside a run).
var mission: MissionTracker = null
var flow: FightFlow = null
var horizon_def: HorizonDef = null
var _loading: LoadingScreen = null
## Spec v2.3 2.4: steps render scale and effects to hold Settings.target_fps.
var governor: PerfGovernor = null
## Half the side of the mission map (m): set before _ready, else the run
## node's (RunMapConfig.map_half_for), a capture's "map:<m>", or Small. The
## fight core (City.build) sits in the middle; a ChunkStreamer brings what
## stands on the blocks, there and out to the edge; the horizon starts past it.
var map_half: float = 0.0
var streamer: ChunkStreamer = null
## The city's seed. 0: a capture's "city:<seed>", else the run node's, else a new one every fight.
var city_seed: int = 0
## Where the monster starts (a Hunt: MissionDef.start_distance from the mech).
var monster_start: Vector3 = MONSTER_START
var _loading_frames: int = 0


func _ready() -> void:
	var node: RunMap.MapNode = RunState.current() if RunState.active else null
	if biome == null:
		var b: String = DebugOverlay.setup_value("biome")
		biome = BiomeDef.get_def(StringName(b) if b != "" else (node.biome if node else &"city"))
	var cap_w: String = DebugOverlay.setup_value("weather")
	var cap_t: String = DebugOverlay.setup_value("time")
	if cap_w != "" or cap_t != "":
		var cap_s: String = DebugOverlay.setup_value("season")
		WeatherManager.set_plan(
			StringName(cap_w) if cap_w != "" else &"clear",
			StringName(cap_s) if cap_s != "" else (&"winter" if biome.id == &"tundra" else &"summer"),
			StringName(cap_t) if cap_t != "" else &"day")
	WeatherManager.roll(RunState.node_rng(node, &"weather") if node else RunRng.stream(&"weather"), biome)
	horizon_def = load(HorizonWorld.DEF_PATH) as HorizonDef
	if map_half <= 0.0:
		var cap_m: String = DebugOverlay.setup_value("map")
		var maps: RunMapConfig = RunMapConfig.get_config()
		map_half = cap_m.to_float() if cap_m != "" else (maps.map_half_for(node) if node else maps.map_half[0])
	GameState.map_half = map_half
	env_nodes = EnvironmentBuilder.build(self)
	_apply_quality()
	Settings.changed.connect(_apply_quality)
	_build_ground()
	_build_bounds()
	GameState.reset_fight()
	VfxManager.clear()
	if build_city:
		city = City.new()
		city.name = "City"
		add_child(city)
		if city_seed == 0:
			city_seed = DebugOverlay.setup_value("city").to_int()
		if city_seed == 0:
			city_seed = (RunState.node_rng(node, &"city") if node else RunRng.stream(&"map")).randi()
		city.build(null, biome, map_half, city_seed)
		GameState.city = city
		var world := BiomeWorld.new()
		world.name = "Biome"
		add_child(world)
		world.setup(city, biome, city.features)
		var horizon := HorizonWorld.new()
		horizon.name = "HorizonWorld"
		add_child(horizon)
		var horizon_seed := RandomNumberGenerator.new()
		horizon_seed.seed = RunRng.derive(&"horizon")
		horizon.setup(map_half, biome, horizon_seed.randi(), horizon_def)
		_build_streamer()
	projectiles = ProjectileManager.new()
	projectiles.name = "Projectiles"
	add_child(projectiles)
	GameState.projectiles = projectiles
	mech = Mech.new()
	mech.name = "Mech"
	mech.position = MECH_START
	add_child(mech)
	GameState.mech = mech
	projectiles.shield_provider = mech
	weather = WeatherView.new()
	weather.name = "Weather"
	add_child(weather)
	weather.setup(env_nodes, mech)
	var mdef: MissionDef = RunMapConfig.get_config().mission(node.mission) if node and node.combat() else null
	var node_idx: int = RunState.path.back() if RunState.active and not RunState.path.is_empty() else -1
	var is_rival_node: bool = RunState.active and RunState.rival != null and node_idx >= 0 and RunState.rival.is_node(node_idx)
	var is_mech_mission: bool = mdef != null and mdef.is_mech_mission() and not use_target_dummy and monster_stats == null
	if use_target_dummy:
		var dummy := TargetDummy.new()
		dummy.name = "TargetDummy"
		dummy.position = DUMMY_POS
		add_child(dummy)
		GameState.monster = dummy
	elif not enemy_squad.is_empty():
		SquadBuilder.spawn_squad(self, enemy_squad, MONSTER_START, RunState.depth, mech)
	elif is_mech_mission:
		var specs: Array[Dictionary] = SquadBuilder.plan_mission(node.node_seed, node.region, mdef.kind,
			RunState.rival, is_rival_node, false)
		SquadBuilder.spawn_squad(self, specs, MONSTER_START, RunState.depth, mech, RunState.rival)
	else:
		monster = Monster.new()
		monster.name = "Monster"
		var gen: String = DebugOverlay.setup_value("monster")  # capture: "monster:<seed>[,size:<0-2>]"
		if gen != "":
			var size: String = DebugOverlay.setup_value("size")
			monster_stats = MonsterGenerator.generate(gen.to_int(), size.to_int() if size != "" else -1)
		monster.stats = monster_stats if monster_stats or not RunState.active else MonsterGenerator.for_mission()
		if mdef and mdef.start_distance.y > 0.0:
			monster_start = _far_start(mdef.start_distance, RunState.node_rng(node, &"spawn"))
		monster.position = monster_start
		monster.rotation.y = facing(monster_start, MECH_START)
		add_child(monster)
		GameState.monster = monster
		if monster.stats.apex != &"" and city:
			var director := ApexDirector.new()
			director.name = "Apex"
			add_child(director)
			director.setup(ApexDef.get_def(monster.stats.apex), monster, city)
		if is_rival_node and monster_stats == null:
			var r_specs: Array[Dictionary] = SquadBuilder.plan_mission(node.node_seed, node.region,
				MissionDef.Kind.DUEL, RunState.rival, true, false)
			SquadBuilder.spawn_squad(self, r_specs, Vector3(62.0, 0.0, -30.0), RunState.depth, mech, RunState.rival)
	if node and node.combat() and (monster != null or is_mech_mission):
		mission = MissionTracker.new()
		mission.name = "Mission"
		add_child(mission)
		mission.setup(self, mdef, node.bonus, node)
	hud = Hud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.setup(mech)
	flow = FightFlow.new()
	flow.name = "FightFlow"
	add_child(flow)
	flow.setup(self, play_intro and monster != null)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_loading = LoadingScreen.new()
	add_child(_loading)
	if streamer:
		_stream()
		streamer.load_now(FAR_LOAD if DisplayServer.get_name() != "headless" else 0.0)


## The rotation.y that faces `to` from `from` (a node's forward is -Z).
static func facing(from: Vector3, to: Vector3) -> float:
	var d: Vector3 = to - from
	return atan2(-d.x, -d.z)


## A Hunt's start: `range` metres from the mech in a direction drawn from
## `r`, kept inside the map.
func _far_start(range_m: Vector2, r: RandomNumberGenerator) -> Vector3:
	var a: float = r.randf() * TAU
	var dir := Vector3(sin(a), 0.0, cos(a))
	if biome.dam:
		dir.z = absf(dir.z)  # not behind the reservoir
	var edge: float = map_half - 150.0
	var reach: float = INF
	for k: int in [0, 2]:
		if absf(dir[k]) > 0.001:
			reach = minf(reach, (edge * signf(dir[k]) - MECH_START[k]) / dir[k])
	var p: Vector3 = MECH_START + dir * minf(r.randf_range(range_m.x, range_m.y), reach)
	if city == null:
		return p
	var at: Vector2 = city.gen.streets.crossing_near(Vector2(p.x, p.z))  # clear of the buildings
	return Vector3(at.x, 0.0, at.y)


## What stands on the city's blocks, streamed in around the fight.
func _build_streamer() -> void:
	streamer = ChunkStreamer.new()
	streamer.name = "Streamer"
	add_child(streamer)
	streamer.setup(city.gen, city)


## Streams around the mech and the monster (both stand on real buildings).
func _stream() -> void:
	var extra: Array[Vector2] = []
	var m: Node3D = GameState.monster
	if is_instance_valid(m):
		extra.append(Vector2(m.global_position.x, m.global_position.z))
	streamer.set_focus(Vector2(mech.global_position.x, mech.global_position.z), Vector2(mech.velocity.x, mech.velocity.z), extra)


func is_loading() -> bool:
	return _loading != null


## The loading screen stays up while the first frames compile shaders and
## every effect is fired once behind it.
func _process(_delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(_delta)
	PerfProbe.stop(&"arena.process", probe_t0)


func _probed_process(_delta: float) -> void:
	governor.tick(_delta, get_viewport(), env_nodes)
	if city and city.ambient:
		city.ambient.density = governor.value(PerfGovernor.Knob.AMBIENT)
	if streamer and Engine.get_process_frames() % 6 == 0:  # re-ranking every chunk is a few hundred lookups
		_stream()
	if _loading == null:
		return
	_loading_frames += 1
	if _loading_frames == 2:
		VfxManager.prewarm(mech.aim_origin() + mech.aim_direction() * 60.0)
	elif _loading_frames >= LOADING_FRAMES:
		_loading.queue_free()
		_loading = null


func _exit_tree() -> void:
	AudioManager.stop_all()
	GameState.mech = null
	GameState.monster = null
	GameState.city = null
	GameState.projectiles = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## DebugOverlay --capture-setup hook: "aerial" looks over the map from high
## above its south edge; "street" down a street from a lamp post's height
## (the traffic and crowds), "panic" down one towards the monster; "cracks"
## breaks the windshield.
func debug_capture_setup(setup: String) -> void:
	var toks: PackedStringArray = setup.split(",")
	if toks.has("cracks") and GameState.mech and GameState.mech.cockpit:  # spec v2.4 R3 review: the glass's real cracks
		for uv: Vector2 in [Vector2(0.3, 0.45), Vector2(0.68, 0.35), Vector2(0.55, 0.7)]:
			GameState.mech.cockpit.glass_state.impact(uv, 0.9)
	if toks.has("aerial") or ((toks.has("street") or toks.has("panic")) and city and city.ambient):
		var cam := Camera3D.new()
		cam.far = 6000.0
		add_child(cam)
		if toks.has("aerial"):
			cam.look_at_from_position(Vector3(0.0, 560.0, 1050.0), Vector3(0.0, 0.0, -80.0))
		else:
			var beast := Vector2(monster.global_position.x, monster.global_position.z) if monster else Vector2.ZERO
			var pilot := Vector2(GameState.mech.global_position.x, GameState.mech.global_position.z)
			var best: float = -INF
			for rd: AmbientSim.Road in city.ambient.sim.net.roads.values():
				for m: float in [rd.ends.x + 8.0, (rd.ends.x + rd.ends.y) * 0.5]:
					var a: Vector2 = rd.street.point(m, rd.street.width * 0.3)
					var b: Vector2 = rd.street.point(m + 120.0)
					# "street": the calm ones, past its reach but not the crowds'; "panic": those that lead to it
					var good: float = -absf(b.distance_to(beast) - 60.0) if toks.has("panic") \
						else minf(minf(a.distance_to(beast), b.distance_to(beast)), 430.0) - maxf(maxf(a.distance_to(pilot), b.distance_to(pilot)) - 260.0, 0.0)
					if m + 130.0 < rd.ends.y and a.length() < 900.0 and good + rd.street.width > best:
						best = good + rd.street.width
						cam.look_at_from_position(Vector3(a.x, 9.0, a.y), Vector3(b.x, 0.0, b.y))
		cam.make_current()


func _apply_quality() -> void:
	EnvironmentBuilder.apply_quality(env_nodes["environment"] as Environment, env_nodes["sun"] as DirectionalLight3D, get_viewport(), Settings.quality_preset(),
		(env_nodes["world_environment"] as WorldEnvironment).camera_attributes as CameraAttributesPractical)
	if governor == null:
		governor = PerfGovernor.new()
	governor.set_tier(Settings.quality_preset())
	governor.apply(get_viewport(), env_nodes, Settings.quality_preset())


func _build_ground() -> void:
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = Layers.WORLD
	ground.collision_mask = 0
	var extent: float = (map_half + (horizon_def.ground_margin if horizon_def else 1500.0)) * 2.0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(extent, 2.0, extent)
	cs.shape = shape
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	var town: float = map_half - (load(StreamWorld.WORLD_PATH) as WorldLayout).edge_margin if build_city else 0.0
	ground.add_child(Ground.plane(extent, biome.id if biome else &"city", town))
	add_child(ground)


func _build_bounds() -> void:
	var walls := StaticBody3D.new()
	walls.name = "Bounds"
	walls.collision_layer = Layers.WORLD
	walls.collision_mask = 0
	# The invisible containment is the map's edge, where its blocks end and
	# before the horizon rings; no fight ends at a visible square wall.
	var reach: float = map_half
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var cs := CollisionShape3D.new()
		var plane := WorldBoundaryShape3D.new()
		plane.plane = Plane(n, -reach)
		cs.shape = plane
		walls.add_child(cs)
	add_child(walls)

