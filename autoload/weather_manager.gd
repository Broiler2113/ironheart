extends Node
## Weather, season and time of day (spec v2 12.3). `roll()` draws a
## mission's plan from the weather stream: season, time of day, the weather
## it starts in and maybe a change part-way through, warned
## `warning_time` s ahead (Events.weather_warning) and blended over
## `transition_time` s. The gameplay modifiers (damage by type, lock range,
## heat dissipation, fire spread, snow on light mechs) read the blend, as
## does `WeatherView`, which draws it and calls `update()` during the fight.

const TABLE_PATH: String = "res://data/weather/weather_table.tres"

var table: WeatherTable = null
var weather: StringName = &"clear"
var season: StringName = &"summer"
var time_of_day: StringName = &"day"
## The weather a mid-mission change brings (empty: none), when it starts
## (mission seconds) and how far its blend is (0..1).
var next_weather: StringName = &""
var change_at: float = 0.0
var blend: float = 0.0
## Mission seconds so far (update()).
var elapsed: float = 0.0
## A plan set by hand (scenarios, tests, captures): roll() leaves it.
var fixed: bool = false
## Seeds the lightning timing and targets of this plan.
var rng := RandomNumberGenerator.new()
## Wind (m/s on the map's x/z) and ground moisture (0..1): fire spread and
## smoke drift read them.
var wind := Vector2(3.0, 1.0)
var moisture: float = 0.1
## The biome the plan was rolled for (roll()): its seasons and weathers,
## extra moisture and fog. Null is the plain city.
var biome: BiomeDef = null
## Rain drumming on the hull and how stormy it is (both 0..1; thunder rolls
## at storm > 0). AudioManager's ambience follows them.
var rain: float = 0.0
var storm: float = 0.0
var _warned: bool = false
var _wind_dir := Vector2(0.95, 0.32)


func _ready() -> void:
	table = load(TABLE_PATH) as WeatherTable
	_start(&"clear", &"summer", &"day", &"", 0.0, 1)


## Draws a mission's plan from `r` (RunRng.stream(&"weather")); same seed,
## same plan. Does nothing while a fixed plan is set.
func roll(r: RandomNumberGenerator, p_biome: BiomeDef = null) -> void:
	biome = p_biome
	if fixed:
		_refresh()
		return
	var seasons: Dictionary = biome.seasons if biome and not biome.seasons.is_empty() else {}
	var s: SeasonDef = table.seasons[_pick(r, table.seasons.map(func(x: SeasonDef) -> float:
		return float(seasons.get(x.id, 0.0)) if not seasons.is_empty() else x.weight))]
	var t: TimeOfDayDef = table.times[_pick(r, table.times.map(func(x: TimeOfDayDef) -> float: return x.weight))]
	var w: Dictionary = s.weathers.duplicate()
	if biome:
		w.merge(biome.weathers, true)
	var ids: Array = w.keys()
	var first: StringName = ids[_pick(r, w.values())]
	var next: StringName = &""
	var at: float = 0.0
	if r.randf() < table.change_chance:
		var rest: Array = ids.filter(func(id: StringName) -> bool: return id != first)
		next = rest[_pick(r, rest.map(func(id: StringName) -> float: return w[id]))]
		at = r.randf_range(table.change_window.x, table.change_window.y)
	var a: float = r.randf() * TAU
	_wind_dir = Vector2(cos(a), sin(a))
	_start(first, s.id, t.id, next, at, r.randi())


## A plan set by hand; roll() keeps it until `fixed` is cleared.
func set_plan(p_weather: StringName, p_season: StringName = &"summer", p_time: StringName = &"day", p_next: StringName = &"", p_change_at: float = 0.0) -> void:
	fixed = true
	_start(p_weather, p_season, p_time, p_next, p_change_at, 1)


## The plan as data (determinism checks, the debug overlay).
func plan() -> Dictionary:
	return {"weather": weather, "season": season, "time": time_of_day, "next": next_weather, "change_at": change_at,
		"wind": wind, "lightning_seed": rng.seed}


func _start(w: StringName, s: StringName, t: StringName, next: StringName, at: float, p_seed: int) -> void:
	assert(def(w) != null and season_def(s) != null and time_def(t) != null, "unknown weather plan %s %s %s" % [w, s, t])
	weather = w
	season = s
	time_of_day = t
	next_weather = next
	change_at = at
	blend = 0.0
	elapsed = 0.0
	_warned = false
	rng.seed = p_seed
	_refresh()


