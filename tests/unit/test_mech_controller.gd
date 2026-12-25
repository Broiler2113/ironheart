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
	assert_lt(mech.speed, mech.stats.cruise_speed * 0.6, "accelerates over accel_time")
	_run(1.5)
	assert_almost_eq(mech.speed, mech.stats.cruise_speed, 0.2)
	assert_almost_eq(mech.ground_speed(), mech.stats.cruise_speed, 0.3, "ground speed is the cruise speed")
	var moved: Vector3 = mech.global_position - start
	assert_gt(-moved.z, 10.0, "moved forward (-Z)")
	assert_lt(absf(moved.x), 0.5)
	mech.input.move = 0.0
	_run(0.3)
	assert_gt(mech.speed, 1.0, "decelerates, does not stop instantly")
	_run(1.5)
	assert_almost_eq(mech.speed, 0.0, 0.01)


func test_walls_stay_outside_the_pilots_window() -> void:
	var wall := StaticBody3D.new()
	wall.collision_layer = Layers.BUILDINGS
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 120.0, 20.0)
	cs.shape = box
	wall.add_child(cs)
	wall.position = Vector3(0.0, 60.0, -50.0)  # its face at z -40
	add_child_autofree(wall)
	mech.input.move = 1.0
	_run(4.0)
	assert_lt(mech.global_position.z, -30.0, "the mech stands against the wall")
	for pitch: float in [mech.stats.torso_pitch_min_deg, 0.0, mech.stats.torso_pitch_max_deg]:
		mech.body.pose(0.0, 0.0, deg_to_rad(pitch), 0.0, 0.0)
		var pane: Vector3 = mech.cockpit.to_global(Vector3(0.0, Cockpit.WINDOW_CENTER_Y, Cockpit.WINDOW_Z))
		assert_gt(pane.z, -40.0, "looking %.0f deg up, the window is %.1f m from the wall" % [pitch, pane.z + 40.0])


func test_sprint_is_faster_and_builds_more_slowly() -> void:
	mech.input.move = 1.0
	mech.input.sprint = true
	_run(mech.stats.accel_time)
	assert_almost_eq(mech.speed, mech.stats.cruise_speed, 1.5, "cruise first")
	_run(mech.stats.sprint_accel_time * 0.5)
	assert_lt(mech.speed, mech.stats.sprint_speed - 3.0, "then builds to sprint over sprint_accel_time")
	_run(mech.stats.sprint_accel_time)
	assert_almost_eq(mech.speed, mech.stats.sprint_speed, 0.3)
	assert_almost_eq(mech.ground_speed(), mech.stats.sprint_speed, 0.5)
	mech.input.move = -1.0
	_run(4.0)
	assert_almost_eq(mech.speed, -mech.stats.cruise_speed, 0.2, "no sprinting backwards")


func test_player_strafes_and_the_legs_follow_the_cockpit() -> void:
	mech.input.strafe_mode = true
	mech.input.strafe = 1.0
	var start: Vector3 = mech.global_position
	_run(2.0)
	var side := Vector3(cos(mech.torso_world_yaw()), 0.0, -sin(mech.torso_world_yaw()))
	assert_gt((mech.global_position - start).dot(side), 20.0, "D walks to the right")
	assert_almost_eq(mech.legs_heading, 0.0, 0.01, "without turning")
	mech.input.strafe = 0.0
	_run(2.0)
	mech.torso.add_input(PI, 0.0)  # look behind: the cockpit turns all the way
	_run(3.0)
	assert_almost_eq(absf(wrapf(mech.torso_world_yaw(), -PI, PI)), PI, 0.05, "the cockpit faces back")
	assert_almost_eq(wrapf(mech.torso.yaw, -PI, PI), 0.0, 0.05, "the legs swung round under it")
	start = mech.global_position
	mech.input.move = 1.0
	_run(2.0)
	var fwd := Vector3(-sin(mech.torso_world_yaw()), 0.0, -cos(mech.torso_world_yaw()))
	assert_gt((mech.global_position - start).dot(fwd), 20.0, "W walks where the cockpit faces")


func test_legs_turn_at_rate() -> void:
	mech.input.turn = 1.0
	_run(1.0)
	assert_almost_eq(rad_to_deg(mech.legs_heading), -mech.stats.leg_turn_rate_deg, 1.0)


