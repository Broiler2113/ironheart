extends GutTest
## Grapple struggle and finisher timing (MechGrapple).

const DT: float = 1.0 / 60.0

var stats: MechStats


func before_each() -> void:
	stats = load("res://data/mech/mech_stats.tres") as MechStats


## Presses alternate buttons every `every` seconds until the struggle ends
## or `limit` seconds pass. Returns [result, seconds].
func _struggle(g: MechGrapple, every: float, alternate: bool, limit: float = 20.0) -> Array:
	var t: float = 0.0
	var next: float = every
	var melee: bool = false
	while t < limit:
		t += DT
		var press: bool = t >= next
		if press:
			next += every
			melee = not melee if alternate else true
		var r: int = g.update(DT, press and melee, press and not melee)
		if r == MechGrapple.Result.RIPPED or r == MechGrapple.Result.SLIPPED:
			return [r, t]
	return [MechGrapple.Result.NONE, t]


func test_fast_alternating_presses_rip_the_part_in_three_to_five_seconds() -> void:
	var g := MechGrapple.new(stats)
	g.start_grapple(&"left_arm")
	assert_true(g.active())
	var r: Array = _struggle(g, 0.2, true)
	assert_eq(r[0], MechGrapple.Result.RIPPED)
	assert_between(float(r[1]), 3.0, 5.0)
	assert_false(g.active())


func test_mashing_one_button_or_pressing_slowly_slips() -> void:
	var g := MechGrapple.new(stats)
	g.start_grapple(&"tail")
	var r: Array = _struggle(g, 0.1, false)
	assert_eq(r[0], MechGrapple.Result.SLIPPED, "the same button twice does not count")
	assert_almost_eq(float(r[1]), stats.grapple_time_limit, DT * 2.0)
	g.start_grapple(&"tail")
	assert_eq(_struggle(g, 0.5, true)[0], MechGrapple.Result.SLIPPED, "too slow")


func test_finisher_locks_charges_then_thrusts_once() -> void:
	var g := MechGrapple.new(stats)
	g.start_finisher()
	assert_eq(g.part, &"core")
	var thrusts: int = 0
	var thrust_at: float = -1.0
	var t: float = 0.0
	var arm_back: float = 0.0
	while g.active() and t < 10.0:
		t += DT
		var r: int = g.update(DT, true, true)
		arm_back = minf(arm_back, g.arm_pose().x)
		if r == MechGrapple.Result.THRUST:
			thrusts += 1
			thrust_at = t
			assert_almost_eq(g.charge(), 1.0, 0.0001)
	assert_eq(thrusts, 1)
	assert_almost_eq(thrust_at, stats.finisher_lock_time + stats.finisher_charge_time, DT * 2.0)
	assert_almost_eq(t, thrust_at + stats.finisher_recover_time, DT * 2.0)
	assert_lt(arm_back, -0.9, "the bunker arm draws back while charging")
