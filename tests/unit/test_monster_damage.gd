extends GutTest
## Monster damage math, part-break consequences, poise/stagger, collapse,
## leg regrowth, core protection and overall health.

var stats: MonsterStats
var m: MonsterDamageModel


func before_each() -> void:
	stats = load("res://data/monster/monster_stats.tres") as MonsterStats
	m = MonsterDamageModel.new()
	m.configure(stats)


func _hit(amount: float, type: int = DamageInfo.Type.KINETIC, poise: float = 0.0) -> DamageInfo:
	var d := DamageInfo.make(amount, type, Vector3.ZERO, Vector3.FORWARD, null)
	d.poise = poise
	return d


func _part(id: StringName) -> MonsterPartStats:
	return m.parts[id] as MonsterPartStats


func test_resource_lists_all_parts_with_weights_summing_to_100() -> void:
	var expected: Array[StringName] = [&"head", &"jaw", &"left_arm", &"right_arm", &"tail", &"plate_1", &"plate_2",
		&"plate_3", &"plate_4", &"left_leg", &"right_leg", &"core"]
	assert_eq(m.ids, expected)
	var w: float = 0.0
	for id: StringName in m.ids:
		w += _part(id).weight
		assert_gt(_part(id).max_hp, 0.0, "%s has HP" % id)
	assert_almost_eq(w, 100.0, 0.001)
	assert_almost_eq(m.overall_health(), 1.0, 0.0001)


func test_armor_percent_then_flat_with_chip_floor() -> void:
	var p: MonsterPartStats = _part(&"plate_1")
	var raw: float = 9.0 * p.mult_kinetic
	assert_almost_eq(m.damage_for(&"plate_1", _hit(9.0), 1.0), raw * (1.0 - p.armor_pct) - p.armor_flat, 0.001)
	assert_almost_eq(m.damage_for(&"plate_1", _hit(1.0), 1.0), 1.0 * p.mult_kinetic * stats.min_damage_share, 0.001,
		"tiny hits still chip")
	assert_almost_eq(m.damage_for(&"head", _hit(100.0), 1.0), 100.0 * (1.0 - _part(&"head").armor_pct), 0.001)


func test_damage_type_multipliers() -> void:
	var flesh: float = m.damage_for(&"head", _hit(100.0), 1.0)
	assert_almost_eq(m.damage_for(&"head", _hit(100.0, DamageInfo.Type.ACID), 1.0), flesh * _part(&"head").mult_acid, 0.001)
	assert_gt(m.damage_for(&"plate_1", _hit(100.0, DamageInfo.Type.EXPLOSIVE), 1.0), m.damage_for(&"plate_1", _hit(100.0), 1.0),
		"explosives beat armor plates")
	for t: int in DamageInfo.Type.values():
		for id: StringName in m.ids:
			assert_gt(_part(id).type_mult(t), 0.0, "%s takes damage type %d" % [id, t])
	assert_gt(m.damage_for(&"plate_1", _hit(100.0, DamageInfo.Type.PLASMA), 1.0), m.damage_for(&"plate_1", _hit(100.0), 1.0),
		"plasma burns through plates")
	assert_lt(m.damage_for(&"plate_1", _hit(100.0, DamageInfo.Type.FIRE), 1.0), m.damage_for(&"head", _hit(100.0, DamageInfo.Type.FIRE), 1.0),
		"fire barely scorches plates")


func test_weak_point_zone_multiplier() -> void:
	assert_almost_eq(m.damage_for(&"head", _hit(100.0), stats.eye_mult), m.damage_for(&"head", _hit(100.0), 1.0) * stats.eye_mult, 0.001)


func test_sever_mult_only_on_severable_parts() -> void:
	var info: DamageInfo = _hit(100.0)
	info.sever_mult = 2.5
	var arm: MonsterPartStats = _part(&"left_arm")
	assert_almost_eq(m.damage_for(&"left_arm", info, 1.0), 250.0 * (1.0 - arm.armor_pct) - arm.armor_flat, 0.01)
	assert_almost_eq(m.damage_for(&"head", info, 1.0), m.damage_for(&"head", _hit(100.0), 1.0), 0.001)


