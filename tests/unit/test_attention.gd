extends GutTest
## Adaptive HUD density (spec v2.6 4.6).

const FIGHT: Dictionary[StringName, float] = {&"hurt": 1.0, &"telegraph": 1.0, &"near": 1.0, &"shots": 1.0}
const WALK: Dictionary[StringName, float] = {&"near": 0.3, &"shots": 0.5}

var _a: AttentionManager


func before_each() -> void:
	_a = AttentionManager.new()
	Settings.hud_density = Settings.HudDensity.ADAPTIVE
	Settings.hud_adapt_speed = 1
	Settings.hud_pins.clear()


func after_all() -> void:
	Settings.hud_density = Settings.HudDensity.ADAPTIVE
	Settings.hud_pins.clear()


func _run(sec: float, x: Dictionary[StringName, float]) -> void:
	for i: int in roundi(sec * 60.0):
		_a.step(1.0 / 60.0, x)


func _shown(id: StringName, peek: bool = false) -> float:
	return _a.shown(HudWidgetRegistry.widget(id), peek)


func test_a_spike_clears_the_glass_fast_and_calm_brings_it_back() -> void:
	_run(5.0, {})
	assert_eq(_a.band, AttentionManager.Band.CALM)
	assert_eq(_shown(&"glass.part_frames"), 1.0)
	_run(1.5, FIGHT)
	assert_eq(_shown(&"glass.part_frames"), 0.0, "the analysis is gone within 1.5 s")
	assert_eq(_shown(&"glass.compass"), 0.0, "and the panels")
	_run(6.0, {})
	assert_eq(_shown(&"glass.compass"), 1.0, "all back within 6 s")
	assert_eq(_shown(&"glass.part_frames"), 1.0)


func test_the_middle_band_keeps_the_panels() -> void:
	_run(8.0, {&"near": 1.0, &"shots": 1.0})
	assert_eq(_a.band, AttentionManager.Band.ACTIVE, "density %.2f" % _a.density)
	assert_eq(_shown(&"glass.compass"), 1.0)
	assert_eq(_shown(&"glass.part_frames"), 0.0)


func test_the_deepest_layer_goes_first_and_comes_last() -> void:
	_run(5.0, {})
	while _a.layers[2] > 0.5:
		_run(1.0 / 60.0, FIGHT)
	assert_gt(_a.layers[1], _a.layers[2])
	_run(3.0, FIGHT)
	while _a.layers[1] < 0.5:
		_run(1.0 / 60.0, {})
	assert_gt(_a.layers[1], _a.layers[2])


func test_the_critical_set_is_never_hidden() -> void:
	for i: int in 21:
		_a.layers = PackedFloat32Array([1.0, 0.05 * i, 0.0])
		for w: HudWidgetDef in HudWidgetRegistry.release_widgets():
			if w.critical:
				assert_eq(_a.shown(w, false), 1.0, String(w.id))
	for id: StringName in [&"glass.reticle", &"glass.lock_warnings", &"glass.danger_zones", &"glass.warning_banners", &"glass.objective_markers",
			&"glass.edge_indicators", &"glass.locked_frame", &"glass.grapple_prompt", &"glass.repair_select"]:
		assert_true(HudWidgetRegistry.widget(id).critical, String(id))


func test_noise_does_not_make_it_flicker() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var changes: int = 0
	var last: int = _a.band
	for i: int in 60 * 60:
		var x: Dictionary[StringName, float] = {&"near": rng.randf(), &"shots": rng.randf(), &"telegraph": float(rng.randf() < 0.3)}
		_a.step(1.0 / 60.0, x)
		changes += int(_a.band != last)
		last = _a.band
	assert_lt(changes, 8, "band changes in a minute of noise")


func test_fixed_modes_peek_and_pins() -> void:
	_run(6.0, FIGHT)
	assert_eq(_shown(&"glass.part_frames", true), 1.0, "a peek shows all")
	Settings.hud_pins.append(&"glass.compass")
	assert_eq(_shown(&"glass.compass"), 1.0, "a pinned widget stays")
	assert_eq(_shown(&"glass.speed"), 0.0)
	Settings.hud_density = Settings.HudDensity.FULL_ANALYSIS
	assert_eq(_shown(&"glass.part_frames"), 1.0, "a fixed density does not adapt")
	Settings.hud_density = Settings.HudDensity.MINIMAL
	assert_eq(_shown(&"glass.compass"), 0.0)
	assert_eq(_shown(&"glass.reticle"), 1.0)


func test_the_speed_setting_and_a_covered_window() -> void:
	_run(0.4, FIGHT)
	var normal: float = _a.intensity
	_a = AttentionManager.new()
	Settings.hud_adapt_speed = 0
	_run(0.4, FIGHT)
	assert_lt(_a.intensity, normal, "slowly")
	Settings.hud_adapt_speed = 1
	_run(8.0, WALK)
	var clear: float = _a.density
	var covered: Dictionary[StringName, float] = WALK.duplicate()
	covered[&"glass"] = 0.6
	_run(8.0, covered)
	assert_lt(_a.density, clear, "less is drawn behind a covered window")


func test_it_costs_little() -> void:
	var t0: int = Time.get_ticks_usec()
	_run(10.0, FIGHT)
	assert_lt((Time.get_ticks_usec() - t0) / 1000.0 / 600.0, 0.1, "ms a frame")
