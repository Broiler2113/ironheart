extends Scenario
## Spec v2 M13: a mid-mission change is warned over comms, blends in, and
## the new weather takes hold: a storm (rain on the glass, rain particles,
## lightning strikes), then fog at night (thick fog, no lock past its range).

var _lines: PackedStringArray = []
var _strikes: int = 0


func configure_arena(a: Arena) -> void:
	WeatherManager.set_plan(&"clear", &"summer", &"dusk", &"storm", 35.0)
	a.play_intro = false


func run() -> void:
	timeout_sec = 400.0
	arena.monster.ai.frozen = true
	GameState.god_mode = true
	Events.comms.connect(func(text: String, _d: float) -> void: _lines.append(text))
	Events.lightning_strike.connect(func(_p: Vector3) -> void: _strikes += 1)
	var view: WeatherView = arena.weather
	var env: Environment = arena.env_nodes["environment"] as Environment
	await wait(12.0)  # after the opening line and the tactical gap
	check(was_said(&"weather_storm", _lines), "storm warned over comms: %s" % [_lines])
	check(WeatherManager.weather == &"clear" and WeatherManager.rain == 0.0, "still clear before the change")
	await wait(33.0)
	check(WeatherManager.blend > 0.0 and WeatherManager.blend < 1.0, "blending at 45 s (%.2f)" % WeatherManager.blend)
	await wait(12.0)
	check(WeatherManager.weather == &"storm", "storm at 57 s")
	var air: float = env.volumetric_fog_density if env.volumetric_fog_enabled else 0.0  # part of it hangs in the lit air
	check(is_equal_approx(env.fog_density + air * EnvironmentBuilder.AIR / WeatherView.AIR_EVEN, WeatherManager.def().fog_density), "storm fog applied (%.4f)" % env.fog_density)
	check(view._particle_kind == &"rain", "rain falls around the mech")
	await wait(40.0)
	var g: GlassState = arena.mech.cockpit.glass_state
	check(g.wet > 0.5 or g.wipe >= 0.0, "rain on the windshield (%.2f)" % g.wet)
	check(_strikes >= 2 and view.strikes == _strikes, "lightning struck %d times in 40 s of storm" % _strikes)

	WeatherManager.set_plan(&"storm", &"autumn", &"night", &"fog", 5.0)
	await wait(28.0)
	check(was_said(&"weather_fog", _lines), "fog warned")
	check(WeatherManager.weather == &"fog", "fog after the second change")
	check(env.fog_enabled and env.fog_density >= 0.01, "thick fog on every tier (%.4f)" % env.fog_density)
	check(view._particle_kind == &"", "no particles in fog")
	arena.monster.global_position = arena.mech.global_position + Vector3(0.0, 0.0, -WeatherManager.lock_range() - 60.0)
	check(not arena.mech.lock_enabled(), "no lock past the fog's lock range")
	arena.monster.global_position = arena.mech.global_position + Vector3(0.0, 0.0, -WeatherManager.lock_range() + 60.0)
	check(arena.mech.lock_enabled(), "lock inside it")
