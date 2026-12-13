extends GutTest
## Power allocation: presets, smooth 0.6 s transitions, fine adjustment and
## the per-system multipliers.

const DT: float = 1.0 / 60.0
var stats: MechStats
var p: PowerSystem


func before_each() -> void:
	stats = load("res://data/mech/mech_stats.tres") as MechStats
	p = PowerSystem.new()
	p.configure(stats)


func _sum(v: Vector3) -> float:
	return v.x + v.y + v.z


func test_starts_balanced_with_unit_mults() -> void:
	for s: int in 3:
		assert_almost_eq(p.mult(s), 1.0, 0.02)
	assert_almost_eq(_sum(p.allocation), 1.0, 0.0001)


func test_preset_transition_is_smooth_and_takes_transition_time() -> void:
	p.select(PowerSystem.Preset.WEAPONS)
	var target: Vector3 = stats.preset_weapons / _sum(stats.preset_weapons)
	var prev: float = p.allocation.x
	var t: float = 0.0
	while p.transitioning() and t < 5.0:
		p.update(DT)
		t += DT
		assert_gte(p.allocation.x, prev - 0.0001, "weapons share rises monotonically")
		assert_almost_eq(_sum(p.allocation), 1.0, 0.0001, "allocation always sums to the pool")
		prev = p.allocation.x
	assert_almost_eq(t, stats.preset_transition_time, 2.0 * DT)
	assert_almost_eq(p.allocation.x, target.x, 0.0001)
	assert_gt(p.mult(PowerSystem.System.WEAPONS), 1.0)
	assert_lt(p.mult(PowerSystem.System.MOBILITY), 1.0)


func test_halfway_is_between() -> void:
	p.select(PowerSystem.Preset.SHIELD)
	for i: int in int(stats.preset_transition_time * 0.5 / DT):
		p.update(DT)
	var target: float = stats.preset_shield.y / _sum(stats.preset_shield)
	assert_between(p.allocation.y, 1.0 / 3.0 + 0.01, target - 0.01)


func test_fine_adjustment_moves_one_step() -> void:
	var before: float = p.target.z
	p.nudge(PowerSystem.System.MOBILITY)
	assert_almost_eq(p.target.z, before + stats.fine_step, 0.0001)
	assert_almost_eq(_sum(p.target), 1.0, 0.0001)
	assert_eq(p.preset, -1)
	for i: int in 60:
		p.nudge(PowerSystem.System.MOBILITY)
	assert_gte(p.target.x, PowerSystem.MIN_SHARE - 0.0001, "never starves a system below the floor")
	assert_gte(p.target.y, PowerSystem.MIN_SHARE - 0.0001)


func test_pool_mult_scales_all_systems() -> void:
	p.pool_mult = 0.5
	for s: int in 3:
		assert_almost_eq(p.mult(s), 0.75, 0.02)
