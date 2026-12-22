extends GutTest
## Spec v2.3 7.7: the effect budget holds category and global caps, refuses
## low priority first and never cuts live effects, thins by distance, and a
## burst's peak allowance runs out back to the sustained budget. The light
## budget keeps the nearest lights within its caps.

var cfg: EffectBudgetConfig = load("res://data/vfx/effect_budget.tres")


func _budget() -> EffectBudget:
	return EffectBudget.new(cfg, 10000.0, 40000.0)


func test_caps_and_priority() -> void:
	var b: EffectBudget = _budget()
	var sparks_cap: float = float(cfg.shares[&"sparks"]) * b.peak
	for i: int in 400:
		b.grant(&"sparks", 500.0, 10.0, EffectBudget.Priority.NORMAL, 10.0)
	assert_almost_eq(b.by_category[EffectBudget.CATEGORIES.find(&"sparks")], sparks_cap, 1.0, "a category stops at its share")
	for c: StringName in [&"smoke", &"fire", &"dust", &"blood"]:
		for i: int in 400:
			b.grant(c, 500.0, 10.0, EffectBudget.Priority.HIGH, 10.0)
	assert_lte(b.total, b.peak + 0.5, "the global cap holds")
	var c := _budget()
	for i: int in 400:
		c.grant(&"dust", 500.0, 10.0, EffectBudget.Priority.NORMAL, 10.0)
	var live: float = c.total
	assert_eq(c.grant(&"smoke", 500.0, 10.0, EffectBudget.Priority.LOW, 10.0), 0.0, "out-of-view effects stop first")
	assert_eq(c.total, live, "refusing cuts nothing live")


func test_distance_thins_and_culls() -> void:
	var b: EffectBudget = _budget()
	assert_eq(b.grant(&"dust", 100.0, 1.0, EffectBudget.Priority.NORMAL, cfg.lod_near), 1.0, "full near")
	var mid: float = b.grant(&"dust", 100.0, 1.0, EffectBudget.Priority.NORMAL, (cfg.lod_near + cfg.lod_far) / 2.0)
	assert_almost_eq(mid, (1.0 + cfg.lod_min) / 2.0, 0.01, "thinner with distance")
	assert_eq(b.grant(&"dust", 100.0, 1.0, EffectBudget.Priority.NORMAL, cfg.lod_far + 1.0), 0.0, "small effects past the LOD reach are refused")
	assert_gt(b.grant(&"fire", 100.0, 1.0, EffectBudget.Priority.HIGH, cfg.lod_far + 1.0), 0.0, "big ones still show")


func test_peak_allowance_runs_out_and_returns() -> void:
	var b: EffectBudget = _budget()
	for i: int in 100:
		b.grant(&"fire", 500.0, 30.0, EffectBudget.Priority.HIGH, 10.0)
	assert_gt(b.total, b.sustained, "a burst goes past sustained")
	for f: int in roundi(cfg.peak_time * 10.0) + 2:
		b.step(0.1)
	assert_true(b.spent, "the allowance runs out")
	assert_eq(b.grant(&"fire", 500.0, 30.0, EffectBudget.Priority.HIGH, 10.0), 0.0, "back to the sustained budget")
	for f: int in 300:
		b.step(0.1)
	assert_eq(b.total, 0.0, "effects expire")
	assert_false(b.spent, "and the allowance returns")


func test_emitters_count_while_they_emit() -> void:
	var b: EffectBudget = _budget()
	var p := GPUParticles3D.new()
	add_child_autofree(p)
	p.emitting = true
	b.add(&"fire", 300.0, 0.0, p)
	b.step(0.1)
	assert_eq(b.total, 300.0)
	p.emitting = false
	b.step(0.1)
	assert_eq(b.total, 0.0, "an emitter that stopped leaves the budget")
	var q := GPUParticles3D.new()
	add_child(q)
	q.emitting = true
	b.add(&"fire", 200.0, 60.0, q)
	q.free()  # its owner went early (City caps how many fires burn)
	b.step(0.1)
	assert_eq(b.total, 0.0, "a freed emitter leaves the budget before its life is up")


func test_light_budget_keeps_the_nearest() -> void:
	var lb := LightBudget.new(24, 2)
	var all: Array[OmniLight3D] = []
	for i: int in 40:
		var l := OmniLight3D.new()
		add_child_autofree(l)
		l.position = Vector3(float(i) * 10.0, 0.0, 0.0)
		lb.add(l, 1.0, true)
		all.append(l)
	lb.update(Vector3.ZERO, 8)
	var on: int = 0
	var shadows: int = 0
	for l: OmniLight3D in all:
		on += 1 if l.visible else 0
		shadows += 1 if l.shadow_enabled else 0
	assert_eq(on, 16, "24 lights less the 8 flashes")
	assert_eq(shadows, 2)
	assert_true(all[0].visible and all[0].shadow_enabled and not all[39].visible, "the nearest win")
