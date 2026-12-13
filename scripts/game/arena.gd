class_name Arena
extends Node3D
## The fight arena: environment, ground, bounds, city, mech (and later the
## monster, HUD and fight director). Registers live references in GameState.

const HALF_SIZE: float = 300.0
const MECH_START := Vector3(0.0, 0.0, 170.0)
const DUMMY_POS := Vector3(0.0, 0.0, 60.0)
const MONSTER_START := Vector3(0.0, 0.0, -60.0)

var env_nodes: Dictionary = {}
var mech: Mech = null
var projectiles: ProjectileManager = null
var hud: Hud = null
var monster: Monster = null
## Weapons-range mode: a static target dummy instead of the monster.
var use_target_dummy: bool = false


func _ready() -> void:
	env_nodes = EnvironmentBuilder.build(self)
	_apply_quality()
	Settings.changed.connect(_apply_quality)
	_build_ground()
	_build_bounds()
	_build_greybox_city()
	GameState.reset_fight()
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
	if use_target_dummy:
		var dummy := TargetDummy.new()
		dummy.name = "TargetDummy"
		dummy.position = DUMMY_POS
		add_child(dummy)
		GameState.monster = dummy
	else:
		monster = Monster.new()
		monster.name = "Monster"
		monster.position = MONSTER_START
		monster.rotation.y = PI
		add_child(monster)
		GameState.monster = monster
	hud = Hud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.setup(mech)
	GameState.set_flow(GameState.Flow.FIGHT)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	GameState.mech = null
	GameState.monster = null
	GameState.city = null
	GameState.projectiles = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _apply_quality() -> void:
	EnvironmentBuilder.apply_quality(env_nodes["environment"] as Environment, env_nodes["sun"] as DirectionalLight3D, get_viewport(), Settings.quality_preset())


func _build_ground() -> void:
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = Layers.WORLD
	ground.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1600.0, 2.0, 1600.0)
	cs.shape = shape
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	var plane := PlaneMesh.new()
	plane.size = Vector2(1600.0, 1600.0)
	MeshUtil.add(plane, MeshUtil.mat(Color(0.2, 0.19, 0.19), 0.95), ground)
	add_child(ground)


func _build_bounds() -> void:
	var walls := StaticBody3D.new()
	walls.name = "Bounds"
	walls.collision_layer = Layers.WORLD
	walls.collision_mask = 0
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var cs := CollisionShape3D.new()
		var plane := WorldBoundaryShape3D.new()
		plane.plane = Plane(n, -HALF_SIZE)
		cs.shape = plane
		walls.add_child(cs)
	add_child(walls)


## Greybox placeholder city: static boxes (replaced by the destructible city).
func _build_greybox_city() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var m := MeshUtil.mat(Color(0.45, 0.43, 0.42), 0.9)
	for i: int in 18:
		var size := Vector3(rng.randf_range(25.0, 45.0), rng.randf_range(15.0, 90.0), rng.randf_range(25.0, 45.0))
		var pos := Vector3(rng.randf_range(-250.0, 250.0), size.y * 0.5, rng.randf_range(-250.0, 100.0))
		if absf(pos.x) < 50.0 and pos.z > -40.0:
			continue  # keep the firing lane to the target dummy clear
		var b := StaticBody3D.new()
		b.collision_layer = Layers.BUILDINGS
		b.collision_mask = 0
		b.position = pos
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		b.add_child(cs)
		MeshUtil.box(size, m, b)
		add_child(b)
