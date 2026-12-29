extends GutTest
## WeatherManager (spec v2 12.3): plans by seed, mid-mission changes, and
## the gameplay modifiers.


func after_each() -> void:
	WeatherManager.set_plan(&"clear", &"summer", &"day")


func test_rain_makes_shock_stronger_and_fire_weaker() -> void:
	WeatherManager.set_plan(&"rain")
	assert_almost_eq(WeatherManager.damage_mult(DamageInfo.Type.SHOCK), 1.3, 0.001, "rain: shock +30%")
	assert_lt(WeatherManager.damage_mult(DamageInfo.Type.FIRE), 1.0)
	assert_eq(WeatherManager.damage_mult(DamageInfo.Type.KINETIC), 1.0)
	var info := DamageInfo.make(100.0, DamageInfo.Type.SHOCK, Vector3.ZERO, Vector3.FORWARD, null)
	assert_almost_eq(Combat.weathered(info).amount, 130.0, 0.01, "every hit goes through it")
	assert_eq(info.amount, 100.0, "the original is left alone")
	WeatherManager.set_plan(&"clear")
	assert_same(Combat.weathered(info), info)


func test_fog_shortens_lock_range() -> void:
	WeatherManager.set_plan(&"fog")
	var fog: float = WeatherManager.lock_range()
	WeatherManager.set_plan(&"clear")
	assert_lt(fog, 250.0)
	assert_gt(WeatherManager.lock_range(), 1000.0)


func test_heat_wave_cuts_dissipation_and_cold_helps() -> void:
	WeatherManager.set_plan(&"heat_wave")
	assert_lt(WeatherManager.heat_dissipation_mult(), 1.0)
	assert_gt(WeatherManager.fire_spread_mult(), 1.0, "and fires spread faster")
	WeatherManager.set_plan(&"blizzard", &"winter")
	assert_gt(WeatherManager.heat_dissipation_mult(), 1.0)
	WeatherManager.set_plan(&"ash")
	assert_lt(WeatherManager.heat_dissipation_mult(), 1.0, "ash clogs the vents")


func test_snow_slows_only_low_weight() -> void:
	WeatherManager.set_plan(&"snow", &"winter")
	var light: float = WeatherManager.move_mult(StatResolver.WeightClass.LIGHT)
	assert_lt(light, 1.0)
	assert_between(WeatherManager.move_mult(StatResolver.WeightClass.MEDIUM), light, 1.0)
	assert_eq(WeatherManager.move_mult(StatResolver.WeightClass.HEAVY), 1.0)


func test_storm_wind_pushes_projectiles() -> void:
	assert_eq(WeatherManager.projectile_push(), Vector3.ZERO)
	WeatherManager.set_plan(&"storm")
	assert_gt(WeatherManager.projectile_push().length(), 1.0)
	assert_gt(WeatherManager.value(&"lightning_interval"), 0.0)


func test_same_seed_same_weather() -> void:
	WeatherManager.fixed = false
	var seen: Dictionary = {}
	var changes: int = 0
	for s: int in 300:
		var a := RandomNumberGenerator.new()
		a.seed = s
		WeatherManager.roll(a)
		var first: Dictionary = WeatherManager.plan()
		var b := RandomNumberGenerator.new()
		b.seed = s
		WeatherManager.roll(b)
		assert_eq(WeatherManager.plan(), first, "seed %d" % s)
		assert_true(WeatherManager.season_def().weathers.has(WeatherManager.weather), "the season allows it")
		seen[WeatherManager.weather] = true
		seen[WeatherManager.season] = true
		seen[WeatherManager.time_of_day] = true
		if WeatherManager.next_weather != &"":
			changes += 1
			assert_ne(WeatherManager.next_weather, WeatherManager.weather)
			assert_between(WeatherManager.change_at, WeatherManager.table.change_window.x, WeatherManager.table.change_window.y)
	for id: StringName in [&"clear", &"rain", &"storm", &"fog", &"snow", &"blizzard", &"heat_wave",
			&"spring", &"summer", &"autumn", &"winter", &"dawn", &"day", &"dusk", &"night"]:
		assert_true(seen.has(id), "%s comes up" % id)
	assert_between(changes, 60, 150, "about a third of missions change weather")


func test_change_warns_then_blends_in() -> void:
	watch_signals(Events)
	WeatherManager.set_plan(&"clear", &"summer", &"day", &"storm", 60.0)
	var warn: float = 60.0 - WeatherManager.table.warning_time
	WeatherManager.update(warn - 1.0)
	assert_signal_not_emitted(Events, "weather_warning")
	WeatherManager.update(2.0)
	assert_signal_emitted_with_parameters(Events, "weather_warning", [&"storm", 29.0])
	assert_string_contains(WeatherManager.forecast(), "turning to storm")
	assert_eq(WeatherManager.rain, 0.0, "not raining before the change")
	WeatherManager.update(29.0 + WeatherManager.table.transition_time * 0.5)
	assert_almost_eq(WeatherManager.blend, 0.5, 0.01)
	assert_almost_eq(WeatherManager.rain, 0.5, 0.01, "half way through the blend")
	assert_eq(WeatherManager.weather, &"clear")
	WeatherManager.update(WeatherManager.table.transition_time)
	assert_eq(WeatherManager.weather, &"storm")
	assert_eq(WeatherManager.next_weather, &"")
	assert_signal_emitted_with_parameters(Events, "weather_changed", [&"storm"])
	assert_eq(WeatherManager.rain, 1.0)


func test_city_lights_die_as_the_fight_goes_on() -> void:
	assert_eq(WeatherManager.lights_left(), 1.0)
	WeatherManager.update(WeatherManager.table.lights_out_time * 2.0)
	assert_almost_eq(WeatherManager.lights_left(), 1.0 - WeatherManager.table.lights_out_share, 0.001)


func test_glass_films() -> void:
	var g := GlassState.new()
	for i: int in 500:
		g.weather(1.0 / 20.0, 0.8, 0.5, 0.01)
	assert_almost_eq(g.wet, 0.8, 0.01, "rain wets the glass")
	assert_gt(g.frost, 0.2, "frost creeps in slowly")
	assert_gt(g.dust, 0.05, "sand scours it")
	g.start_wipe()
	for i: int in 60:
		g.tick(1.0 / 30.0)
	assert_eq(g.wet, 0.0, "the wiper clears water")
	assert_gt(g.dust, 0.0, "a dry one smears the dust")
	assert_gt(g.frost, 0.2, "and leaves the frost")


func test_capture_setup_pins_the_plan() -> void:
	WeatherManager.debug_setup("storm,weather:fog,time:night,season:winter")
	assert_eq([WeatherManager.weather, WeatherManager.time_of_day, WeatherManager.season], [&"fog", &"night", &"winter"])
	var r := RandomNumberGenerator.new()
	WeatherManager.roll(r)
	assert_eq(WeatherManager.weather, &"fog", "a pinned plan is not rolled over")
