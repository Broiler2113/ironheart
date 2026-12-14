class_name Overdrive
extends RefCounted
## Overdrive (spec v2 7.5): `duration` s of faster movement, fire rate and
## heat dissipation, then a meltdown: update() reports the end so the mech
## adds the heat spike (enough to force the overheat shutdown on a hot
## mech), and dissipation stays slow for meltdown_time. Usable again after
## the cooldown.

enum State { READY, ACTIVE, MELTDOWN, COOLDOWN }

var state: int = State.READY
var left: float = 0.0  ## seconds left in the current state
var duration: float = 0.0
var speed: float = 1.0
var fire_rate: float = 1.0
var dissipation: float = 1.0
var meltdown_time: float = 0.0
var meltdown_dissipation: float = 1.0
var cooldown: float = 0.0


func configure(stats: MechStats) -> void:
	duration = stats.overdrive_duration
	speed = stats.overdrive_speed_mult
	fire_rate = stats.overdrive_fire_rate_mult
	dissipation = stats.overdrive_dissipation_mult
	meltdown_time = stats.meltdown_duration
	meltdown_dissipation = stats.meltdown_dissipation_mult
	cooldown = stats.overdrive_cooldown


func try_start() -> bool:
	if state != State.READY:
		return false
	state = State.ACTIVE
	left = duration
	return true


## Returns true on the frame the overdrive runs out (the meltdown starts).
func update(delta: float) -> bool:
	if state == State.READY:
		return false
	left -= delta
	if left > 0.0:
		return false
	match state:
		State.ACTIVE:
			state = State.MELTDOWN
			left += meltdown_time
			return true
		State.MELTDOWN:
			state = State.COOLDOWN
			left += cooldown
		State.COOLDOWN:
			state = State.READY
			left = 0.0
	return false


func active() -> bool:
	return state == State.ACTIVE


func speed_mult() -> float:
	return speed if state == State.ACTIVE else 1.0


func fire_rate_mult() -> float:
	return fire_rate if state == State.ACTIVE else 1.0


func dissipation_mult() -> float:
	match state:
		State.ACTIVE:
			return dissipation
		State.MELTDOWN:
			return meltdown_dissipation
	return 1.0


## HUD gauge: time left while active, recharge progress otherwise (1 = ready).
func gauge() -> float:
	match state:
		State.ACTIVE:
			return left / maxf(duration, 0.01)
		State.MELTDOWN:
			return 0.0
		State.COOLDOWN:
			return 1.0 - left / maxf(cooldown, 0.01)
	return 1.0


func reset() -> void:
	state = State.READY
	left = 0.0
