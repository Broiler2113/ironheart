extends GutTest

var stats: MechStats


func before_each() -> void:
	stats = load("res://data/mech/mech_stats.tres") as MechStats


func test_torso_yaw_and_pitch_limits() -> void:
	var t := TorsoAim.new()
	t.configure(stats)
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
	assert_almost_eq(t.pitch, deg_to_rad(-25.0), 0.01)


func test_torso_has_inertia() -> void:
	var t := TorsoAim.new()
	t.configure(stats)
	t.add_input(deg_to_rad(90.0), 0.0)
	t.update(1.0 / 60.0)
	assert_lt(t.yaw, deg_to_rad(5.0), "a flick should not snap the torso")
	for i: int in 180:
		t.update(1.0 / 60.0)
	assert_almost_eq(t.yaw, deg_to_rad(90.0), deg_to_rad(1.0), "settles on target")


func test_torso_compensates_leg_turn_within_limit() -> void:
	var t := TorsoAim.new()
	t.configure(stats)
	t.on_legs_turned(deg_to_rad(30.0))
	assert_almost_eq(t.target_yaw, deg_to_rad(-30.0), 0.0001)
	t.on_legs_turned(deg_to_rad(200.0))
	assert_almost_eq(t.target_yaw, -t.yaw_limit, 0.0001)


func test_boost_consumes_fuel_and_blocks_when_empty() -> void:
	var b := BoostSystem.new()
	b.configure(stats)
	var boosts: int = 0
	while b.try_start(Vector3.FORWARD):
		boosts += 1
		for i: int in 30:
			b.update(1.0 / 60.0, 0.0)
	assert_eq(boosts, int(stats.boost_fuel_max / stats.boost_cost))
	assert_lt(b.fuel, stats.boost_cost)
	assert_false(b.can_boost())


func test_boost_duration_and_regen() -> void:
	var b := BoostSystem.new()
	b.configure(stats)
	assert_true(b.try_start(Vector3.LEFT))
	assert_true(b.is_active())
	assert_false(b.try_start(Vector3.LEFT), "no re-trigger mid-boost")
	for i: int in int(ceil(stats.boost_duration * 60.0)) + 1:
		b.update(1.0 / 60.0, 1.0)
	assert_false(b.is_active())
	var after: float = b.fuel
	for i: int in 120:
		b.update(1.0 / 60.0, 1.0)
	assert_gt(b.fuel, after, "regenerates after the delay")
	var b2 := BoostSystem.new()
	b2.configure(stats)
	b.fuel = 0.0
	b2.fuel = 0.0
	for i: int in 120:
		b.update(1.0 / 60.0, 1.0)
		b2.update(1.0 / 60.0, stats.boost_damaged_regen_mult)
	assert_almost_eq(b2.fuel, b.fuel * stats.boost_damaged_regen_mult, 0.01, "damaged regen is slower")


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
