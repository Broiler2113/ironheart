extends GutTest
## Heat: accumulation, warning, overheat shutdown and venting.

const DT: float = 1.0 / 60.0
var stats: MechStats
var h: HeatSystem


func before_each() -> void:
	stats = load("res://data/mech/mech_stats.tres") as MechStats
	h = HeatSystem.new()
	h.configure(stats)


func test_warning_below_max() -> void:
	assert_false(h.add(stats.heat_warning - 1.0))
	assert_false(h.is_warning())
	h.add(2.0)
	assert_true(h.is_warning())
	assert_false(h.is_overheated())


func test_reaching_max_overheats_once() -> void:
	assert_true(h.add(stats.heat_max + 50.0), "crossing max triggers overheat")
	assert_true(h.is_overheated())
	assert_eq(h.heat, stats.heat_max, "heat is capped")
	assert_false(h.add(10.0), "no new overheat while shut down")


func test_overheat_lasts_its_duration_then_drops_to_after_level() -> void:
	h.add(stats.heat_max)
	var t: float = 0.0
	var ended: bool = false
	while not ended and t < 10.0:
		ended = h.update(DT, false)
		t += DT
	assert_true(ended)
	assert_almost_eq(t, stats.overheat_duration, 2.0 * DT)
	assert_almost_eq(h.heat, stats.heat_after_overheat, 0.01)
	assert_false(h.is_overheated())


func test_passive_dissipation_and_vent_is_faster() -> void:
	h.add(60.0)
	h.update(1.0, false)
	assert_almost_eq(h.heat, 60.0 - stats.heat_dissipation, 0.01)
	var v := HeatSystem.new()
	v.configure(stats)
	v.add(60.0)
	v.update(1.0, true)
	assert_almost_eq(v.heat, maxf(60.0 - stats.heat_dissipation * stats.vent_dissipation_mult, 0.0), 0.01)
	assert_lt(v.heat, h.heat)


func test_dissipation_mult_scales_cooling() -> void:
	h.dissipation_mult = 0.5
	h.add(50.0)
	h.update(1.0, false)
	assert_almost_eq(h.heat, 50.0 - stats.heat_dissipation * 0.5, 0.01)
	assert_almost_eq(h.fraction(), h.heat / stats.heat_max, 0.0001)
