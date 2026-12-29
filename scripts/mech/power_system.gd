class_name PowerSystem
extends RefCounted
## Reactor power split between Weapons (x), Shield (y) and Mobility (z).
## Presets transition smoothly; reactor damage shrinks the pool; a loadout
## drawing more than the reactor makes (StatResolver) lowers `supply`, which
## scales every system. mult(system) is 1.0 at a balanced split with an
## intact reactor and enough supply.

enum Preset { WEAPONS, SHIELD, MOBILITY, BALANCED }
enum System { WEAPONS, SHIELD, MOBILITY }

const BALANCED_SHARE: float = 1.0 / 3.0
const MIN_SHARE: float = 0.05

var allocation: Vector3 = Vector3.ONE / 3.0
var target: Vector3 = Vector3.ONE / 3.0
var preset: int = Preset.BALANCED
var pool_mult: float = 1.0
var supply: float = 1.0
var drain: float = 0.0  ## the share the cabin takes (the glass heating)
var transition_time: float = 0.6
var fine_step: float = 0.1
var presets: Array[Vector3] = []

var _from: Vector3 = Vector3.ONE / 3.0
var _t: float = 1.0


func configure(stats: MechStats) -> void:
	presets = [stats.preset_weapons, stats.preset_shield, stats.preset_mobility, stats.preset_balanced]
	transition_time = stats.preset_transition_time
	fine_step = stats.fine_step
	allocation = _normalized(stats.preset_balanced)
	target = allocation
	_from = allocation


func select(p: int) -> void:
	preset = p
	_start(_normalized(presets[p]))


## Moves fine_step of power into `system` from the other two.
func nudge(system: int) -> void:
	var t: Vector3 = target
	var others: Array[int] = []
	for i: int in 3:
		if i != system:
			others.append(i)
	var available: float = maxf(t[others[0]] - MIN_SHARE, 0.0) + maxf(t[others[1]] - MIN_SHARE, 0.0)
	var step: float = minf(fine_step, available)
	if step <= 0.0:
		return
	for i: int in others:
		t[i] -= step * maxf(t[i] - MIN_SHARE, 0.0) / available
	t[system] += step
	preset = -1
	_start(_normalized(t))


func update(delta: float) -> void:
	if _t >= 1.0:
		return
	_t = minf(_t + delta / maxf(transition_time, 0.001), 1.0)
	allocation = _from.lerp(target, smoothstep(0.0, 1.0, _t))


func transitioning() -> bool:
	return _t < 1.0


func mult(system: int) -> float:
	return (0.5 + 0.5 * allocation[system] * pool_mult / BALANCED_SHARE) * supply * (1.0 - drain)


func _start(t: Vector3) -> void:
	_from = allocation
	target = t
	_t = 0.0


static func _normalized(v: Vector3) -> Vector3:
	var s: float = v.x + v.y + v.z
	return v / s if s > 0.0 else Vector3.ONE / 3.0
