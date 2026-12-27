extends GutTest
## Arm melee: melee presses throw punches that alternate fists and chain
## into a heavier closer, the bunker button drives the pile bunker, lost arms
## and cooldowns gate the moves, and the arm and stake animation values
## follow the phases. Last, the body rig really moves the fist and the stake.

const DT: float = 1.0 / 60.0

var punch: WeaponStats
var bunker: WeaponStats


func before_each() -> void:
	punch = load("res://data/mech/weapon_stats_punch.tres") as WeaponStats
	bunker = load("res://data/mech/weapon_stats_melee.tres") as WeaponStats


func _melee() -> MechMelee:
	return MechMelee.new(punch, bunker)


## Steps `seconds` without presses; returns the moves that hit.
func _run(m: MechMelee, seconds: float, left_ok: bool = true, right_ok: bool = true) -> Array[int]:
	var hits: Array[int] = []
	for i: int in int(ceilf(seconds / DT)):
		var h: int = m.update(DT, false, false, left_ok, right_ok)
		if h != MechMelee.Move.NONE:
			hits.append(h)
	return hits


func _tap(m: MechMelee, left_ok: bool = true, right_ok: bool = true) -> int:
	return m.update(DT, true, false, left_ok, right_ok)


func _bunker(m: MechMelee, left_ok: bool = true, right_ok: bool = true) -> int:
	return m.update(DT, false, true, left_ok, right_ok)


## Taps again on the frame after every punch lands; returns the punching
## arm and whether it was the heavy closer, per punch.
func _chain(m: MechMelee, left_ok: bool, right_ok: bool) -> Array[Vector2i]:
	_tap(m, left_ok, right_ok)
	var out: Array[Vector2i] = []
	var tap_next: bool = false
	for i: int in 240:
		var h: int = m.update(DT, tap_next, false, left_ok, right_ok)
		tap_next = false
		if h == MechMelee.Move.PUNCH:
			out.append(Vector2i(m.side, int(m.heavy())))
			tap_next = true
	return out


func test_punch_data_is_sane() -> void:
	assert_gt(punch.windup, 0.0)
	assert_gt(punch.active, 0.0)
	assert_gt(punch.recovery, 0.0)
	assert_gte(punch.combo_hits, 2)
	assert_gt(punch.combo_finisher_mult, 1.0)
	assert_gt(bunker.damage, punch.damage * punch.combo_finisher_mult, "the bunker outhits any punch")


func test_tap_throws_one_punch_with_the_left_fist() -> void:
	var m := _melee()
	_tap(m)
	assert_eq(m.move, MechMelee.Move.PUNCH)
	assert_eq(m.side, MechMelee.LEFT)
	assert_true(m.busy(MechMelee.LEFT) and not m.busy(MechMelee.RIGHT))
	var hits: Array[int] = _run(m, punch.windup + DT)
	assert_eq(hits, [MechMelee.Move.PUNCH] as Array[int], "one hit at the end of the windup")
	assert_eq(m.side, MechMelee.LEFT)
	assert_eq(m.phase, MechMelee.Phase.ACTIVE)
	assert_almost_eq(m.damage_mult(), 1.0, 0.001)
	_run(m, punch.active + punch.recovery + 2.0 * DT)
	assert_eq(m.move, MechMelee.Move.NONE)
	assert_eq(m.phase, MechMelee.Phase.IDLE)


func test_taps_alternate_fists_and_chain_into_a_heavy_closer() -> void:
	var l: int = MechMelee.LEFT
	var r: int = MechMelee.RIGHT
	assert_eq(_chain(_melee(), true, true), [Vector2i(l, 0), Vector2i(r, 0), Vector2i(l, 1)] as Array[Vector2i],
		"left, right, then a heavy left; the 4th tap falls in the chain cooldown")


