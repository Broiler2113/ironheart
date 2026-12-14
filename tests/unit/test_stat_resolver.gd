extends GutTest
## Stat resolution (spec v2 9.1): weight class from the loadout's weight
## against the chassis capacity (7.1), overweight strain, and the power
## supply when the modules draw more than the reactor gives (7.5).

var base: MechStats


func before_each() -> void:
	base = load("res://data/mech/mech_stats.tres") as MechStats


func _loadout(l: String, r: String) -> MechLoadout:
	var lo := MechLoadout.new()
	lo.left_arm = load("res://data/mech/weapon_stats_%s.tres" % l) as WeaponStats
	lo.right_arm = load("res://data/mech/weapon_stats_%s.tres" % r) as WeaponStats
	lo.shoulders = load("res://data/mech/weapon_stats_missiles.tres") as WeaponStats
	return lo


func _module(weight: float, draw: float) -> WeaponStats:
	var w := WeaponStats.new()
	w.weight = weight
	w.power_draw = draw
	return w


func test_default_loadout_is_medium_and_changes_nothing() -> void:
	var lo := load("res://data/mech/loadout_default.tres") as MechLoadout
	var s: MechStats = StatResolver.resolve(base, lo)
	var weight: float = 0.0
	var draw: float = 0.0
	for m: WeaponStats in lo.modules():
		weight += m.weight
		draw += m.power_draw
	assert_eq(lo.modules().size(), 3)
	assert_almost_eq(s.loadout_weight, weight, 0.001)
	assert_almost_eq(s.power_draw, draw, 0.001)
	assert_eq(s.weight_class, StatResolver.WeightClass.MEDIUM)
	assert_eq(s.power_supply, 1.0, "the default draw fits the reactor")
	assert_eq(s.stagger_mult, 1.0)
	for f: StringName in [&"cruise_speed", &"sprint_speed", &"accel_time", &"leg_turn_rate_deg", &"boost_charges"]:
		assert_eq(s.get(f), base.get(f), f)


func test_light_loadout_accelerates_and_turns_faster() -> void:
	var s: MechStats = StatResolver.resolve(base, _loadout("burst_rifle", "burst_rifle"))
	assert_eq(s.weight_class, StatResolver.WeightClass.LIGHT, "%.0f t" % s.loadout_weight)
	assert_almost_eq(s.accel_time, base.accel_time * base.light_accel_mult, 0.0001)
	assert_almost_eq(s.sprint_accel_time, base.sprint_accel_time * base.light_accel_mult, 0.0001)
	assert_almost_eq(s.leg_turn_rate_deg, base.leg_turn_rate_deg * base.light_turn_mult, 0.0001)
	assert_eq(s.boost_charges, base.boost_charges + base.class_boost_charges)
	assert_eq(s.stagger_mult, base.light_stagger_mult, "staggers more easily")
	assert_eq(s.sprint_speed, base.sprint_speed, "weight changes handling more than top speed")


func test_heavy_loadout_is_sluggish_but_steady() -> void:
	var s: MechStats = StatResolver.resolve(base, _loadout("autocannon", "autocannon"))
	assert_eq(s.weight_class, StatResolver.WeightClass.HEAVY, "%.0f t" % s.loadout_weight)
	assert_almost_eq(s.accel_time, base.accel_time * base.heavy_accel_mult, 0.0001)
	assert_almost_eq(s.leg_turn_rate_deg, base.leg_turn_rate_deg * base.heavy_turn_mult, 0.0001)
	assert_eq(s.boost_charges, base.boost_charges - base.class_boost_charges)
	assert_eq(s.stagger_mult, base.heavy_stagger_mult)
	assert_eq(s.sprint_speed, base.sprint_speed, "within capacity top speed holds")


func test_overweight_strain_escalates_and_is_capped() -> void:
	var p: float = base.overweight_penalty
	assert_eq(StatResolver.overweight_strain(1.0, p), 0.0)
	var s10: float = StatResolver.overweight_strain(1.1, p)
	var s20: float = StatResolver.overweight_strain(1.2, p)
	assert_gt(s10, 0.0)
	assert_gt(s20 - s10, s10, "each step over costs more than the last")
	assert_eq(StatResolver.overweight_strain(3.0, p), StatResolver.MAX_STRAIN)
	var lo := MechLoadout.new()
	lo.left_arm = _module(base.weight_capacity * 0.6, 0.0)
	lo.right_arm = _module(base.weight_capacity * 0.6, 0.0)
	var s: MechStats = StatResolver.resolve(base, lo)
	assert_eq(s.weight_class, StatResolver.WeightClass.HEAVY)
	assert_almost_eq(s.sprint_speed, base.sprint_speed * (1.0 - s20), 0.001, "over capacity, top speed drops too")
	assert_gt(s.boost_recharge, base.boost_recharge)


func test_power_draw_over_the_reactor_scales_supply() -> void:
	var lo := MechLoadout.new()
	lo.left_arm = _module(10.0, base.reactor_output)
	lo.right_arm = _module(10.0, base.reactor_output)
	var s: MechStats = StatResolver.resolve(base, lo)
	assert_almost_eq(s.power_supply, 0.5, 0.0001, "twice the output: everything at half")
	var p := PowerSystem.new()
	p.configure(s)
	p.supply = s.power_supply
	for sys: int in 3:
		assert_almost_eq(p.mult(sys), 0.5, 0.02, "every system scales down")


func test_resolve_leaves_the_base_untouched() -> void:
	var before: float = base.accel_time
	StatResolver.resolve(base, _loadout("burst_rifle", "burst_rifle"))
	assert_eq(base.accel_time, before)
	assert_eq(base.loadout_weight, 0.0)
