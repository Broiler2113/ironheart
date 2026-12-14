extends GutTest
## Overdrive (spec v2 7.5): boosted for its duration, then a meltdown with
## slow dissipation, then a cooldown before it can run again.

const DT: float = 1.0 / 60.0
var stats: MechStats
var o: Overdrive


func before_each() -> void:
	stats = load("res://data/mech/mech_stats.tres") as MechStats
	o = Overdrive.new()
	o.configure(stats)


func _run(seconds: float) -> int:
	var ends: int = 0
	for i: int in int(roundf(seconds / DT)):
		ends += int(o.update(DT))
	return ends


func test_ready_is_neutral() -> void:
	assert_eq(o.state, Overdrive.State.READY)
	assert_eq(o.speed_mult(), 1.0)
	assert_eq(o.fire_rate_mult(), 1.0)
	assert_eq(o.dissipation_mult(), 1.0)
	assert_eq(o.gauge(), 1.0)


func test_runs_for_its_duration_then_melts_down_once() -> void:
	assert_true(o.try_start())
	assert_false(o.try_start(), "no restarting while active")
	assert_true(o.active())
	assert_eq(o.speed_mult(), stats.overdrive_speed_mult)
	assert_eq(o.fire_rate_mult(), stats.overdrive_fire_rate_mult)
	assert_eq(o.dissipation_mult(), stats.overdrive_dissipation_mult)
	assert_gt(o.speed_mult(), 1.0)
	assert_eq(_run(stats.overdrive_duration - 0.1), 0)
	assert_true(o.active())
	assert_eq(_run(0.2), 1, "the meltdown starts once")
	assert_eq(o.state, Overdrive.State.MELTDOWN)
	assert_eq(o.speed_mult(), 1.0, "the boost is gone")
	assert_lt(o.dissipation_mult(), 1.0, "and heat sheds slowly")


func test_cooldown_before_the_next_run() -> void:
	o.try_start()
	_run(stats.overdrive_duration + stats.meltdown_duration + 0.1)
	assert_eq(o.state, Overdrive.State.COOLDOWN)
	assert_eq(o.dissipation_mult(), 1.0)
	assert_false(o.try_start())
	assert_lt(o.gauge(), 0.1)
	_run(stats.overdrive_cooldown)
	assert_eq(o.state, Overdrive.State.READY)
	assert_true(o.try_start())