func test_buffered_tap_cuts_recovery_short() -> void:
	var m := _melee()
	_tap(m)
	var hit_frames: Array[int] = []
	for i: int in 120:
		var h: int = m.update(DT, i == 2, false, true, true)
		if h == MechMelee.Move.PUNCH:
			hit_frames.append(i)
	assert_eq(hit_frames.size(), 2)
	var gap: float = float(hit_frames[1] - hit_frames[0]) * DT
	assert_lt(gap, punch.windup + punch.active + punch.recovery, "the second punch doesn't wait out the recovery (%.2f s)" % gap)
	assert_almost_eq(gap, punch.windup + punch.active, 3.0 * DT)


func test_previous_fist_eases_back_while_the_other_winds_up() -> void:
	var m := _melee()
	_tap(m)
	_run(m, punch.windup + DT)
	_tap(m)
	_run(m, punch.active)
	assert_eq(m.side, MechMelee.RIGHT, "the right fist is winding up")
	var ext: float = m.arm_ext(MechMelee.LEFT)
	assert_gt(ext, 0.0, "the left fist hasn't snapped back")
	_run(m, punch.recovery * 0.5)
	assert_lt(m.arm_ext(MechMelee.LEFT), ext, "and keeps easing back")
	_run(m, punch.recovery)
	assert_eq(m.arm_ext(MechMelee.LEFT), 0.0)


func test_chain_restarts_after_the_window() -> void:
	var m := _melee()
	_tap(m)
	_run(m, punch.windup + punch.active + punch.recovery + punch.combo_window + 0.1)
	_tap(m)
	assert_eq(m.combo, 1)
	assert_eq(m.side, MechMelee.LEFT, "a fresh chain opens with the left jab")


func test_bunker_button_drives_the_bunker() -> void:
	var m := _melee()
	_bunker(m)
	assert_eq(m.move, MechMelee.Move.BUNKER)
	assert_eq(m.side, MechMelee.LEFT)
	var hits: Array[int] = _run(m, bunker.windup + DT)
	assert_eq(hits, [MechMelee.Move.BUNKER] as Array[int])
	assert_false(m.bunker_ready())
	_run(m, bunker.active + bunker.recovery + DT)
	assert_eq(m.move, MechMelee.Move.NONE)
	assert_false(m.bunker_ready(), "cooling down")
	_bunker(m)
	assert_eq(_run(m, 0.5), [] as Array[int], "a press during the cooldown is dropped")
	_run(m, bunker.cooldown)
	assert_true(m.bunker_ready())
	assert_eq(_chain(_melee(), true, true).size(), 3, "the melee button alone never fires the bunker")


func test_bunker_waits_for_a_punch_to_finish() -> void:
	var m := _melee()
	_tap(m)
	_bunker(m)
	assert_eq(m.move, MechMelee.Move.PUNCH, "the punch carries on")
	var hits: Array[int] = _run(m, 1.5)
	assert_eq(hits, [MechMelee.Move.PUNCH, MechMelee.Move.BUNKER] as Array[int])


func test_lost_arms() -> void:
	var l: int = MechMelee.LEFT
	var r: int = MechMelee.RIGHT
	assert_eq(_chain(_melee(), true, false), [Vector2i(l, 0), Vector2i(l, 0), Vector2i(l, 1)] as Array[Vector2i],
		"no right arm: the left fist throws the whole chain")
	assert_eq(_chain(_melee(), false, true), [Vector2i(r, 0), Vector2i(r, 0), Vector2i(r, 1)] as Array[Vector2i],
		"no left arm: the right fist throws it")
	var m := _melee()
	_bunker(m, false, true)
	assert_eq(_run(m, 1.0, false, true), [] as Array[int], "no left arm, no bunker")
	m = _melee()
	_tap(m, false, false)
	assert_eq(m.move, MechMelee.Move.NONE, "no arms, no melee")


