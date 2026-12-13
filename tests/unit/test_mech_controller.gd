extends GutTest
## Drives a real Mech node (physics bodies, move_and_slide) with scripted
## commands, stepping its physics manually. The component damage tests
## check that MechIntegrity's effects reach the real systems.

class NullController extends Node:
	var target: MechInput
	var stats: MechStats

	func poll(_delta: float) -> void:
		pass


const DT: float = 1.0 / 60.0
var mech: Mech


func before_each() -> void:
	# move_and_slide() takes its delta from the physics frame it runs in, or
	# from the last idle frame outside one. Step inside a physics frame so
	# the tests do not depend on how fast idle frames run.
	await get_tree().physics_frame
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


func after_each() -> void:
	GameState.reset_fight()


func _cripple(c: StringName, frac: float) -> void:
	mech.integrity.hp[c] = mech.integrity.max_hp(c) * frac


func test_damaged_legs_slow_the_walk() -> void:
	_cripple(&"legs", 0.1)
	mech.input.move = 1.0
	_run(3.0)
	assert_almost_eq(mech.speed, mech.stats.walk_speed * mech.integrity.move_mult(), 0.05)
	assert_lt(mech.speed, mech.stats.walk_speed * 0.8, "speed penalty")
	_cripple(&"legs", 0.0)
	mech.input.boost_pressed = true
	_run(0.2)
	assert_false(mech.boost.is_active(), "no boost without legs")


func test_destroyed_arm_disables_its_weapon() -> void:
	mech.input.fire_heavy = true
	_run(0.3)
	assert_gt(mech.weapons.charge, 0.0, "plasma charges with the arm intact")
	mech.input.fire_heavy = false
	_run(0.1)
	_cripple(&"left_arm", 0.0)
	mech.input.fire_heavy = true
	_run(0.3)
	assert_eq(mech.weapons.charge, 0.0, "no plasma without the left arm")
	_cripple(&"right_arm", 0.0)
	mech.input.fire_primary = true
	_run(1.0)
	assert_false(mech.weapons.firing_rotary, "no rotary without the right arm")


func test_sensor_loss_disables_lock_and_scrambles_hud() -> void:
	assert_true(mech.lock_enabled())
	_cripple(&"sensors", 0.2)
	assert_gt(mech.lock_time_mult(), 1.0, "lock-on delay")
	_cripple(&"sensors", 0.0)
	assert_false(mech.lock_enabled(), "lock-on disabled")
	assert_eq(mech.integrity.hud_degradation(), 1.0)


func test_reactor_damage_shrinks_the_power_pool() -> void:
	_cripple(&"reactor", 0.1)
	_run(0.1)
	assert_lt(mech.power.mult(PowerSystem.System.WEAPONS), 1.0)
	assert_lt(mech.heat.dissipation_mult, GameState.difficulty.heat_dissipation_mult)


func test_cockpit_loss_ends_the_fight() -> void:
	GameState.set_flow(GameState.Flow.FIGHT)
	watch_signals(Events)
	var info := DamageInfo.make(5000.0, DamageInfo.Type.KINETIC, mech.global_position, Vector3.FORWARD, null)
	assert_eq(Combat.hit(mech.body.hitboxes[&"cockpit"], info), DamageInfo.Hit.STRUCTURE)
	assert_true(mech.destroyed)
	assert_signal_emitted_with_parameters(Events, "fight_lost", [&"cockpit"])
	assert_signal_emitted_with_parameters(Events, "mech_component_destroyed", [&"cockpit"])
	assert_eq(GameState.flow, GameState.Flow.LOST)
	assert_true(mech.weapons_locked())
	assert_eq(Combat.hit(mech.body.hitboxes[&"torso"], info), DamageInfo.Hit.NONE, "the wreck takes no more hits")


func test_god_mode_takes_no_damage() -> void:
	GameState.god_mode = true
	var info := DamageInfo.make(5000.0, DamageInfo.Type.KINETIC, mech.global_position, Vector3.FORWARD, null)
	Combat.hit(mech.body.hitboxes[&"reactor"], info)
	GameState.god_mode = false
	assert_false(mech.destroyed)
	assert_eq(mech.integrity.fraction(&"reactor"), 1.0)


func test_repair_through_the_menu_locks_weapons() -> void:
	watch_signals(Events)
	_cripple(&"left_arm", 0.3)
	mech.input.repair_pressed = true
	_run(DT)
	assert_true(mech.integrity.menu_open)
	assert_eq(mech.integrity.menu_entry(), &"left_arm")
	mech.input.repair_pressed = true
	_run(DT)
	assert_eq(mech.integrity.repairing, &"left_arm")
	assert_true(mech.weapons_locked(), "no firing while repairing")
	assert_signal_emitted_with_parameters(Events, "mech_repair_started", [&"left_arm"])
	_run(mech.stats.repair_duration)
	assert_false(mech.weapons_locked())
	assert_signal_emitted_with_parameters(Events, "mech_repaired", [&"left_arm"])
	assert_almost_eq(mech.integrity.fraction(&"left_arm"), 0.3 + mech.stats.repair_amount, 0.001)
	assert_eq(mech.integrity.charges, GameState.difficulty.repair_charges - 1)
