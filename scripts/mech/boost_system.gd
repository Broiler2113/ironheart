class_name BoostSystem
extends RefCounted
## Boost dash (spec v2 7.1): a short burst that spends one charge. Spent
## charges come back one at a time, `recharge_time` seconds each (slower
## when the legs are damaged or mobility is underpowered). The first hit
## early in a dash can be ignored (i-frames).

var charges: int = 0
var max_charges: int = 0
var recharge_time: float = 0.0
## Progress of the charge being rebuilt, 0..1.
var recharge: float = 0.0
var duration: float = 0.0
var invuln_window: float = 0.0
var invuln_enabled: bool = false

var direction: Vector3 = Vector3.ZERO
var elapsed: float = 0.0
var _active: bool = false
var _invuln_used: bool = false


func configure(stats: MechStats) -> void:
	max_charges = stats.boost_charges
	charges = max_charges
	recharge_time = stats.boost_recharge
	duration = stats.boost_duration
	invuln_window = stats.boost_invuln_window
	invuln_enabled = stats.boost_invuln_enabled


func can_boost() -> bool:
	return not _active and charges > 0


func try_start(dir: Vector3) -> bool:
	if not can_boost():
		return false
	charges -= 1
	direction = dir.normalized()
	elapsed = 0.0
	_active = true
	_invuln_used = false
	return true


func stop() -> void:
	_active = false


func is_active() -> bool:
	return _active


## Charges including the share of the one rebuilding (0..max_charges), for
## gauges.
func level() -> float:
	return float(charges) + (recharge if charges < max_charges else 0.0)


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
		_active = elapsed < duration
	if charges >= max_charges:
		recharge = 0.0
		return
	recharge += delta * regen_mult / recharge_time
	if recharge >= 1.0:
		recharge -= 1.0
		charges += 1
