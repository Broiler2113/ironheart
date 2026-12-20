extends GutTest
## Mech damage model: armor, damage passed on from destroyed parts, the
## exposed reactor, acid, each component's effects, the lose triggers and
## the repair bay.

var stats: MechStats


func before_each() -> void:
	stats = load("res://data/mech/mech_stats.tres") as MechStats


func _integrity(s: MechStats = stats, charges: int = 3) -> MechIntegrity:
	return MechIntegrity.new(s, charges)


## Sets a component straight to `frac` of its max HP.
func _hp_to(m: MechIntegrity, c: StringName, frac: float) -> void:
	m.hp[c] = m.max_hp(c) * frac


func test_data_matches_hitboxes() -> void:
	var m := _integrity()
	assert_eq(m.ids.size(), MechBody.COMPONENT_HITBOXES.size())
	for c: StringName in MechBody.COMPONENT_HITBOXES:
		assert_true(m.ids.has(c), "%s has stats" % c)
		assert_gt(m.max_hp(c), 0.0)
	assert_gt(stats.structure_max, 0.0)
	assert_between(stats.repair_cap, 0.5, 0.99, "repairs never restore fully")
	assert_between(stats.damaged_threshold, 0.1, 0.9)


func test_armor_reduces_hits_and_drains_structure() -> void:
	var m := _integrity()
	var spec: MechComponentStats = stats.components[m.ids.find(&"torso")]
	var dealt: float = m.apply(&"torso", 100.0, DamageInfo.Type.KINETIC)
	assert_almost_eq(dealt, 100.0 * (1.0 - spec.armor_pct) - spec.armor_flat, 0.01)
	assert_almost_eq(m.hp[&"torso"], spec.max_hp - dealt, 0.01)
	assert_almost_eq(m.structure, stats.structure_max - dealt, 0.01)
	var small: float = spec.armor_flat * 0.5
	assert_almost_eq(m.apply(&"torso", small, DamageInfo.Type.KINETIC), small * (1.0 - spec.armor_pct) * (1.0 - stats.armor_flat_cap), 0.01,
		"flat armor stops at most armor_flat_cap of a small hit")
	assert_almost_eq(m.apply(&"torso", 100.0, DamageInfo.Type.KINETIC, 1.0), 100.0, 0.01, "full pierce ignores armor")


func test_destroyed_parts_pass_hits_to_the_torso() -> void:
	var m := _integrity()
	_hp_to(m, &"left_arm", 0.0)
	var torso_hp: float = m.hp[&"torso"]
	m.apply(&"left_arm", 200.0, DamageInfo.Type.KINETIC)
	assert_eq(m.last_hit, &"torso")
	assert_lt(m.hp[&"torso"], torso_hp)
	m.apply(&"cockpit", 50.0, DamageInfo.Type.SHOCK)
	assert_eq(m.last_hit, &"sensors", "shock always lands on the sensors")


func test_destroyed_torso_exposes_the_reactor() -> void:
	var s: MechStats = stats.duplicate() as MechStats
	s.exposed_crit_chance = 1.0
	var m := _integrity(s)
	_hp_to(m, &"torso", 0.0)
	assert_true(m.reactor_exposed())
	var dealt: float = m.apply(&"torso", 200.0, DamageInfo.Type.KINETIC)
	assert_eq(m.last_hit, &"reactor")
	assert_true(m.last_crit)
	var spec: MechComponentStats = s.components[m.ids.find(&"reactor")]
	assert_almost_eq(dealt, (200.0 * (1.0 - spec.armor_pct) - spec.armor_flat) * s.exposed_crit_mult, 0.01)
	s.exposed_crit_chance = 0.0
	m.apply(&"torso", 200.0, DamageInfo.Type.KINETIC)
	assert_false(m.last_crit)


func test_acid_corrodes_armor_and_burns_until_repaired() -> void:
	var m := _integrity()
	var plain: float = _integrity().apply(&"legs", 100.0, DamageInfo.Type.KINETIC)
	m.apply(&"legs", 90.0, DamageInfo.Type.ACID)
	assert_almost_eq(m.armor[&"legs"], 1.0 - 90.0 * stats.acid_corrode, 0.001)
	assert_true(m.burns.has(&"legs"))
	var before: float = m.hp[&"legs"]
	var burned: float = 0.0
	for i: int in 300:
		burned += float(m.tick(1.0 / 60.0).get(&"legs", 0.0))
	assert_false(m.burns.has(&"legs"), "the burn runs out")
	var ticks: float = stats.acid_burn_time / MechIntegrity.BURN_TICK - 1.0
	assert_almost_eq(burned, stats.acid_burn_dps * MechIntegrity.BURN_TICK * ticks, 0.01)
	assert_almost_eq(before - float(m.hp[&"legs"]), burned, 0.01, "burns ignore armor")
	assert_gt(m.apply(&"legs", 100.0, DamageInfo.Type.KINETIC), plain, "corroded armor stops less")
	m.start_repair(&"legs")
	m.tick(stats.repair_duration + 0.01)
	assert_eq(m.armor[&"legs"], 1.0, "repair restores the armor")