func test_dash_bursts_and_spends_a_charge() -> void:
	var start: Vector3 = mech.global_position
	mech.input.turn = 1.0
	mech.input.boost_pressed = true
	mech._physics_process(DT)
	assert_gt(mech.ground_speed(), mech.stats.boost_speed * 0.9, "bursts at boost_speed")
	mech.input.turn = 0.0
	_run(mech.stats.boost_duration)
	var moved: float = (mech.global_position - start).length()
	assert_gt(moved, mech.stats.boost_speed * mech.stats.boost_duration * 0.6, "a dash covers ground fast")
	assert_eq(mech.boost.charges, mech.stats.boost_charges - 1)


func test_jets_climb_to_the_cap_then_fall_and_refill() -> void:
	var ground_y: float = mech.global_position.y
	var top: float = ground_y
	mech.input.jets = true
	for i: int in int((mech.stats.jet_burn_time + 0.2) / DT):
		mech._physics_process(DT)
		top = maxf(top, mech.global_position.y)
	assert_almost_eq(mech.jets.fuel, 0.0, 0.001, "the tank ran dry")
	mech.input.jets = false
	for i: int in int(4.0 / DT):
		mech._physics_process(DT)
		top = maxf(top, mech.global_position.y)
	assert_between(top - ground_y, mech.stats.jet_max_height - 4.0, mech.stats.jet_max_height + 0.5, "climbs to max height")
	assert_true(mech.is_on_floor(), "falls back down")
	_run(mech.stats.jet_refill_time)
	assert_almost_eq(mech.jets.fuel, 1.0, 0.001, "refills on the ground")


func test_slide_keeps_speed_and_lowers_the_cockpit() -> void:
	mech.input.move = 1.0
	_run(2.0)
	var eye: float = mech.rig.global_position.y
	var cockpit_box: float = (mech.body.hitboxes[&"cockpit"] as Node3D).global_position.y
	var v: float = mech.speed
	mech.input.slide_pressed = true
	_run(0.5)
	assert_true(mech.sliding())
	assert_gt(mech.speed, v - mech.stats.slide_friction * 0.5 - 0.5, "keeps its speed")
	assert_lt(mech.rig.global_position.y, eye - mech.stats.slide_drop * 0.8, "the cockpit drops")
	assert_lt((mech.body.hitboxes[&"cockpit"] as Node3D).global_position.y, cockpit_box - mech.stats.slide_drop * 0.8, "so do the hitboxes")
	_run(mech.stats.slide_time)
	assert_false(mech.sliding())
	mech.input.slide_pressed = true
	_run(0.1)
	assert_false(mech.sliding(), "cooldown")
	_run(mech.stats.slide_cooldown)
	assert_almost_eq(mech.rig.global_position.y, eye, 0.5, "back up")
	mech.input.slide_pressed = true
	_run(0.1)
	assert_true(mech.sliding(), "slides again after the cooldown")


func test_air_slam_hits_on_landing() -> void:
	var target := SlamTarget.new()
	add_child_autofree(target)
	target.global_position = mech.global_position + Vector3(12.0, 4.0, 0.0)
	await get_tree().physics_frame
	mech.input.slide_pressed = true
	_run(DT)
	assert_true(mech.sliding(), "on the ground the button slides")
	_run(mech.stats.slide_time + mech.stats.slide_cooldown)
	mech.input.jets = true
	_run(1.0)
	mech.input.jets = false
	mech.input.slide_pressed = true
	_run(DT)
	assert_true(mech.slamming, "in the air it slams")
	assert_lt(mech.velocity.y, -mech.stats.slam_dive_speed + 0.1, "diving")
	for i: int in 300:
		_run(DT)
		if not mech.slamming:
			break
	assert_false(mech.slamming)
	assert_true(mech.is_on_floor())
	assert_gt(target.damage, mech.stats.slam_damage * 0.5, "the shockwave hits")
	mech.input.jets = true
	_run(0.6)
	mech.input.jets = false
	mech.input.slide_pressed = true
	_run(DT)
	assert_false(mech.slamming, "cooldown")