func test_plates_protect_the_core_until_broken() -> void:
	assert_almost_eq(m.core_mult(), stats.core_protected_mult, 0.0001)
	m.kill(&"plate_1")
	m.kill(&"plate_2")
	assert_almost_eq(m.core_mult(), lerpf(stats.core_protected_mult, 1.0, 0.5), 0.0001)
	assert_false(m.core_exposed())
	m.kill(&"plate_3")
	m.kill(&"plate_4")
	assert_true(m.core_exposed())
	assert_almost_eq(m.core_mult(), stats.core_exposed_mult, 0.0001)


func test_phase_four_forces_the_core_open() -> void:
	m.core_forced_open = true
	assert_true(m.core_exposed())
	assert_almost_eq(m.damage_for(&"core", _hit(100.0), 1.0), 100.0 * stats.core_exposed_mult, 0.01)


func test_core_cannot_die_before_phase_four() -> void:
	var r: Dictionary = m.kill(&"core")
	assert_false(r["died"])
	assert_almost_eq(float(m.hp[&"core"]), 1.0, 0.0001)
	m.phase = 4
	r = m.kill(&"core")
	assert_true(r["died"])
	assert_false(m.alive(&"core"))


## Phase 4: hits floor the core and knock the monster down for the
## finisher; only kill() (the finisher) destroys it.
func test_phase_four_core_floor_opens_the_finisher() -> void:
	m.phase = 4
	m.core_forced_open = true
	assert_false(m.finishable())
	var r: Dictionary = m.apply_hit(&"core", _hit(1.0e7))
	assert_false(r["died"])
	assert_true(r["collapsed"])
	assert_almost_eq(float(m.hp[&"core"]), 1.0, 0.0001)
	assert_almost_eq(m.collapse_left, stats.finisher_window, 0.0001)
	assert_true(m.finishable())
	m.hold_down(30.0)
	assert_almost_eq(m.collapse_left, 30.0, 0.0001)
	assert_true(m.kill(&"core")["died"])
	assert_false(m.finishable())


## Spec v2 11.5: generated monsters use three phases; the third is final.
func test_three_phase_template_finishes_in_phase_three() -> void:
	var three: MonsterStats = stats.duplicate() as MonsterStats
	three.phase_thresholds = PackedFloat32Array([0.65, 0.3])
	assert_eq(three.final_phase(), 3)
	assert_eq(stats.final_phase(), 4)
	assert_eq(MonsterBrain.phase_for_health(0.5, three.phase_thresholds), 2)
	assert_eq(MonsterBrain.phase_for_health(0.2, three.phase_thresholds), 3)
	var t := MonsterDamageModel.new()
	t.configure(three)
	t.phase = 2
	assert_false(t.kill(&"core")["died"])
	t.phase = 3
	t.core_forced_open = true
	assert_true(t.apply_hit(&"core", _hit(1.0e7))["collapsed"])
	assert_true(t.finishable())
	assert_true(t.kill(&"core")["died"])


func test_core_floor_does_not_collapse_before_phase_four() -> void:
	m.phase = 3
	var r: Dictionary = m.apply_hit(&"core", _hit(1.0e7))
	assert_false(r["collapsed"])
	assert_false(m.is_down())


func test_severing_an_arm() -> void:
	var r: Dictionary = m.kill(&"left_arm")
	assert_true(r["severed"])
	assert_true(r["staggered"], "severing staggers")
	assert_false(m.has_part(&"left_arm"))
	assert_true(m.has_part(&"right_arm"))
	assert_true(m.is_staggered())
	r = m.apply_hit(&"left_arm", _hit(100.0))
	assert_eq(float(r["damage"]), 0.0, "a severed part takes no more damage")


func test_jaw_breaks_without_severing() -> void:
	var r: Dictionary = m.kill(&"jaw")
	assert_true(r["broke"])
	assert_false(r["severed"])
	assert_true(m.jaw_broken())


