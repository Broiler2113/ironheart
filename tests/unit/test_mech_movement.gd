extends GutTest

const DT: float = 1.0 / 60.0
var stats: MechStats


func before_each() -> void:
	stats = load("res://data/mech/mech_stats.tres") as MechStats


func _limited() -> MechStats:
	var s: MechStats = stats.duplicate()
	s.torso_yaw_limit_deg = 120.0
	return s


func test_torso_turns_all_the_way_round() -> void:
	var t := TorsoAim.new()
	t.configure(stats)
	assert_eq(t.yaw_limit, INF, "the default torso turns freely")
	for i: int in 600:
		t.add_input(0.05, 0.0)
		t.update(1.0 / 60.0)
	assert_true(absf(t.yaw) <= TAU + 0.01, "whole turns are folded away")
	assert_almost_eq(wrapf(t.target_yaw - t.yaw, -PI, PI), t.target_yaw - t.yaw, 0.0001)


func test_torso_yaw_and_pitch_limits() -> void:
	var t := TorsoAim.new()
	t.configure(_limited())
	t.add_input(100.0, 100.0)
	for i: int in 600:
		t.update(1.0 / 60.0)
		assert_true(absf(t.yaw) <= t.yaw_limit + 0.0001)
		assert_true(t.pitch <= t.pitch_max + 0.0001 and t.pitch >= t.pitch_min - 0.0001)
	assert_almost_eq(t.yaw, deg_to_rad(120.0), 0.01)
	assert_almost_eq(t.pitch, deg_to_rad(35.0), 0.01)
	t.add_input(-1000.0, -1000.0)
	for i: int in 600:
		t.update(1.0 / 60.0)
	assert_almost_eq(t.yaw, -deg_to_rad(120.0), 0.01)
	assert_almost_eq(t.pitch, deg_to_rad(stats.torso_pitch_min_deg), 0.01)


## Spec v2.2 2.4: aim feels direct (lag at most about 80 ms), but a flick
## still takes a few frames rather than snapping.
func test_torso_follows_a_flick_quickly_without_snapping() -> void:
	var t := TorsoAim.new()
	t.configure(stats)
	t.add_input(deg_to_rad(90.0), 0.0)
	t.update(1.0 / 60.0)
	assert_lt(t.yaw, deg_to_rad(90.0) * 0.2, "a flick should not snap the torso")
	for i: int in 14:
		t.update(1.0 / 60.0)
	assert_gt(t.yaw, deg_to_rad(90.0) * 0.95, "most of the way there in a quarter second")
	for i: int in 180:
		t.update(1.0 / 60.0)
	assert_almost_eq(t.yaw, deg_to_rad(90.0), deg_to_rad(1.0), "settles on target")


func test_torso_compensates_leg_turn_within_limit() -> void:
	var t := TorsoAim.new()
	t.configure(_limited())
	t.on_legs_turned(deg_to_rad(30.0))
	assert_almost_eq(t.target_yaw, deg_to_rad(-30.0), 0.0001)
	t.on_legs_turned(deg_to_rad(200.0))
	assert_almost_eq(t.target_yaw, -t.yaw_limit, 0.0001)


func _step(b: BoostSystem, seconds: float, mult: float = 1.0) -> void:
	for i: int in int(round(seconds / DT)):
		b.update(DT, mult)


func test_movement_parameters_are_ordered() -> void:
	assert_gt(stats.sprint_speed, stats.cruise_speed, "sprint is faster than cruise")
	assert_gt(stats.boost_speed, stats.sprint_speed, "a dash is faster than a sprint")
	assert_gt(stats.sprint_accel_time, stats.accel_time, "sprint builds more slowly")
	assert_gt(stats.boost_charges, 1)
	assert_true(stats.air_control > 0.0 and stats.air_control < 1.0)
	assert_lt(stats.slide_friction * stats.slide_time, stats.cruise_speed * 0.5, "a slide keeps most of its speed")


func test_boost_spends_charges_and_blocks_when_empty() -> void:
	var b := BoostSystem.new()
	b.configure(stats)
	assert_eq(b.charges, stats.boost_charges)
	var dashes: int = 0
	while b.try_start(Vector3.FORWARD):
		dashes += 1
		_step(b, stats.boost_duration + 0.05)
	assert_eq(dashes, stats.boost_charges)
	assert_eq(b.charges, 0)
	assert_false(b.can_boost())


func test_boost_charges_come_back_one_at_a_time() -> void:
	var b := BoostSystem.new()
	b.configure(stats)
	b.charges = 0
	_step(b, stats.boost_recharge - 0.1)
	assert_eq(b.charges, 0, "not before boost_recharge")
	_step(b, 0.2)
	assert_eq(b.charges, 1)
	_step(b, stats.boost_recharge)
	assert_eq(b.charges, 2, "the next one takes another boost_recharge")
	_step(b, stats.boost_recharge * 3.0)
	assert_eq(b.charges, stats.boost_charges, "stops at the maximum")
	assert_eq(b.level(), float(stats.boost_charges))
	var hurt := BoostSystem.new()
	hurt.configure(stats)
	hurt.charges = 0
	_step(hurt, stats.boost_recharge, stats.boost_damaged_regen_mult)
	assert_eq(hurt.charges, 0, "damaged legs recharge more slowly")
	assert_almost_eq(hurt.level(), stats.boost_damaged_regen_mult, 0.02)