## Advances the mission clock: warns of a change, blends it in, then makes
## it the weather.
func update(delta: float) -> void:
	elapsed += delta
	if next_weather != &"":
		if not _warned and elapsed >= change_at - table.warning_time:
			_warned = true
			Events.weather_warning.emit(next_weather, maxf(change_at - elapsed, 0.0))
		if elapsed >= change_at:
			blend = minf((elapsed - change_at) / table.transition_time, 1.0)
			if blend >= 1.0:
				weather = next_weather
				next_weather = &""
				blend = 0.0
				Events.weather_changed.emit(weather)
	_refresh()


func _refresh() -> void:
	wind = _wind_dir * value(&"wind")
	moisture = clampf(value(&"moisture") + season_def().moisture_add + (biome.moisture_add if biome else 0.0), 0.0, 1.0)
	rain = value(&"rain")
	storm = value(&"storm")


func def(id: StringName = weather) -> WeatherDef:
	for w: WeatherDef in table.weathers:
		if w.id == id:
			return w
	return null


func season_def(id: StringName = season) -> SeasonDef:
	for s: SeasonDef in table.seasons:
		if s.id == id:
			return s
	return null


func time_def(id: StringName = time_of_day) -> TimeOfDayDef:
	for t: TimeOfDayDef in table.times:
		if t.id == id:
			return t
	return null


## A WeatherDef value, blended toward the next weather during a change.
func value(prop: StringName) -> float:
	var a: float = float(def().get(prop))
	return lerpf(a, float(def(next_weather).get(prop)), blend) if next_weather != &"" and blend > 0.0 else a


## Colour version of value().
func color(prop: StringName) -> Color:
	var a: Color = def().get(prop) as Color
	return a.lerp(def(next_weather).get(prop) as Color, blend) if next_weather != &"" and blend > 0.0 else a


# --- gameplay modifiers -----------------------------------------------------------

## Damage multiplier for a DamageInfo.Type (Combat applies it to every hit).
func damage_mult(type: int) -> float:
	match type:
		DamageInfo.Type.SHOCK:
			return value(&"shock_mult")
		DamageInfo.Type.FIRE:
			return value(&"fire_mult")
	return 1.0


func lock_range() -> float:
	return value(&"lock_range")


func heat_dissipation_mult() -> float:
	return value(&"heat_dissipation_mult")


func fire_spread_mult() -> float:
	return value(&"fire_spread_mult") * season_def().fire_spread_mult


## Snow slows light mechs, medium ones half as much, heavy ones not at all.
func move_mult(weight_class: int) -> float:
	return 1.0 - value(&"snow_slow") * [1.0, 0.5, 0.0][clampi(weight_class, 0, 2)]


## Wind push on projectiles (m/s²).
func projectile_push() -> Vector3:
	return Vector3(wind.x, 0.0, wind.y) * value(&"projectile_drift")


## City lights left (0..1): lit windows die as the fight goes on.
func lights_left() -> float:
	return 1.0 - table.lights_out_share * clampf(elapsed / table.lights_out_time, 0.0, 1.0)


## The briefing line: "dusk, autumn: rain, turning to storm in about 3 min".
func forecast() -> String:
	var s: String = "%s, %s: %s" % [time_of_day, season, def().display_name.to_lower()]
	if next_weather != &"":
		s += ", turning to %s in about %d min" % [def(next_weather).display_name.to_lower(), maxi(roundi((change_at - elapsed) / 60.0), 1)]
	return s


## DebugOverlay --capture-setup hook, read before the scene loads:
## "weather:fog", "time:night", "season:winter" pin the plan.
func debug_setup(setup: String) -> void:
	var w: StringName = weather
	var s: StringName = season
	var t: StringName = time_of_day
	var pinned: bool = false
	for tok: String in setup.split(","):
		var kv: PackedStringArray = tok.split(":")
		if kv.size() == 2 and kv[0] in ["weather", "season", "time"]:
			pinned = true
			match kv[0]:
				"weather":
					w = StringName(kv[1])
				"season":
					s = StringName(kv[1])
				_:
					t = StringName(kv[1])
	if pinned:
		set_plan(w, s, t)


static func _pick(r: RandomNumberGenerator, weights: Array) -> int:
	var total: float = 0.0
	for wt: float in weights:
		total += wt
	var x: float = r.randf() * total
	for i: int in weights.size():
		x -= float(weights[i])
		if x < 0.0:
			return i
	return weights.size() - 1
