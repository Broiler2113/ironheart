extends GutTest
## Stat resolution (spec v2 9.1): weight class from the loadout's weight
## against the chassis capacity (7.1), overweight strain, and the power
## supply when the modules draw more than the reactor gives (7.5).

var base: MechStats


func before_each() -> void:
	base = load("res://data/mech/mech_stats.tres") as MechStats


## A loadout of Common modules by slot.
static func loadout(slots: Dictionary) -> Loadout:
	var lo := Loadout.new()
	for slot: StringName in slots:
		lo.slots[slot] = ModuleInstance.make(slots[slot] as StringName)
	return lo


func _arms(l: StringName, r: StringName) -> Loadout:
	return loadout({&"left_arm": l, &"right_arm": r, &"shoulder_l": &"missiles"})


func test_default_loadout_is_medium_and_changes_nothing() -> void:
	var lo: Loadout = Loadout.starter()
	var s: MechStats = StatResolver.resolve(base, lo)
	var weight: float = 0.0
	var draw: float = 0.0
	for m: ModuleInstance in lo.modules():
		weight += m.def().weight_total()
		draw += m.def().power_total()
	assert_eq(lo.modules().size(), 3)
	assert_almost_eq(s.loadout_weight, weight, 0.001)
	assert_almost_eq(s.power_draw, draw, 0.001)
	assert_eq(s.weight_class, StatResolver.WeightClass.MEDIUM)
	assert_eq(s.power_supply, 1.0, "the default draw fits the reactor")
	assert_eq(s.stagger_mult, 1.0)
	for f: StringName in [&"cruise_speed", &"sprint_speed", &"accel_time", &"leg_turn_rate_deg", &"boost_charges"]:
		assert_eq(s.get(f), base.get(f), f)


func test_light_loadout_accelerates_and_turns_faster() -> void:
	var s: MechStats = StatResolver.resolve(base, _arms(&"burst_rifle", &"burst_rifle"))
	assert_eq(s.weight_class, StatResolver.WeightClass.LIGHT, "%.0f t" % s.loadout_weight)
	assert_almost_eq(s.accel_time, base.accel_time * base.light_accel_mult, 0.0001)
	assert_almost_eq(s.sprint_accel_time, base.sprint_accel_time * base.light_accel_mult, 0.0001)
	assert_almost_eq(s.leg_turn_rate_deg, base.leg_turn_rate_deg * base.light_turn_mult, 0.0001)
	assert_eq(s.boost_charges, base.boost_charges + base.class_boost_charges)
	assert_eq(s.stagger_mult, base.light_stagger_mult, "staggers more easily")
	assert_eq(s.sprint_speed, base.sprint_speed, "weight changes handling more than top speed")


func test_heavy_loadout_is_sluggish_but_steady() -> void:
	var s: MechStats = StatResolver.resolve(base, _arms(&"autocannon", &"autocannon"))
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
	var s: MechStats = StatResolver.resolve(base, loadout({&"right_arm": &"siege_cannon", &"shoulder_l": &"cluster_rack",
		&"shoulder_r": &"missiles", &"torso": &"ablative_plating"}))
	var ratio: float = s.loadout_weight / s.weight_capacity
	assert_gt(ratio, 1.0, "%.0f t" % s.loadout_weight)
	assert_eq(s.weight_class, StatResolver.WeightClass.HEAVY)
	assert_almost_eq(s.sprint_speed, base.sprint_speed * (1.0 - StatResolver.overweight_strain(ratio, p)), 0.001,
		"over capacity, top speed drops too")
	assert_gt(s.boost_recharge, base.boost_recharge)


func test_power_draw_over_the_reactor_scales_supply() -> void:
	var s: MechStats = StatResolver.resolve(base, loadout({&"left_arm": &"gauss", &"right_arm": &"minigun",
		&"shoulder_l": &"tesla_coil", &"shoulder_r": &"swarm_rack"}))
	assert_gt(s.power_draw, s.reactor_output)
	assert_almost_eq(s.power_supply, s.reactor_output / s.power_draw, 0.0001, "over the output: everything scaled down")
	var p := PowerSystem.new()
	p.configure(s)
	p.supply = s.power_supply
	for sys: int in 3:
		assert_almost_eq(p.mult(sys), s.power_supply, 0.02, "every system scales down")


func test_resolve_leaves_the_base_untouched() -> void:
	var before: Array = [base.accel_time, base.weight_capacity, base.damage_bonus]
	var hp: Array = base.components.map(func(c: MechComponentStats) -> float: return c.max_hp)
	var s: MechStats = StatResolver.resolve(base, loadout({&"torso": &"ablative_plating", &"legs": &"tracked_legs",
		&"utility": &"glass_cannon"}))
	assert_ne(s.components.map(func(c: MechComponentStats) -> float: return c.max_hp), hp)
	assert_eq([base.accel_time, base.weight_capacity, base.damage_bonus], before)
	assert_eq(base.components.map(func(c: MechComponentStats) -> float: return c.max_hp), hp)
	assert_eq(base.loadout_weight, 0.0)