class SlamTarget extends Area3D:
	var damage: float = 0.0

	func _ready() -> void:
		collision_layer = Layers.MONSTER_HITBOX
		collision_mask = 0
		set_meta(&"damage_target", self)
		var cs := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 3.0
		cs.shape = sphere
		add_child(cs)

	func take_hit(info: DamageInfo, _collider: Object) -> int:
		damage += info.amount
		return DamageInfo.Hit.ARMOR


func test_aim_target_points_torso() -> void:
	mech.input.aim_target = mech.aim_origin() + Vector3(-100.0, 20.0, 0.0)
	_run(3.0)
	var dir: Vector3 = mech.aim_direction()
	assert_gt(dir.dot((Vector3(-100.0, 20.0, 0.0)).normalized()), 0.99)


func after_each() -> void:
	WeatherManager.set_plan(&"clear", &"summer", &"day")
	GameState.reset_fight()


func _cripple(c: StringName, frac: float) -> void:
	mech.integrity.hp[c] = mech.integrity.max_hp(c) * frac


func test_damaged_legs_slow_the_walk() -> void:
	_cripple(&"legs", 0.1)
	mech.input.move = 1.0
	_run(3.0)
	assert_almost_eq(mech.speed, mech.stats.cruise_speed * mech.integrity.move_mult(), 0.1)
	assert_lt(mech.speed, mech.stats.cruise_speed * 0.8, "speed penalty")
	_cripple(&"legs", 0.0)
	mech.input.boost_pressed = true
	mech.input.jets = true
	_run(0.2)
	assert_false(mech.boost.is_active(), "no boost without legs")
	assert_false(mech.jets.active, "no jets either")


func test_destroyed_arm_disables_its_weapon() -> void:
	mech.input.fire_left = true
	_run(0.3)
	assert_gt(mech.weapons.left.charge, 0.0, "plasma charges with the arm intact")
	mech.input.fire_left = false
	_run(0.1)
	_cripple(&"left_arm", 0.0)
	mech.input.fire_left = true
	_run(0.3)
	assert_eq(mech.weapons.left.charge, 0.0, "no plasma without the left arm")
	_cripple(&"right_arm", 0.0)
	mech.input.fire_right = true
	_run(1.0)
	assert_false(mech.weapons.right.firing, "no rotary without the right arm")


func test_a_flamethrower_pours_all_its_fire() -> void:
	mech.weapons.equip(MechWeapons.RIGHT, load("res://data/mech/weapon_stats_flamethrower.tres") as WeaponStats)
	var jet: GPUParticles3D = mech.weapons._pours[1]
	var parts: Array = [jet] + jet.find_children("*", "GPUParticles3D", true, false)
	assert_gt(parts.size(), 1, "tongues and rolling fire")
	assert_true(jet.has_node(^"Light"))
	for on: bool in [true, false]:
		mech.weapons._pour_left[1] = 1.0 if on else 0.0
		_run(DT)
		for p: GPUParticles3D in parts:
			assert_eq(p.emitting, on, "all of it burns with the trigger")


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


func test_repair_choice_via_number_key_and_schematic_click() -> void:
	_cripple(&"left_arm", 0.3)
	_cripple(&"cockpit", 0.5)
	_cripple(&"sensors", 0.45)
	var s1: CockpitScreen = mech.cockpit.screen_by_id(&"S1")
	assert_not_null(s1)
	# Every component block on S1 maps to its component id (including reactor inside torso).
	for c: StringName in CockpitScreen.BLOCKS:
		var r: Rect2 = CockpitScreen.BLOCKS[c] as Rect2
		var pt: Vector2 = r.get_center() if c != &"torso" else Vector2(r.position.x + 8.0, r.position.y + 8.0)
		assert_eq(CockpitScreen.schematic_part_at(pt), c, "S1 click maps to %s" % c)

	# Open repair menu: S1 reflects selected_part on the most damaged component.
	mech.input.repair_pressed = true
	_run(DT)
	assert_true(mech.integrity.menu_open)
	s1.gather_now()
	assert_eq(s1.data["selected_part"], &"left_arm")

	# Pick cockpit directly with key 1 (index 0) while simulating preset_pressed = 0:
	# repair menu consumes key 1 so power preset does NOT switch away from BALANCED.
	var prev_preset: int = mech.power.preset
	var cockpit_idx: int = mech.integrity.ids.find(&"cockpit")
	mech.input.repair_pick = cockpit_idx
	mech.input.preset_pressed = 0
	_run(DT)
	assert_eq(mech.integrity.repairing, &"cockpit", "chose cockpit instead of default left_arm")
	assert_eq(mech.power.preset, prev_preset, "number pick did not change power preset")
	_run(mech.stats.repair_duration + 0.05)
	assert_eq(mech.integrity.repairing, &"")

	# Clicking sensors directly on S1 SCHEMATIC repairs sensors immediately.
	mech.input.schematic_part = &"sensors"
	_run(DT)
	assert_eq(mech.integrity.repairing, &"sensors")