func test_arm_damage_spreads_then_disables_the_weapon() -> void:
	var m := _integrity()
	assert_eq(m.spread_mult(&"right_arm"), 1.0)
	_hp_to(m, &"right_arm", stats.damaged_threshold + 0.01)
	assert_eq(m.spread_mult(&"right_arm"), 1.0, "no effect above the threshold")
	_hp_to(m, &"right_arm", stats.damaged_threshold * 0.5)
	assert_almost_eq(m.spread_mult(&"right_arm"), lerpf(1.0, stats.arm_spread_mult, 0.5), 0.001)
	assert_true(m.arm_usable(&"right_arm"))
	_hp_to(m, &"right_arm", 0.0)
	assert_false(m.arm_usable(&"right_arm"), "weapon unusable")
	assert_true(m.arm_usable(&"left_arm"))


func test_leg_damage_slows_then_crawls() -> void:
	var m := _integrity()
	assert_eq(m.move_mult(), 1.0)
	assert_eq(m.boost_regen_mult(), 1.0)
	_hp_to(m, &"legs", stats.damaged_threshold * 0.5)
	assert_almost_eq(m.move_mult(), lerpf(1.0, stats.legs_move_mult, 0.5), 0.001)
	assert_eq(m.boost_regen_mult(), stats.boost_damaged_regen_mult)
	assert_gt(m.shake_mult(), 1.0, "more camera shake")
	assert_true(m.boost_allowed())
	_hp_to(m, &"legs", 0.0)
	assert_eq(m.move_mult(), stats.legs_crawl_mult)
	assert_false(m.boost_allowed(), "no boost without legs")


func test_sensor_damage_delays_then_disables_lock() -> void:
	var m := _integrity()
	assert_eq(m.lock_time_mult(), 1.0)
	_hp_to(m, &"sensors", stats.damaged_threshold * 0.5)
	assert_gt(m.lock_time_mult(), 1.0)
	assert_true(m.lock_enabled())
	_hp_to(m, &"sensors", 0.0)
	assert_false(m.lock_enabled(), "lock-on disabled")


func test_hud_degradation_follows_sensor_hp() -> void:
	var m := _integrity()
	var prev: float = -1.0
	for frac: float in [1.0, 0.6, 0.4, 0.25, 0.1, 0.01]:
		_hp_to(m, &"sensors", frac)
		var d: float = m.hud_degradation()
		assert_true(d >= prev, "rises as sensor HP falls (%.2f -> %.2f)" % [frac, d])
		prev = d
	_hp_to(m, &"sensors", 1.0)
	assert_eq(m.hud_degradation(), 0.0)
	_hp_to(m, &"sensors", 0.0)
	assert_eq(m.hud_degradation(), 1.0, "full distortion when destroyed")


func test_reactor_damage_cuts_power_and_cooling() -> void:
	var m := _integrity()
	assert_eq(m.power_pool_mult(), 1.0)
	_hp_to(m, &"reactor", 0.1)
	assert_lt(m.power_pool_mult(), 1.0)
	assert_lt(m.heat_dissipation_mult(), 1.0)


func test_lose_triggers() -> void:
	var m := _integrity()
	assert_eq(m.loss_reason(), &"")
	_hp_to(m, &"reactor", 0.0)
	assert_eq(m.loss_reason(), &"reactor")
	m = _integrity()
	_hp_to(m, &"cockpit", 0.0)
	assert_eq(m.loss_reason(), &"cockpit")
	m = _integrity()
	_hp_to(m, &"torso", 0.0)
	_hp_to(m, &"legs", 0.0)
	assert_eq(m.loss_reason(), &"", "losing other parts is survivable")
	while m.structure > 0.0:
		m.apply(&"legs", 400.0, DamageInfo.Type.KINETIC)
		m.hp[&"reactor"] = m.max_hp(&"reactor")
	assert_eq(m.loss_reason(), &"structure", "total structure at 0")


