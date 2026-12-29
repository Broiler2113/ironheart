class_name AttentionManager
extends RefCounted
## Decides how much of the glass HUD is shown (spec v2.6 4): the more happens
## at once (`intensity`, 0..1), the less of what can wait. Bands map to the
## densities a player can also fix: Minimal, Standard, Full Analysis. Widgets
## marked `critical` are not its business, they always show.

enum Band { INTENSE, ACTIVE, CALM }

const PATH: String = "res://data/ui/attention.tres"

var config: AttentionConfig = load(PATH) as AttentionConfig
var intensity: float = 0.0
var density: float = 1.0
var band: Band = Band.CALM
## Per HudWidgetDef.min_density: how far that layer is faded in (0..1).
var layers := PackedFloat32Array([1.0, 1.0, 1.0])

var _in_band: float = INF
var _told: float = 0.0
var _recent: Dictionary[StringName, float] = {}  ## what just happened, fading
var _aim: Vector3 = Vector3.ZERO


## Something short that is remembered a while: &"hurt", &"shots", &"phase", &"hazard".
func note(what: StringName, amount: float = 1.0) -> void:
	_recent[what] = minf(float(_recent.get(what, 0.0)) + amount, 1.0)


## What is going on, each 0..1.
func read(m: Mech, canvas: HudCanvas, delta: float) -> Dictionary[StringName, float]:
	var x: Dictionary[StringName, float] = _recent.duplicate()
	x[&"telegraph"] = float(not canvas.threats.is_empty())
	x[&"lock"] = float(canvas.lock_warning_active)
	var closest: float = INF
	var foes: Array[Node3D] = GameState.enemy_mechs.duplicate()
	foes.append(GameState.monster)
	for f: Variant in foes:  # untyped: it may be gone
		if is_instance_valid(f) and not (f as Node3D).get(&"dead") and not (f as Node3D).get(&"destroyed"):
			closest = minf(closest, m.global_position.distance_to((f as Node3D).global_position))
	x[&"near"] = clampf(inverse_lerp(config.near.y, config.near.x, closest), 0.0, 1.0)
	var aim: Vector3 = m.aim_direction()
	x[&"turning"] = clampf(rad_to_deg(aim.angle_to(_aim)) / maxf(delta, 0.001) / config.fast_turn, 0.0, 1.0) if _aim != Vector3.ZERO else 0.0
	_aim = aim
	x[&"low_sync"] = float(m.sync.ratio < 35.0)
	x[&"emergency"] = float(m.power.pool_mult < 0.7)
	x[&"glass"] = m.cockpit.glass_state.hidden() if m.cockpit else 0.0
	x[&"sight"] = 1.0 - clampf(WeatherManager.lock_range() / 700.0, 0.0, 1.0) if WeatherManager.table else 0.0
	return x


func step(delta: float, x: Dictionary[StringName, float]) -> void:
	var slow: float = config.speeds[clampi(Settings.hud_adapt_speed, 0, 2)]
	for k: StringName in _recent:
		_recent[k] = move_toward(_recent[k], 0.0, delta / config.memory)
	var calm: float = 1.0
	for k: StringName in config.weights:
		calm *= 1.0 - config.weights[k] * clampf(x.get(k, 0.0), 0.0, 1.0)
	var goal: float = 1.0 - calm
	intensity = lerpf(goal, intensity, exp(-delta / ((config.attack if goal > intensity else config.release) * slow)))
	density = clampf(1.0 - intensity - config.glass_cost * float(x.get(&"glass", 0.0)) - config.sight_cost * float(x.get(&"sight", 0.0)), 0.0, 1.0)
	_in_band += delta
	var low: float = config.bands.x + (config.slack if band == Band.INTENSE else 0.0)
	var high: float = config.bands.y + (config.slack if band != Band.CALM else 0.0)
	var next: Band = Band.INTENSE if density < low else (Band.CALM if density > high else Band.ACTIVE)
	if next < band or next > band and _in_band >= config.dwell:  # the glass clears at once
		band = next
		_in_band = 0.0
	for i: int in range(1, layers.size()):
		var on: bool = band >= i
		var turn: int = i - 1 if on else layers.size() - 1 - i  # the deepest goes first and comes last
		if _in_band >= config.stagger * float(turn):
			layers[i] = move_toward(layers[i], float(on), delta / config.fade)
	if absf(intensity - _told) > 0.04 or intensity < 0.01 and _told > 0.0:
		_told = intensity if intensity >= 0.01 else 0.0
		Events.intensity_changed.emit(_told)


## How far a widget is faded in: by the density the player fixed, or by the band.
func shown(w: HudWidgetDef, peek: bool) -> float:
	if Settings.hud_density != Settings.HudDensity.ADAPTIVE:
		return float(Settings.hud_density >= w.min_density)
	return 1.0 if w.critical or peek or Settings.hud_pins.has(w.id) else layers[w.min_density]
