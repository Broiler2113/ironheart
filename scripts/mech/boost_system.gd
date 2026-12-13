class_name BoostSystem
extends RefCounted
## Boost dodge: a short burst that costs fuel. Fuel regenerates after a short
## delay when not boosting; slower when mobility systems are damaged.
## Optionally grants invulnerability to the first hit early in the burst.

var fuel: float = 0.0
var fuel_max: float = 0.0
var cost: float = 0.0
var regen: float = 0.0
var regen_delay: float = 0.0
var duration: float = 0.0
var invuln_window: float = 0.0
var invuln_enabled: bool = false

var direction: Vector3 = Vector3.ZERO
var elapsed: float = 0.0
var _active: bool = false
var _delay_left: float = 0.0
var _invuln_used: bool = false


func configure(stats: MechStats) -> void:
	fuel_max = stats.boost_fuel_max
	fuel = fuel_max
	cost = stats.boost_cost
	regen = stats.boost_regen
	regen_delay = stats.boost_regen_delay
	duration = stats.boost_duration
	invuln_window = stats.boost_invuln_window
	invuln_enabled = stats.boost_invuln_enabled


func can_boost() -> bool:
	return not _active and fuel >= cost


func try_start(dir: Vector3) -> bool:
	if not can_boost():
		return false
	fuel -= cost
	direction = dir.normalized()
	elapsed = 0.0
	_active = true
	_invuln_used = false
	return true


func is_active() -> bool:
	return _active


## True while the first hit of this boost would be ignored.
func is_invulnerable() -> bool:
	return invuln_enabled and _active and not _invuln_used and elapsed <= invuln_window


## Call when a hit was ignored thanks to the invulnerability window.
func consume_invulnerability() -> void:
	_invuln_used = true


## regen_mult: 1.0 normally, lower when mobility is damaged or underpowered.
func update(delta: float, regen_mult: float) -> void:
	if _active:
		elapsed += delta
		if elapsed >= duration:
			_active = false
			_delay_left = regen_delay
		return
	if _delay_left > 0.0:
		_delay_left -= delta
		return
	fuel = minf(fuel + regen * regen_mult * delta, fuel_max)
