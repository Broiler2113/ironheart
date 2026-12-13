extends GutTest
## Missile lock-on and target part selection.

const DT: float = 1.0 / 60.0
var nodes: Array[Node3D] = []


func _cands(alive: Array[bool]) -> Array[Dictionary]:
	var ids: Array[StringName] = [&"head", &"left_arm", &"right_arm", &"core"]
	var positions: Array[Vector3] = [Vector3(0, 0, -100), Vector3(-30, 0, -100), Vector3(30, 0, -100), Vector3(0, -20, -100)]
	var out: Array[Dictionary] = []
	for i: int in ids.size():
		var n := Node3D.new()
		add_child_autofree(n)
		n.position = positions[i]
		out.append({"id": ids[i], "node": n, "alive": alive[i]})
	return out


func test_best_in_cone_picks_closest_to_crosshair() -> void:
	var c: Array[Dictionary] = _cands([true, true, true, true])
	var aim: Vector3 = (Vector3(25, 0, -100)).normalized()
	assert_eq(TargetSelector.best_in_cone(c, Vector3.ZERO, aim, deg_to_rad(14.0)), 2)
	assert_eq(TargetSelector.best_in_cone(c, Vector3.ZERO, Vector3.FORWARD, deg_to_rad(14.0)), 0)
	assert_eq(TargetSelector.best_in_cone(c, Vector3.ZERO, Vector3.BACK, deg_to_rad(14.0)), -1, "nothing behind")


func test_best_in_cone_skips_dead_parts() -> void:
	var c: Array[Dictionary] = _cands([false, true, true, true])
	assert_eq(TargetSelector.best_in_cone(c, Vector3.ZERO, Vector3.FORWARD, deg_to_rad(14.0)), 3)


func test_cycle_wraps_and_skips_dead() -> void:
	var c: Array[Dictionary] = _cands([true, false, true, true])
	assert_eq(TargetSelector.cycle(c, &"head", 1), &"right_arm")
	assert_eq(TargetSelector.cycle(c, &"core", 1), &"head")
	assert_eq(TargetSelector.cycle(c, &"head", -1), &"core")
	assert_eq(TargetSelector.cycle(c, &"", 1), &"head")
	assert_eq(TargetSelector.cycle(_cands([false, false, false, false]), &"head", 1), &"")


func test_lock_takes_lock_time_in_cone() -> void:
	var l := LockOn.new()
	var t: float = 0.0
	while not l.is_locked() and t < 5.0:
		l.update(DT, true, &"head", true, 1.0, true)
		t += DT
	assert_almost_eq(t, 1.0, 2.0 * DT)
	assert_eq(l.state, LockOn.State.LOCKED)


func test_lock_decays_outside_cone_and_resets_on_release() -> void:
	var l := LockOn.new()
	for i: int in 30:
		l.update(DT, true, &"head", true, 1.0, true)
	var mid: float = l.progress
	assert_eq(l.state, LockOn.State.LOCKING)
	for i: int in 6:
		l.update(DT, true, &"head", false, 1.0, true)
	assert_lt(l.progress, mid)
	l.update(DT, false, &"head", true, 1.0, true)
	assert_eq(l.progress, 0.0)
	assert_eq(l.state, LockOn.State.NONE)


func test_target_change_restarts_lock_and_sensors_gate_it() -> void:
	var l := LockOn.new()
	for i: int in 70:
		l.update(DT, true, &"head", true, 1.0, true)
	assert_true(l.is_locked())
	l.update(DT, true, &"core", true, 1.0, true)
	assert_false(l.is_locked())
	assert_lt(l.progress, 0.05)
	l.update(DT, true, &"core", true, 1.0, false)
	assert_eq(l.state, LockOn.State.NONE, "disabled sensors cannot lock")
