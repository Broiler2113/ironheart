extends GutTest
## Spec v2 11.3 fairness validators and the bot dodge simulation.

var stats: MonsterStats
var rules: AttackRules
var mech: MechStats
var hard: float


func before_each() -> void:
	stats = (load("res://data/monster/monster_stats.tres") as MonsterStats).duplicate(true) as MonsterStats
	rules = load("res://data/monster/attack_rules.tres") as AttackRules
	mech = load("res://data/mech/mech_stats.tres") as MechStats
	hard = (load("res://data/difficulty/difficulty_hard.tres") as DifficultyPreset).telegraph_mult


func _only(id: StringName) -> AttackStats:
	for a: AttackStats in stats.attacks:
		if a.id == id:
			var copy: AttackStats = a.duplicate() as AttackStats
			stats.attacks = [copy]
			return copy
	return null


func test_the_moveset_is_fair_on_hard() -> void:
	var errors: PackedStringArray = AttackValidator.validate(stats, rules, mech, hard)
	assert_eq(errors, PackedStringArray(), "\n".join(errors))


func test_rules_cover_every_shape() -> void:
	assert_eq(rules.min_telegraph.size(), AttackStats.Shape.size())
	assert_eq(rules.min_recovery.size(), AttackStats.Shape.size())


func test_short_telegraph_and_recovery_fail() -> void:
	var a: AttackStats = _only(&"claw_swipe")
	a.windup = 0.1
	a.recovery = 0.1
	var e: String = "\n".join(AttackValidator.validate(stats, rules, mech, hard))
	assert_string_contains(e, "telegraph")
	assert_string_contains(e, "recovery")


func test_long_combo_fails() -> void:
	_only(&"claw_swipe").combo_hits = rules.max_combo_hits + 1
	assert_string_contains("\n".join(AttackValidator.validate(stats, rules, mech, hard)), "combo")


func test_shared_cue_fails() -> void:
	var a: AttackStats = _only(&"claw_swipe")
	var b: AttackStats = a.duplicate() as AttackStats
	b.id = &"copy"
	stats.attacks = [a, b]
	assert_string_contains("\n".join(AttackValidator.validate(stats, rules, mech, hard)), "not distinct")


func test_an_unavoidable_ring_fails_unless_boost_dodges_it() -> void:
	var a: AttackStats = _only(&"stomp")
	a.speed = 2000.0
	a.reach = 2000.0
	a.dodge_by_boost = false
	assert_string_contains("\n".join(AttackValidator.validate(stats, rules, mech, hard)), "no dodge")
	a.dodge_by_boost = true
	assert_eq(AttackValidator.validate(stats, rules, mech, hard), PackedStringArray())


func test_armor_check_skips_the_dodge() -> void:
	var a: AttackStats = _only(&"core_beam")
	assert_true(a.armor_check)
	a.armor_check = false
	assert_string_contains("\n".join(AttackValidator.validate(stats, rules, mech, hard)), "no dodge")


func test_dodging_needs_the_dash() -> void:
	var a: AttackStats = _only(&"claw_swipe")
	assert_true(AttackValidator.dodgeable(stats, a, mech, rules.reaction_time, 0.55, 30.0))
	var slow: MechStats = mech.duplicate() as MechStats
	slow.boost_speed = 5.0
	slow.sprint_speed = 5.0
	assert_false(AttackValidator.dodgeable(stats, a, slow, rules.reaction_time, 0.55, 30.0))


func test_the_worst_phase_is_checked() -> void:
	var a: AttackStats = _only(&"claw_swipe")
	assert_eq(AttackValidator.fastest_speed(stats, a), stats.attack_speed[stats.attack_speed.size() - 1])
	a.max_phase = 1
	assert_eq(AttackValidator.fastest_speed(stats, a), stats.attack_speed[0])
