extends GutTest
## Drives a real Mech node (physics bodies, move_and_slide) with scripted
## commands, stepping its physics manually.

class NullController extends Node:
	var target: MechInput
	var stats: MechStats

	func poll(_delta: float) -> void:
		pass


const DT: float = 1.0 / 60.0
var mech: Mech


func before_each() -> void:
	var ground := StaticBody3D.new()
	ground.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000.0, 2.0, 1000.0)
	cs.shape = box
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	add_child_autofree(ground)
	mech = Mech.new()
	mech.controller = NullController.new()
	add_child_autofree(mech)
	mech.set_controller(mech.controller)
	mech.set_physics_process(false)
	for i: int in 10:
		mech._physics_process(DT)


func _run(seconds: float) -> void:
	for i: int in int(round(seconds / DT)):
		mech._physics_process(DT)
		mech.input.clear_impulses()


func test_walks_forward_with_inertia() -> void:
	var start: Vector3 = mech.global_position
	mech.input.move = 1.0
	_run(0.5)
	assert_lt(mech.speed, mech.stats.walk_speed * 0.6, "accelerates slowly")
	_run(1.5)
	assert_almost_eq(mech.speed, mech.stats.walk_speed, 0.05)
	var moved: Vector3 = mech.global_position - start
	assert_gt(-moved.z, 10.0, "moved forward (-Z)")
	assert_lt(absf(moved.x), 0.5)
	mech.input.move = 0.0
	_run(0.3)
	assert_gt(mech.speed, 1.0, "decelerates, does not stop instantly")
	_run(1.5)
	assert_almost_eq(mech.speed, 0.0, 0.01)


func test_legs_turn_at_rate() -> void:
	mech.input.turn = 1.0
	_run(1.0)
	assert_almost_eq(rad_to_deg(mech.legs_heading), -mech.stats.leg_turn_rate_deg, 1.0)


func test_boost_bursts_and_costs_fuel() -> void:
	var start: Vector3 = mech.global_position
	mech.input.turn = 1.0
	mech.input.boost_pressed = true
	mech._physics_process(DT)
	mech.input.turn = 0.0
	_run(mech.stats.boost_duration)
	var moved: float = (mech.global_position - start).length()
	assert_gt(moved, 6.0, "boost covers ground fast")
	assert_almost_eq(mech.boost.fuel, mech.stats.boost_fuel_max - mech.stats.boost_cost, 0.5)


func test_aim_target_points_torso() -> void:
	mech.input.aim_target = mech.aim_origin() + Vector3(-100.0, 20.0, 0.0)
	_run(3.0)
	var dir: Vector3 = mech.aim_direction()
	assert_gt(dir.dot((Vector3(-100.0, 20.0, 0.0)).normalized()), 0.99)