func test_boost_duration_and_no_retrigger() -> void:
	var b := BoostSystem.new()
	b.configure(stats)
	assert_true(b.try_start(Vector3.LEFT))
	assert_true(b.is_active())
	assert_false(b.try_start(Vector3.LEFT), "no re-trigger mid-dash")
	_step(b, stats.boost_duration + DT)
	assert_false(b.is_active())
	assert_eq(b.charges, stats.boost_charges - 1)


func test_jets_burn_fuel_and_refill_on_the_ground_only() -> void:
	var j := JumpJets.new()
	j.configure(stats)
	var t: float = 0.0
	while j.update(DT, true, false):
		t += DT
	assert_almost_eq(t, stats.jet_burn_time, 0.05, "a full tank lasts jet_burn_time")
	assert_eq(j.fuel, 0.0)
	assert_false(j.update(DT, true, true), "no thrust on an empty tank")
	j.fuel = 0.0
	j.update(1.0, false, false)
	assert_eq(j.fuel, 0.0, "no refill in the air")
	for i: int in int(stats.jet_refill_time / DT) + 1:
		j.update(DT, false, true)
	assert_eq(j.fuel, 1.0, "full after jet_refill_time on the ground")


func test_jets_climb_eases_into_a_hover_at_max_height() -> void:
	var j := JumpJets.new()
	j.configure(stats)
	assert_almost_eq(j.climb(stats.jet_climb_speed, 0.0, DT), stats.jet_climb_speed, 0.001)
	assert_almost_eq(j.climb(0.0, stats.jet_max_height, DT), 0.0, 0.001, "hovers at the cap")
	var h: float = 0.0
	var vy: float = 0.0
	var top: float = 0.0
	for i: int in 900:
		vy = j.climb(vy, h, DT)
		h += vy * DT
		top = maxf(top, h)
	assert_lt(top, stats.jet_max_height + 0.5, "never climbs past max height")
	assert_almost_eq(h, stats.jet_max_height, 0.5)


func test_boost_invulnerability_first_hit_only() -> void:
	var b := BoostSystem.new()
	b.configure(stats)
	b.try_start(Vector3.BACK)
	assert_true(b.is_invulnerable())
	b.consume_invulnerability()
	assert_false(b.is_invulnerable(), "only the first hit is ignored")
	b.try_start(Vector3.BACK)
	b.update(stats.boost_invuln_window + 0.05, 1.0)
	assert_false(b.is_invulnerable(), "window closes")


# --- plowing (spec v2 7.1, 13.4) ----------------------------------------------

func _plow_stats() -> MechStats:
	return StatResolver.resolve(load("res://data/mech/mech_stats.tres") as MechStats, Loadout.starter())


func test_plowing_needs_speed() -> void:
	var s: MechStats = _plow_stats()
	assert_eq(PlowRule.max_height(s, s.cruise_speed), 0.0, "cruising never plows")
	assert_false(PlowRule.can_plow(s, s.plow_min_speed - 1.0, 10.0, 1.0))
	assert_true(PlowRule.can_plow(s, s.boost_speed, s.plow_base_height, 1.0))


func test_plow_threshold_grows_with_speed_and_weight() -> void:
	var s: MechStats = _plow_stats()
	assert_gt(PlowRule.max_height(s, s.boost_speed), PlowRule.max_height(s, s.sprint_speed))
	var heavy: MechStats = s.duplicate() as MechStats
	heavy.loadout_weight = s.weight_capacity
	var light: MechStats = s.duplicate() as MechStats
	light.loadout_weight = 0.0
	assert_gt(PlowRule.max_height(heavy, s.boost_speed), PlowRule.max_height(light, s.boost_speed))
	var top: float = PlowRule.max_height(heavy, s.boost_speed)
	assert_false(PlowRule.can_plow(heavy, s.boost_speed, top + 1.0, 1.0), "taller blocks")


func test_damaged_buildings_plow_lower() -> void:
	var s: MechStats = _plow_stats()
	var top: float = PlowRule.max_height(s, s.sprint_speed)
	assert_false(PlowRule.can_plow(s, s.sprint_speed, top * 1.5, 1.0))
	assert_true(PlowRule.can_plow(s, s.sprint_speed, top * 1.5, 0.6), "a building missing 40% plows like a shorter one")


func test_plowing_costs_scale_with_cells() -> void:
	var s: MechStats = _plow_stats()
	assert_almost_eq(PlowRule.speed_kept(s, 10), 1.0 - s.plow_speed_loss_per_cell * 10.0, 0.0001)
	assert_eq(PlowRule.speed_kept(s, 100000), s.plow_min_speed_kept, "never stops dead")
	assert_gt(PlowRule.structure_damage(s, 60), PlowRule.structure_damage(s, 20))
	assert_eq(PlowRule.structure_damage(s, 100000), s.plow_damage_max, "capped per contact")