func test_repair_menu_flow() -> void:
	var m := _integrity()
	_hp_to(m, &"right_arm", 0.3)
	_hp_to(m, &"legs", 0.6)
	assert_eq(m.menu_input(true, 0), &"", "first press opens the menu")
	assert_true(m.menu_open)
	assert_eq(m.menu_entry(), &"right_arm", "opens on the most damaged part")
	var legs_row: int = m.ids.find(&"legs")
	m.menu_input(false, legs_row - m.menu_index)
	assert_eq(m.menu_entry(), &"legs")
	m.menu_input(false, 1)
	assert_eq(m.menu_entry(), &"", "the last row cancels")
	m.menu_input(true, 0)
	assert_false(m.menu_open)
	assert_eq(m.charges, 3, "cancel costs nothing")
	m.menu_input(true, 0)
	assert_eq(m.menu_input(true, 0), &"right_arm")
	assert_eq(m.charges, 2)
	assert_eq(m.menu_input(true, 0), &"", "no menu while repairing")
	assert_false(m.menu_open)
	m.tick(stats.repair_duration - 0.1)
	assert_almost_eq(m.fraction(&"right_arm"), 0.3, 0.001, "not restored before it finishes")
	m.tick(0.2)
	assert_eq(m.repairing, &"")
	assert_almost_eq(m.fraction(&"right_arm"), 0.3 + stats.repair_amount, 0.001)


func test_repair_never_restores_fully() -> void:
	var m := _integrity(stats, 2)
	_hp_to(m, &"torso", stats.repair_cap - 0.05)
	m.structure = stats.structure_max * 0.5
	assert_true(m.start_repair(&"torso"))
	m.tick(stats.repair_duration + 0.01)
	assert_almost_eq(m.fraction(&"torso"), stats.repair_cap, 0.001, "capped")
	assert_almost_eq(m.structure, stats.structure_max * 0.5 + m.max_hp(&"torso") * 0.05, 0.01, "structure patched by as much")
	assert_false(m.can_repair(&"torso"), "nothing to gain at the cap")
	_hp_to(m, &"cockpit", 0.5)
	assert_true(m.start_repair(&"cockpit"))
	m.tick(stats.repair_duration + 0.01)
	assert_eq(m.charges, 0)
	_hp_to(m, &"legs", 0.1)
	assert_false(m.can_repair(&"legs"), "out of charges")
	assert_eq(m.menu_input(true, 0), &"")
	assert_false(m.menu_open, "the menu stays shut with no charges")


func test_cockpit_alert_follows_damage_and_heat() -> void:
	var m := _integrity()
	assert_eq(m.alert(false, false), MechIntegrity.Alert.NORMAL)
	assert_eq(m.alert(true, false), MechIntegrity.Alert.WARNING, "heat warning")
	_hp_to(m, &"left_arm", 0.3)
	assert_eq(m.alert(false, false), MechIntegrity.Alert.WARNING, "a damaged part")
	_hp_to(m, &"reactor", 0.3)
	assert_eq(m.alert(false, false), MechIntegrity.Alert.LEAK, "reactor leak")
	assert_eq(m.alert(false, true), MechIntegrity.Alert.CRITICAL, "overheated")
	_hp_to(m, &"cockpit", 0.3)
	assert_eq(m.alert(false, false), MechIntegrity.Alert.CRITICAL, "cockpit breach")
	var n := _integrity()
	n.structure = stats.structure_max * 0.2
	assert_eq(n.alert(false, false), MechIntegrity.Alert.CRITICAL, "structure low")


func test_repair_direct_selection_cancel_and_schematic_pick() -> void:
	var m := _integrity()
	_hp_to(m, &"right_arm", 0.25)
	_hp_to(m, &"legs", 0.55)
	_hp_to(m, &"sensors", 0.40)
	assert_almost_eq(m.repair_preview_fraction(&"legs"), minf(0.55 + stats.repair_amount, stats.repair_cap), 0.001)

	# Open menu (defaults to most damaged: right_arm), then pick legs directly via index.
	assert_eq(m.menu_input(true, 0), &"")
	assert_true(m.menu_open)
	assert_eq(m.menu_entry(), &"right_arm")
	# Picking an intact part (torso at 100%) highlights it without spending a charge.
	var torso_idx: int = m.ids.find(&"torso")
	assert_eq(m.menu_input(false, 0, torso_idx), &"")
	assert_true(m.menu_open, "intact pick keeps menu open")
	assert_eq(m.menu_entry(), &"torso")
	assert_eq(m.charges, 3, "no charge spent on intact part")
	# Cancel closes the menu cleanly.
	assert_eq(m.menu_input(false, 0, -1, true), &"")
	assert_false(m.menu_open)
	assert_eq(m.charges, 3)

	# Reopen and pick legs directly (overriding default right_arm).
	m.menu_input(true, 0)
	var legs_idx: int = m.ids.find(&"legs")
	assert_eq(m.menu_input(false, 0, legs_idx), &"legs", "direct index starts repairing chosen component")
	assert_eq(m.repairing, &"legs")
	assert_false(m.menu_open)
	assert_eq(m.charges, 2)
	m.tick(stats.repair_duration + 0.05)
	assert_eq(m.repairing, &"")

	# Direct schematic click starts repairing sensors immediately.
	assert_eq(m.direct_repair_pick(&"sensors"), &"sensors")
	assert_eq(m.repairing, &"sensors")
	assert_eq(m.charges, 1)