func test_tail_loss_lowers_poise_threshold() -> void:
	var before: float = m.poise_threshold()
	m.kill(&"tail")
	assert_almost_eq(m.poise_threshold(), before * stats.tailless_poise_mult, 0.001)


func test_poise_staggers_then_recovers() -> void:
	var r: Dictionary = m.apply_hit(&"head", _hit(10.0, DamageInfo.Type.KINETIC, stats.poise_threshold * 0.6))
	assert_false(r["staggered"])
	r = m.apply_hit(&"head", _hit(10.0, DamageInfo.Type.KINETIC, stats.poise_threshold * 0.6))
	assert_true(r["staggered"])
	assert_eq(m.poise, 0.0, "poise resets on stagger")
	var ended: bool = false
	var t: float = 0.0
	while not ended and t < 10.0:
		ended = bool(m.update(0.1)["stagger_ended"])
		t += 0.1
	assert_almost_eq(t, stats.stagger_time, 0.11)


func test_poise_decays_after_a_quiet_spell() -> void:
	m.apply_hit(&"head", _hit(10.0, DamageInfo.Type.KINETIC, 100.0))
	m.update(stats.poise_recovery_delay * 0.5)
	assert_almost_eq(m.poise, 100.0, 0.001)
	for i: int in 30:
		m.update(0.1)
	assert_lt(m.poise, 100.0)


func test_melee_bonus_only_when_down() -> void:
	var info: DamageInfo = _hit(100.0)
	info.is_melee = true
	info.vs_staggered_mult = 2.5
	var normal: float = m.damage_for(&"head", info, 1.0)
	m.stagger(3.0)
	assert_almost_eq(m.damage_for(&"head", info, 1.0), normal * 2.5, 0.01)


func test_leg_loss_collapses_then_regrows_on_standing() -> void:
	var r: Dictionary = m.kill(&"left_leg")
	assert_true(r["collapsed"])
	assert_true(m.is_collapsed())
	assert_false(m.stagger(2.0), "no stagger on top of a collapse")
	assert_almost_eq(m.limp(), 1.0, 0.0001)
	var stood: bool = false
	var t: float = 0.0
	while not stood and t < 20.0:
		stood = bool(m.update(0.1)["stood_up"])
		t += 0.1
	assert_almost_eq(t, stats.collapse_time, 0.11)
	assert_almost_eq(m.fraction(&"left_leg"), stats.leg_restore_after_collapse, 0.001)
	assert_false(bool(m.broken[&"left_leg"]))


func test_damaged_leg_regrows_slowly_up_to_cap() -> void:
	m.apply_hit(&"right_leg", _hit(4000.0))
	var low: float = m.fraction(&"right_leg")
	assert_lt(low, stats.limp_threshold)
	assert_gt(m.limp(), 0.0)
	m.update(stats.leg_regen_delay - 1.0)
	assert_almost_eq(m.fraction(&"right_leg"), low, 0.0001, "no regrowth before the delay")
	for i: int in 1200:
		m.update(0.5)
	assert_almost_eq(m.fraction(&"right_leg"), stats.leg_regen_cap, 0.001)


func test_overall_health_is_weighted() -> void:
	for id: StringName in MonsterDamageModel.PLATES:
		m.kill(id)
	assert_almost_eq(m.overall_health(), 0.8, 0.0001, "four plates are 20% of the bar")
	var core_only := MonsterDamageModel.new()
	core_only.configure(stats)
	core_only.phase = 4
	core_only.kill(&"core")
	assert_almost_eq(core_only.overall_health(), 1.0 - _part(&"core").weight / 100.0, 0.0001)


func test_invulnerable_blocks_damage_and_hp_mult_scales() -> void:
	m.invulnerable = true
	assert_eq(float(m.apply_hit(&"head", _hit(500.0))["damage"]), 0.0)
	var hard := MonsterDamageModel.new()
	hard.configure(stats, 1.2)
	assert_almost_eq(float(hard.max_hp[&"core"]), _part(&"core").max_hp * 1.2, 0.01)
