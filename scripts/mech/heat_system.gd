class_name HeatSystem
extends RefCounted
## Weapon heat. Dissipates passively (faster while venting). Reaching max
## forces an overheat shutdown during which heat bleeds down to a set level.

var heat: float = 0.0
var max_heat: float = 0.0
var dissipation: float = 0.0
var vent_mult: float = 0.0
var warning_level: float = 0.0
var overheat_duration: float = 0.0
var heat_after: float = 0.0
var dissipation_mult: float = 1.0  ## reactor damage and difficulty
var overheat_left: float = 0.0


func configure(stats: MechStats) -> void:
	max_heat = stats.heat_max
	dissipation = stats.heat_dissipation
	vent_mult = stats.vent_dissipation_mult
	warning_level = stats.heat_warning
	overheat_duration = stats.overheat_duration
	heat_after = stats.heat_after_overheat


## Returns true if this addition triggered an overheat.
func add(amount: float) -> bool:
	if is_overheated():
		return false
	heat += amount
	if heat >= max_heat:
		heat = max_heat
		overheat_left = overheat_duration
		return true
	return false


## Returns true on the frame the overheat shutdown ends.
func update(delta: float, venting: bool) -> bool:
	if is_overheated():
		overheat_left -= delta
		heat = lerpf(heat_after, max_heat, clampf(overheat_left / overheat_duration, 0.0, 1.0))
		if overheat_left <= 0.0:
			overheat_left = 0.0
			heat = heat_after
			return true
		return false
	var rate: float = dissipation * dissipation_mult * (vent_mult if venting else 1.0)
	heat = maxf(heat - rate * delta, 0.0)
	return false


func is_overheated() -> bool:
	return overheat_left > 0.0


func is_warning() -> bool:
	return heat >= warning_level


func fraction() -> float:
	return heat / max_heat if max_heat > 0.0 else 0.0