## Spec v2 14: hits mark the part's piece where they land; a destroyed part's
## armor flies off and a repair puts it back with fewer marks.
func test_hits_mark_plates_and_lost_plates_fly_off() -> void:
	var plate: MeshInstance3D = mech.body.plates[&"left_arm"]
	var pad: MeshInstance3D = mech.body.armor[&"left_arm"][0]
	var mid: Vector3 = plate.mesh.get_aabb().get_center()
	var at: Vector3 = plate.global_transform * mid + Vector3.UP * 6.0
	Combat.hit(mech.body.hitboxes[&"left_arm"], DamageInfo.make(80.0, DamageInfo.Type.KINETIC, at, Vector3.DOWN, null))
	var marks: DamageMarks = mech.integrity.marks[&"left_arm"]
	assert_eq(marks.size(), 1)
	assert_eq(marks.type[0], DamageMarks.Type.DENT)
	var hit: Vector3 = plate.global_transform * marks.pos[0]
	assert_almost_eq(Vector2(hit.x, hit.z), Vector2(at.x, at.z), Vector2.ONE * 0.01, "straight under the shot")
	assert_between(marks.pos[0].y, mid.y, plate.mesh.get_aabb().end.y + 0.001, "on the forearm's top")
	var mat := plate.get_surface_override_material(0) as ShaderMaterial
	assert_eq(int(mat.get_shader_parameter(&"mark_count")), 1, "the shader shows it")
	_cripple(&"left_arm", 0.01)
	Combat.hit(mech.body.hitboxes[&"left_arm"], DamageInfo.make(400.0, DamageInfo.Type.KINETIC, at, Vector3.DOWN, null))
	assert_true(mech.integrity.destroyed(&"left_arm"))
	assert_false(mech.destroyed)
	assert_false(pad.visible, "the shoulder pad flew off")
	assert_true(mech.body.armor[&"torso"][0].visible)
	mech.integrity.start_repair(&"left_arm")
	_run(mech.stats.repair_duration + 0.1)
	assert_true(pad.visible, "repaired")
	assert_eq(int(mat.get_shader_parameter(&"mark_count")), marks.size())


## Spec v2 M10: a damaged cockpit lets the outside in (the External bus
## low-pass opens as it does for broken glass).
func test_cockpit_damage_opens_the_low_pass() -> void:
	mech.cockpit._process(DT)
	var closed: float = AudioManager.external_cutoff()
	_cripple(&"cockpit", 0.3)
	mech.cockpit._process(DT)
	assert_gt(AudioManager.external_cutoff(), closed * 2.0)
	AudioManager.set_glass_damage(0.0)


