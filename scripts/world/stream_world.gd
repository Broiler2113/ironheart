class_name StreamWorld
extends Node3D
## The large streamed city (spec v2 M12, the second risk prototype): a
## 5 x 5 km map of downtown, suburbs and industry around two open avenues,
## streamed by a ChunkStreamer, with the origin shifted to keep the mech
## near (0, 0, 0). The mech roams it; there is no monster or fight flow
## yet. `map` holds everything placed in map coordinates (ground, bounds,
## city, streamer) and sits at -WorldOrigin.offset.

const WORLD_PATH: String = "res://data/world/world_layout.tres"

## Where the mech starts, in map metres (on the east-west avenue).
var start := Vector3(-2350.0, 0.0, 0.0)
var map_seed: int = 0
var world: WorldLayout = null
var gen: WorldGen = null
var map: Node3D = null
var city: City = null
var streamer: ChunkStreamer = null
var mech: Mech = null
var env_nodes: Dictionary = {}
var governor: PerfGovernor = null


func _ready() -> void:
	world = load(WORLD_PATH) as WorldLayout
	WorldOrigin.reset()
	WorldOrigin.offset = Vector3(start.x, 0.0, start.z)
	GameState.reset_fight()
	VfxManager.clear()
	WeatherManager.roll(RunRng.stream(&"weather"))  # the streamed city: no biome
	env_nodes = EnvironmentBuilder.build(self)
	EnvironmentBuilder.apply_quality(env_nodes["environment"] as Environment, env_nodes["sun"] as DirectionalLight3D, get_viewport(), Settings.quality_preset(),
		(env_nodes["world_environment"] as WorldEnvironment).camera_attributes as CameraAttributesPractical)
	governor = PerfGovernor.new()
	governor.apply(get_viewport(), env_nodes, Settings.quality_preset())
	map = Node3D.new()
	map.name = "Map"
	map.position = -WorldOrigin.offset
	add_child(map)
	_build_ground()
	city = City.new()
	city.name = "City"
	map.add_child(city)
	if map_seed == 0:
		map_seed = RunRng.stream(&"map").randi()
	city.build_streamed(null, map_seed)
	GameState.city = city
	gen = WorldGen.new(world, city.layout, map_seed)
	streamer = ChunkStreamer.new()
	streamer.name = "Streamer"
	map.add_child(streamer)
	streamer.setup(gen, city)
	var projectiles := ProjectileManager.new()
	projectiles.name = "Projectiles"
	add_child(projectiles)
	GameState.projectiles = projectiles
	mech = Mech.new()
	mech.name = "Mech"
	mech.position = WorldOrigin.to_scene(start)
	add_child(mech)
	mech.legs_heading = -PI * 0.5  # facing +x, along the avenue
	GameState.mech = mech
	projectiles.shield_provider = mech
	var hud := Hud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.setup(mech)
	GameState.flow = GameState.Flow.FIGHT
	var weather := WeatherView.new()
	weather.name = "Weather"
	add_child(weather)
	weather.setup(env_nodes, mech)
	_follow()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	AudioManager.stop_all()
	GameState.mech = null
	GameState.city = null
	GameState.projectiles = null
	WorldOrigin.reset()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Esc goes back to the main menu (no pause menu here yet).
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


func _process(_delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(_delta)
	PerfProbe.stop(&"stream_world.process", probe_t0)


func _probed_process(_delta: float) -> void:
	governor.tick(_delta, get_viewport(), env_nodes)
	_follow()


## Shifts the origin when the mech strays too far, then streams around it.
func _follow() -> void:
	var p: Vector3 = mech.global_position
	if Vector2(p.x, p.z).length() > world.shift_distance:
		WorldOrigin.shift([map, mech] as Array[Node3D], Vector3(p.x, 0.0, p.z))
	var m: Vector3 = WorldOrigin.to_map(mech.global_position)
	streamer.set_focus(Vector2(m.x, m.z), Vector2(mech.velocity.x, mech.velocity.z))


func _build_ground() -> void:
	var horizon := HorizonWorld.new()
	horizon.name = "HorizonWorld"
	var def := load(HorizonWorld.DEF_PATH) as HorizonDef
	var size: float = (world.map_half + def.ground_margin) * 2.0
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = Layers.WORLD
	ground.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size, 2.0, size)
	cs.shape = shape
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	ground.add_child(Ground.plane(size, &"city", load(City.LAYOUT_PATH) as CityLayout, 0.0, world.map_half - world.edge_margin))
	# Planes stop the mech at the map's edge; the skyline and hills stand past it.
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var wall := CollisionShape3D.new()
		var plane_shape := WorldBoundaryShape3D.new()
		plane_shape.plane = Plane(-n, -world.map_half)
		wall.shape = plane_shape
		ground.add_child(wall)
	map.add_child(ground)
	map.add_child(horizon)
	horizon.setup(world.map_half, null, 1, def)