func test_arm_and_stake_animation() -> void:
	var m := _melee()
	_bunker(m)
	_run(m, bunker.windup * 0.5)
	assert_lt(m.arm_ext(MechMelee.LEFT), 0.0, "drawn back in the windup")
	assert_lt(m.spike_out(), 0.0, "stake loaded back")
	assert_eq(m.arm_ext(MechMelee.RIGHT), 0.0)
	_run(m, bunker.windup * 0.5 + DT)
	assert_eq(m.phase, MechMelee.Phase.ACTIVE)
	assert_eq(m.arm_ext(MechMelee.LEFT), 1.0, "fully extended on the hit")
	assert_eq(m.spike_out(), 1.0, "stake driven out")
	_run(m, bunker.active + bunker.recovery + DT)
	assert_eq(m.arm_ext(MechMelee.LEFT), 0.0)
	assert_eq(m.spike_out(), 0.0)


func test_body_rig_moves_the_fist_and_stake() -> void:
	var body := MechBody.new()
	add_child_autofree(body)
	body.build()
	var plasma := load("res://data/mech/weapon_stats_plasma.tres") as WeaponStats
	var left_spike: Node3D = body.mount_weapon(MechMelee.LEFT, plasma).spike
	var right_spike: Node3D = body.mount_weapon(MechMelee.RIGHT, plasma).spike
	var guard: Vector3 = body.to_local(body.fist(MechMelee.RIGHT).global_position)
	body.pose_arms(0.0, 1.0, 1.0)
	var thrown: Vector3 = body.to_local(body.fist(MechMelee.RIGHT).global_position)
	assert_lt(thrown.z, guard.z - 3.0, "the punch reaches forward (%.1f -> %.1f)" % [guard.z, thrown.z])
	assert_lt(thrown.x, guard.x - 3.0, "and swings inward toward the aim line (%.1f -> %.1f)" % [guard.x, thrown.x])
	assert_lt(left_spike.position.z, MechBody.SPIKE_REST_Z - 5.0, "the stake drives out")
	assert_eq(right_spike.position.z, MechBody.SPIKE_REST_Z, "only on the bunker's arm")
	body.pose_arms(0.0, 0.0, 1.0, MechMelee.RIGHT)
	assert_lt(right_spike.position.z, MechBody.SPIKE_REST_Z - 5.0, "a bunker on the right arm drives the right stake")
	body.pose_arms(0.0, 0.0, 0.0)
	assert_almost_eq(body.to_local(body.fist(MechMelee.RIGHT).global_position), guard, Vector3.ONE * 0.01, "back to guard")


func test_recoil_drives_the_gun_straight_back() -> void:
	var body := MechBody.new()
	add_child_autofree(body)
	body.build()
	var muzzle: Marker3D = body.mount_weapon(MechMelee.RIGHT, load("res://data/mech/weapon_stats_siege_cannon.tres") as WeaponStats).muzzle
	var rest: Transform3D = muzzle.global_transform
	body.kick_arm_recoil(MechMelee.RIGHT, 2.0)
	body.pose_arms(0.0, 0.0, 0.0)
	var moved: Vector3 = (muzzle.global_position - rest.origin) * rest.basis
	assert_gt(moved.z, 1.5, "a big gun slides back along its barrel (%.1f m)" % moved.z)
	assert_lt(Vector2(moved.x, moved.y).length(), 0.05, "and neither up nor aside")
	assert_almost_eq(muzzle.global_basis.z, rest.basis.z, Vector3.ONE * 0.001, "the barrel does not tip")


func test_bunker_on_the_right_arm() -> void:
	var m := _melee()
	m.bunker_arm = MechMelee.RIGHT
	m.update(DT, false, true, true, true)
	assert_eq(m.move, MechMelee.Move.BUNKER)
	assert_eq(m.side, MechMelee.RIGHT, "the stake drives from the arm that carries it")
	assert_true(m.busy(MechMelee.RIGHT) and not m.busy(MechMelee.LEFT))
	var m2 := _melee()
	m2.bunker_arm = MechMelee.RIGHT
	m2.update(DT, false, true, true, false)
	assert_eq(m2.move, MechMelee.Move.NONE, "not with that arm gone")