func test_a_disabled_mech_answers_nothing() -> void:
	# User request: overheated or disabled by the kaiju, it cannot move at
	# all, and the pilot cannot even look around.
	var causes: Dictionary[String, Callable] = {
		"overheated": func() -> void: mech.heat.add(mech.heat.max_heat),
		"signal lost": func() -> void: mech.emp(2.0, mech.global_position + Vector3(0.0, 0.0, -50.0)),
		"stunned": func() -> void: mech.knockback(Vector3.ZERO, 2.0),
	}
	mech.input.strafe_mode = true
	for why: String in causes:
		mech.input.move = 1.0
		mech.input.aim_delta = Vector2(0.4, 0.1)  # the hull still swings, the legs follow
		_run(0.8)
		mech.input.free_look = true
		mech.input.look_delta = Vector2(0.3, 0.0)
		mech._physics_process(DT)
		causes[why].call()
		mech._physics_process(DT)
		var hull := Vector3(mech.legs_heading, mech.torso.yaw, mech.torso.pitch)
		var head: Vector2 = mech.rig.look
		var dashes: int = mech.boost.charges
		_run(mech.stats.seize_time * mech.stats.sprint_speed / mech.stats.cruise_speed)
		var at: Vector3 = mech.global_position
		for i: int in 30:
			mech.input.move = 1.0
			mech.input.strafe = 1.0
			mech.input.turn = 1.0
			mech.input.sprint = true
			mech.input.jets = true
			mech.input.boost_pressed = true
			mech.input.fire_left = true
			mech.input.fire_right = true
			mech.input.melee_pressed = true
			mech.input.shield = true
			mech.input.aim_delta = Vector2(0.2, 0.1)
			mech.input.free_look = i % 2 == 0
			mech.input.look_delta = Vector2(-0.1, 0.1)
			mech.input.panel = true
			mech._physics_process(DT)
		assert_true(mech.disabled(), "still %s" % why)
		assert_almost_eq(mech.global_position, at, Vector3.ONE * 0.01, "%s: it stands where it is" % why)
		assert_almost_eq(Vector3(mech.legs_heading, mech.torso.yaw, mech.torso.pitch), hull, Vector3.ONE * 0.001, "%s: nor turns" % why)
		assert_almost_eq(mech.rig.look, head, Vector2.ONE * 0.001, "%s: nor does the pilot's head" % why)
		assert_eq(mech.rig.panel, 0.0, "%s: nor bows to the console" % why)
		assert_false(mech.cockpit.panel_active, "%s: no hand on it" % why)
		assert_eq(mech.boost.charges, dashes, "%s: no dash" % why)
		assert_true(mech.weapons_locked() and not mech.shield.raised and mech.weapons.arms.move == MechMelee.Move.NONE, "%s: no weapon, shield or punch" % why)
		mech.input.clear_all()
		_run(4.0)
		assert_false(mech.disabled())
		mech.input.move = 1.0
		mech.input.aim_delta = Vector2(0.2, 0.0)
		_run(0.5)
		assert_gt(mech.ground_speed(), 1.0, "control comes back after being %s" % why)


func test_a_blow_runs_over_the_shield() -> void:
	mech.input.shield = true
	_run(1.0)
	assert_true(mech.shield.raised and mech._shield_mesh.visible)
	assert_eq(mech._shield_up, 1.0, "every plate is in place")
	var c: Vector3 = mech.shield_center()
	var ahead: Vector3 = Mech._flat(mech.aim_direction()).normalized()
	var info := DamageInfo.make(10.0, DamageInfo.Type.KINETIC, c, -ahead, null)
	assert_eq(mech.intercept_projectile(c + ahead * 40.0, c, info), 1, "the shield stops a shot from ahead")
	var hit: Vector4 = mech._shield_hits[0]
	var at: Vector3 = mech.body.upper_pivot.global_basis * Vector3(hit.x, hit.y, hit.z)
	assert_gt(at.dot(ahead), 0.99, "where it came in")
	assert_eq(hit.w, 0.0, "just now")
	mech.intercept_projectile(c + ahead * 40.0, c, info)
	assert_gt(mech._shield_hits[1].w, 90.0, "a stream of shots makes no more than one wave at a time")
	_run(0.5)
	assert_almost_eq(mech._shield_hits[0].w, 0.5, 0.05)
	mech.input.shield = false
	_run(1.0)
	assert_false(mech._shield_mesh.visible, "and it goes")


func test_weather_reaches_the_mech() -> void:
	var monster := Node3D.new()
	add_child_autofree(monster)
	monster.global_position = mech.global_position + Vector3(0.0, 0.0, -300.0)
	GameState.monster = monster
	assert_true(mech.lock_enabled(), "clear: locks at 300 m")
	WeatherManager.set_plan(&"fog")
	assert_false(mech.lock_enabled(), "fog: out of lock range")
	GameState.monster = null
	WeatherManager.set_plan(&"clear")
	_run(DT)
	var clear: float = mech.heat.dissipation_mult
	WeatherManager.set_plan(&"heat_wave")
	_run(DT)
	assert_almost_eq(mech.heat.dissipation_mult / clear, WeatherManager.def().heat_dissipation_mult, 0.001, "heat wave: slower cooling")
