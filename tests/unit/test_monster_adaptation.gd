extends GutTest
## Spec v2 11.7 damage adaptation: rolling window, build, cap, decay, cues.

var stats: MonsterStats
var a: MonsterAdaptation


func before_each() -> void:
	stats = load("res://data/monster/monster_stats.tres") as MonsterStats
	a = MonsterAdaptation.new()
	a.configure(stats)


func _run(seconds: float, cat: int, dps: float) -> Array[int]:
	var crossed: Array[int] = []
	var t: float = 0.0
	while t < seconds:
		a.record(cat, dps * 0.1)
		crossed.append_array(a.update(0.1))
		t += 0.1
	return crossed


func test_categories() -> void:
	var info := DamageInfo.make(10.0, DamageInfo.Type.PLASMA, Vector3.ZERO, Vector3.FORWARD, null)
	assert_eq(MonsterAdaptation.category(info), MonsterAdaptation.Category.PLASMA)
	info.type = DamageInfo.Type.FIRE
	assert_eq(MonsterAdaptation.category(info), MonsterAdaptation.Category.FIRE)
	info.is_melee = true
	assert_eq(MonsterAdaptation.category(info), MonsterAdaptation.Category.MELEE)
	assert_eq(MonsterAdaptation.NAMES.size(), MonsterAdaptation.Category.size())


func test_nothing_builds_under_the_damage_floor() -> void:
	_run(20.0, MonsterAdaptation.Category.KINETIC, stats.adapt_min_damage / stats.adapt_window * 0.5)
	assert_eq(a.resist[MonsterAdaptation.Category.KINETIC], 0.0)


func test_reliance_builds_up_to_the_cap_and_cues_once_per_level() -> void:
	var crossed: Array[int] = _run(120.0, MonsterAdaptation.Category.KINETIC, 200.0)
	assert_almost_eq(a.resist[MonsterAdaptation.Category.KINETIC], stats.adapt_cap, 0.0001)
	assert_almost_eq(a.mult(MonsterAdaptation.Category.KINETIC), 1.0 - stats.adapt_cap, 0.0001)
	assert_almost_eq(a.level(MonsterAdaptation.Category.KINETIC), 1.0, 0.0001)
	assert_eq(crossed.size(), stats.adapt_cues.size(), "one cue per level")
	assert_eq(a.top(), MonsterAdaptation.Category.KINETIC)
	assert_eq(a.resist[MonsterAdaptation.Category.EXPLOSIVE], 0.0)


func test_mixed_damage_does_not_adapt() -> void:
	for i: int in 600:
		a.record(i % 3, 30.0)
		a.update(0.1)
	for c: int in MonsterAdaptation.Category.size():
		assert_eq(a.resist[c], 0.0)


func test_switching_decays_it() -> void:
	_run(60.0, MonsterAdaptation.Category.KINETIC, 200.0)
	var high: float = a.resist[MonsterAdaptation.Category.KINETIC]
	_run(stats.adapt_window + 5.0, MonsterAdaptation.Category.EXPLOSIVE, 200.0)
	assert_lt(a.resist[MonsterAdaptation.Category.KINETIC], high - stats.adapt_decay * 10.0)
	assert_gt(a.resist[MonsterAdaptation.Category.EXPLOSIVE], 0.0, "the new favourite builds instead")


func test_the_window_forgets_old_damage() -> void:
	a.record(MonsterAdaptation.Category.ACID, 1000.0)
	a.update(0.5)
	assert_almost_eq(a.share(MonsterAdaptation.Category.ACID), 1.0, 0.0001)
	for i: int in ceili(stats.adapt_window) + 1:
		a.update(1.0)
	assert_eq(a.total(), 0.0)


func test_the_damage_model_applies_and_records_it() -> void:
	var m := MonsterDamageModel.new()
	m.configure(stats)
	var hit := DamageInfo.make(100.0, DamageInfo.Type.KINETIC, Vector3.ZERO, Vector3.FORWARD, null)
	var fresh: float = m.damage_for(&"head", hit, 1.0)
	m.apply_hit(&"head", hit)
	assert_gt(m.adaptation.total(), 0.0)
	m.adaptation.resist[MonsterAdaptation.Category.KINETIC] = stats.adapt_cap * 0.9
	assert_almost_eq(m.damage_for(&"head", hit, 1.0), fresh, 0.001, "a filling meter cuts nothing")
	m.adaptation.resist[MonsterAdaptation.Category.KINETIC] = stats.adapt_cap
	assert_almost_eq(m.damage_for(&"head", hit, 1.0), fresh * 0.5, 0.001, "fully adapted: half damage")
	var before: float = m.adaptation.total()
	m.kill(&"tail")
	assert_eq(m.adaptation.total(), before, "kills (rip, finisher) are not counted")
