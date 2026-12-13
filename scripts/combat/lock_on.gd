class_name LockOn
extends RefCounted
## Missile lock: builds while held with the target inside the lock cone,
## decays outside it, resets when the target changes or the trigger drops.

enum State { NONE, LOCKING, LOCKED }

var state: int = State.NONE
var progress: float = 0.0
var target_id: StringName = &""


func reset() -> void:
	state = State.NONE
	progress = 0.0
	target_id = &""


## lock_time already includes sensor penalties; enabled false when sensors
## are destroyed or the system is offline.
func update(delta: float, holding: bool, p_target_id: StringName, in_cone: bool, lock_time: float, enabled: bool) -> void:
	if not holding or not enabled or p_target_id == &"":
		reset()
		return
	if p_target_id != target_id:
		target_id = p_target_id
		progress = 0.0
	if in_cone:
		progress = minf(progress + delta / maxf(lock_time, 0.01), 1.0)
	else:
		progress = maxf(progress - 2.0 * delta / maxf(lock_time, 0.01), 0.0)
	if progress >= 1.0:
		state = State.LOCKED
	elif progress > 0.0:
		state = State.LOCKING
	else:
		state = State.NONE


func is_locked() -> bool:
	return state == State.LOCKED
