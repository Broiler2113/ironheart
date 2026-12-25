class_name MechGrapple
extends RefCounted
## Grapple and finisher timing, pure logic (spec 8.5). A grapple on a
## downed monster's limb, jaw or leg is a struggle: alternate the melee and
## bunker buttons; each alternation adds grapple_gain, progress decays, and
## it must fill before grapple_time_limit or the grip slips. The finisher
## runs by itself once started: the torso locks on, the bunker charges,
## the thrust lands, then a short recovery.

enum State { NONE, GRAPPLE, FINISHER }
enum Result { NONE, PULL, RIPPED, SLIPPED, THRUST, DONE }

const MELEE: int = 1
const BUNKER: int = 2

## The fist sinks in this long before the blow goes off (s), and comes back
## to the guard over the recovery's last part.
const SINKS: float = 0.2
const RETURNS: float = 0.5

var stats: MechStats = null
var state: int = State.NONE
var part: StringName = &""
var progress: float = 0.0
var time: float = 0.0

var _last: int = 0  ## button of the last counted press
var _yank: Array[float] = [0.0, 0.0]  ## per arm, 1 right after a pull
var _thrust_done: bool = false


func _init(s: MechStats) -> void:
	stats = s


func active() -> bool:
	return state != State.NONE


## The grapple starts with the melee press that opened it.
func start_grapple(id: StringName) -> void:
	state = State.GRAPPLE
	part = id
	progress = 0.0
	time = 0.0
	_last = MELEE


func start_finisher() -> void:
	state = State.FINISHER
	part = &"core"
	time = 0.0
	_thrust_done = false


func cancel() -> void:
	state = State.NONE


## Finisher stages for the HUD: 0..1 through the lock, then the charge.
func lock_progress() -> float:
	return clampf(time / stats.finisher_lock_time, 0.0, 1.0)


func charge() -> float:
	return clampf((time - stats.finisher_lock_time) / stats.finisher_charge_time, 0.0, 1.0)


func thrust_time() -> float:
	return stats.finisher_lock_time + stats.finisher_charge_time


## Seconds left before the grip slips.
func time_left() -> float:
	return maxf(stats.grapple_time_limit - time, 0.0)


## melee / bunker: that button went down this frame.
func update(delta: float, melee: bool, bunker: bool) -> int:
	time += delta
	for i: int in 2:
		_yank[i] = maxf(_yank[i] - delta * 6.0, 0.0)
	match state:
		State.GRAPPLE:
			var pressed: int = MELEE if melee else (BUNKER if bunker else 0)
			var pulled: bool = pressed != 0 and pressed != _last
			if pulled:
				_last = pressed
				progress += stats.grapple_gain
				_yank[pressed - 1] = 1.0
			progress = maxf(progress - stats.grapple_decay * delta, 0.0)
			if progress >= 1.0:
				state = State.NONE
				return Result.RIPPED
			if time >= stats.grapple_time_limit:
				state = State.NONE
				return Result.SLIPPED
			return Result.PULL if pulled else Result.NONE
		State.FINISHER:
			if not _thrust_done and time >= thrust_time():
				_thrust_done = true
				return Result.THRUST
			if time >= thrust_time() + stats.finisher_recover_time:
				state = State.NONE
				return Result.DONE
	return Result.NONE


## Arm pose (MechBody.pose_arms: left extension, right extension, spike).
## Grappling: both arms out, each jerking back on its pull. Finisher: the
## left arm draws back through the charge, sinks in, then drives the spike.
func arm_pose() -> Vector3:
	if state == State.GRAPPLE:
		return Vector3(0.85 - 0.6 * _yank[0], 0.85 - 0.6 * _yank[1], 0.0)
	if state == State.FINISHER:
		if _thrust_done:
			return Vector3(1.0, 0.4, 1.0) * clampf((thrust_time() + stats.finisher_recover_time - time) / RETURNS, 0.0, 1.0)
		var c: float = clampf((time - stats.finisher_lock_time) / (stats.finisher_charge_time - SINKS), 0.0, 1.0)
		var out: float = clampf((time - thrust_time() + SINKS) / 0.08, 0.0, 1.0)
		return Vector3(lerpf(-0.3 * lock_progress() - 0.7 * c, 1.0, out), 0.4 * lock_progress(), -c)
	return Vector3.ZERO
