extends GutTest
## Monster AI logic (MonsterBrain): state transitions, phase thresholds,
## cooldowns, attack selection (never an unavailable attack), variety memory
## and the pressure meter.

const S := MonsterBrain.State
const DT: float = 1.0 / 60.0

var stats: MonsterStats


func before_each() -> void:
	stats = load("res://data/monster/monster_stats.tres") as MonsterStats


## A brain whose moveset is limited to `ids` (all attacks when empty).
func _brain(ids: Array[StringName] = []) -> MonsterBrain:
	var s: MonsterStats = stats
	if not ids.is_empty():
		s = stats.duplicate() as MonsterStats
		var list: Array[AttackStats] = []
		for a: AttackStats in stats.attacks:
			if ids.has(a.id):
				list.append(a)
		s.attacks = list
	var b := MonsterBrain.new()
	b.configure(s)
	b.rng.seed = 7
	return b


func _sense(distance: float, conditions: Dictionary = {}) -> MonsterBrain.Sense:
	var s := MonsterBrain.Sense.new()
	s.distance = distance
	s.band = MonsterBrain.band_for(distance, stats.band_close, stats.band_mid)
	s.conditions = {&"arm": true, &"arm_lost": false, &"tail": true, &"jaw": true, &"jaw_broken": false, &"core_open": false}
	s.conditions.merge(conditions, true)
	return s


## Steps the brain and returns the states it entered, in order.
func _trace(b: MonsterBrain, s: MonsterBrain.Sense, seconds: float) -> Array[int]:
	var out: Array[int] = []
	var seen: int = b.transitions
	for i: int in int(seconds / DT):
		b.update(DT, s)
		if b.transitions != seen:
			seen = b.transitions
			out.append(b.state)
	return out


## Steps until the brain is in `state` (or 30 s pass).
func _until(b: MonsterBrain, s: MonsterBrain.Sense, state: int) -> void:
	for i: int in int(30.0 / DT):
		if b.state == state:
			return
		b.update(DT, s)


## Steps until the state changes; returns the seconds spent in it.
func _time_in_state(b: MonsterBrain, s: MonsterBrain.Sense) -> float:
	var seen: int = b.transitions
	var t: float = 0.0
	while b.transitions == seen and t < 30.0:
		b.update(DT, s)
		t += DT
	return t


func _attack(id: StringName) -> AttackStats:
	for a: AttackStats in stats.attacks:
		if a.id == id:
			return a
	return null


func test_moveset_resource_lists_every_attack() -> void:
	var ids: Array[StringName] = []
	for a: AttackStats in stats.attacks:
		ids.append(a.id)
		assert_gt(a.windup, 0.0, "%s telegraphs" % a.id)
		assert_true(a.min_phase >= 1 and a.max_phase <= 4 and a.min_phase <= a.max_phase, "%s phases" % a.id)
		assert_ne(a.bands, 0, "%s has a range band" % a.id)
	for id: StringName in [&"claw_swipe", &"tail_sweep", &"stomp", &"acid_spit", &"charge", &"roar", &"grab",
			&"wounded_rage", &"thrash", &"core_beam"]:
		assert_has(ids, id)


func test_phase_thresholds() -> void:
	var t: PackedFloat32Array = stats.phase_thresholds
	assert_eq(t, PackedFloat32Array([0.7, 0.35, 0.1]), "spec 8.6 bands")
	assert_eq(MonsterBrain.phase_for_health(1.0, t), 1)
	for i: int in t.size():
		assert_eq(MonsterBrain.phase_for_health(t[i], t), i + 1, "exactly at %.2f is still phase %d" % [t[i], i + 1])
		assert_eq(MonsterBrain.phase_for_health(t[i] - 0.001, t), i + 2, "below %.2f is phase %d" % [t[i], i + 2])
	assert_eq(MonsterBrain.phase_for_health(0.0, t), 4)


func test_distance_bands() -> void:
	assert_eq(MonsterBrain.band_for(stats.band_close - 1.0, stats.band_close, stats.band_mid), AttackStats.Band.CLOSE)
	assert_eq(MonsterBrain.band_for(stats.band_close + 1.0, stats.band_close, stats.band_mid), AttackStats.Band.MID)
	assert_eq(MonsterBrain.band_for(stats.band_mid + 1.0, stats.band_close, stats.band_mid), AttackStats.Band.FAR)


func test_attack_cycle_state_transitions() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	b.update(1.0, s)
	assert_eq(b.state, S.IDLE, "idle until the fight starts")
	b.start()
	assert_eq(b.state, S.ROAR_INTRO)
	var states: Array[int] = _trace(b, s, stats.intro_time + 12.0)
	assert_eq(states.slice(0, 6), [S.REPOSITION, S.TELEGRAPH, S.ATTACK, S.RECOVER, S.REPOSITION, S.TELEGRAPH] as Array[int])


func test_state_durations_follow_the_attack_data() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	b.start()
	_until(b, s, S.TELEGRAPH)
	var claw: AttackStats = _attack(&"claw_swipe")
	assert_almost_eq(b.windup_time(), claw.windup, 0.001)
	assert_almost_eq(_time_in_state(b, s), claw.windup, 0.03, "windup")
	assert_eq(b.state, S.ATTACK)
	assert_almost_eq(_time_in_state(b, s), claw.active, 0.03, "active window")
	assert_eq(b.state, S.RECOVER)
	assert_almost_eq(_time_in_state(b, s), claw.recovery, 0.03, "recovery")
	assert_eq(b.state, S.REPOSITION)
	assert_almost_eq(b.gap, stats.attack_interval[0], 0.03, "pause before the next attack")


func test_combo_retelegraphs_each_hit_with_a_shorter_windup() -> void:
	var b := _brain([&"claw_swipe"])
	b.phase = 3
	var s := _sense(30.0)
	b.start()
	var states: Array[int] = _trace(b, s, stats.intro_time + 9.0)
	assert_eq(states.slice(0, 8), [S.REPOSITION, S.TELEGRAPH, S.ATTACK, S.TELEGRAPH, S.ATTACK, S.TELEGRAPH, S.ATTACK, S.RECOVER] as Array[int],
		"three-hit combo in phase 3")
	var b1 := _brain([&"claw_swipe"])
	b1.phase = 3
	b1.current = _attack(&"claw_swipe")
	var first: float = b1.windup_time()
	b1.in_combo = true
	assert_lt(b1.windup_time(), first, "follow-up hits wind up faster")


func test_single_hit_before_the_combo_phase() -> void:
	var b := _brain([&"claw_swipe"])
	b.start()
	var states: Array[int] = _trace(b, _sense(30.0), stats.intro_time + 4.0)
	assert_eq(states.slice(0, 4), [S.REPOSITION, S.TELEGRAPH, S.ATTACK, S.RECOVER] as Array[int])


func test_stagger_interrupts_an_attack_and_resumes_after() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.2)
	assert_eq(b.state, S.TELEGRAPH)
	var claw: AttackStats = _attack(&"claw_swipe")
	var used_w: float = b.weight(claw, s)
	s.staggered = true
	b.update(DT, s)
	assert_eq(b.state, S.STAGGERED, "stagger cancels the windup")
	assert_true(b.is_available(claw, s), "an interrupted windup refunds the cooldown")
	assert_false(b.recent.has(&"claw_swipe"), "and is forgotten by the variety memory")
	assert_gt(b.weight(claw, s), used_w * stats.novelty_weight, "so it is still a new move")
	_trace(b, s, 2.0)
	assert_eq(b.state, S.STAGGERED, "stays down while staggered")
	s.staggered = false
	b.update(DT, s)
	assert_eq(b.state, S.REPOSITION)


func test_collapse_then_stand_up() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.2)
	s.collapsed = true
	b.update(DT, s)
	assert_eq(b.state, S.COLLAPSED)
	s.staggered = true
	_trace(b, s, 1.0)
	assert_eq(b.state, S.COLLAPSED, "collapse wins over stagger")
	s.collapsed = false
	b.update(DT, s)
	assert_eq(b.state, S.STAGGERED, "still groggy after getting up")
	s.staggered = false
	b.update(DT, s)
	assert_eq(b.state, S.REPOSITION)


func test_death_is_final() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.2)
	s.dead = true
	b.update(DT, s)
	assert_eq(b.state, S.DYING)
	s.dead = false
	_trace(b, s, 5.0)
	assert_eq(b.state, S.DYING)


func test_stand_down_idles_mid_attack() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	b.start()
	_until(b, s, S.TELEGRAPH)
	b.stand_down()
	assert_eq(b.state, S.IDLE)
	assert_null(b.current)
	_trace(b, s, 5.0)
	assert_eq(b.state, S.IDLE, "stays idle (only start() wakes it)")
	b.start()
	s.dead = true
	b.update(DT, s)
	b.stand_down()
	assert_eq(b.state, S.DYING, "dying is not undone")


func test_phase_transitions_one_step_at_a_time_and_never_back() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.1)
	s.health = 0.69
	_trace(b, s, 6.0)
	assert_eq(b.phase, 2)
	s.health = 0.05
	var states: Array[int] = _trace(b, s, stats.transition_time * 2.0 + 8.0)
	assert_eq(b.phase, 4, "phases 3 and 4 follow")
	assert_eq(states.count(S.PHASE_TRANSITION), 2, "one transition per phase")
	s.health = 0.9
	_trace(b, s, 5.0)
	assert_eq(b.phase, 4, "phases never go back")


func test_transition_is_not_interrupted_by_stagger() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(300.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.1)
	s.health = 0.6
	b.update(DT, s)
	assert_eq(b.state, S.PHASE_TRANSITION)
	s.staggered = true
	b.update(DT, s)
	assert_eq(b.state, S.PHASE_TRANSITION)
	_trace(b, s, stats.transition_time + 0.1)
	assert_eq(b.state, S.STAGGERED, "the stagger lands once the transition ends")


func test_force_phase() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(300.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.1)
	b.force_phase(2)
	b.update(DT, s)
	assert_eq(b.state, S.PHASE_TRANSITION)
	assert_eq(b.phase, 2)
	b.force_phase(9)
	_trace(b, s, stats.transition_time * 3.0 + 1.0)
	assert_eq(b.phase, 4, "clamped to the last phase")


func test_cooldown_blocks_reuse_until_it_elapses() -> void:
	var b := _brain([&"tail_sweep"])
	var s := _sense(30.0)
	var tail: AttackStats = _attack(&"tail_sweep")
	b.start()
	_until(b, s, S.TELEGRAPH)
	assert_false(b.is_available(tail, s), "on cooldown once started")
	assert_null(b.choose(s), "nothing else to pick")
	var starts: Array[float] = [0.0]
	var t: float = 0.0
	var seen: int = b.transitions
	for i: int in int(30.0 / DT):
		b.update(DT, s)
		t += DT
		if b.transitions != seen:
			seen = b.transitions
			if b.state == S.TELEGRAPH:
				starts.append(t)
	assert_gt(starts.size(), 3, "it keeps attacking")
	for i: int in range(1, starts.size()):
		assert_gt(starts[i] - starts[i - 1], tail.cooldown - 0.03, "never before the cooldown elapsed")


func test_attack_waits_for_its_range_band() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(400.0)
	b.start()
	_trace(b, s, stats.intro_time + 5.0)
	assert_eq(b.state, S.REPOSITION, "a close attack does not start from far away")
	assert_eq(b.planned.id, &"claw_swipe", "it is planned (the AI walks in)")
	s.distance = 30.0
	s.band = AttackStats.Band.CLOSE
	b.update(DT, s)
	assert_eq(b.state, S.TELEGRAPH)


func test_selection_never_picks_an_unavailable_attack() -> void:
	var b := _brain()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var keys: Array[StringName] = [&"arm", &"arm_lost", &"tail", &"jaw", &"jaw_broken", &"core_open"]
	var picked: Dictionary = {}
	for i: int in 3000:
		b.phase = rng.randi_range(1, 4)
		var s := _sense(rng.randf_range(0.0, 400.0))
		for k: StringName in keys:
			s.conditions[k] = rng.randf() < 0.6
		s.flank = rng.randf() < 0.5
		s.mech_stunned = rng.randf() < 0.2
		b.cooldowns.clear()
		for a: AttackStats in stats.attacks:
			if rng.randf() < 0.3:
				b.cooldowns[a.id] = rng.randf_range(0.1, 5.0)
		var a: AttackStats = b.choose(s)
		var any: bool = stats.attacks.any(func(x: AttackStats) -> bool: return b.is_available(x, s))
		if a == null:
			assert_false(any, "null only when nothing is available")
			continue
		picked[a.id] = true
		assert_true(b.phase >= a.min_phase and b.phase <= a.max_phase, "%s allowed in phase %d" % [a.id, b.phase])
		assert_true(a.requires == &"" or bool(s.conditions[a.requires]), "%s condition %s" % [a.id, a.requires])
		assert_eq(float(b.cooldowns.get(a.id, 0.0)), 0.0, "%s not on cooldown" % a.id)
	assert_eq(picked.size(), stats.attacks.size(), "every attack gets picked somewhere")


func test_part_loss_removes_and_adds_attacks() -> void:
	var b := _brain()
	b.phase = 3
	var claw: AttackStats = _attack(&"claw_swipe")
	var rage: AttackStats = _attack(&"wounded_rage")
	var acid: AttackStats = _attack(&"acid_spit")
	var thrash: AttackStats = _attack(&"thrash")
	var tail: AttackStats = _attack(&"tail_sweep")
	var whole := _sense(30.0)
	assert_true(b.is_available(claw, whole) and b.is_available(acid, whole) and b.is_available(tail, whole))
	assert_false(b.is_available(rage, whole) or b.is_available(thrash, whole), "variants need a lost part")
	var hurt := _sense(30.0, {&"arm_lost": true, &"jaw": false, &"jaw_broken": true, &"tail": false})
	assert_true(b.is_available(rage, hurt), "arm lost: wounded rage")
	assert_true(b.is_available(thrash, hurt), "jaw broken: thrash")
	assert_false(b.is_available(acid, hurt), "jaw broken: no acid")
	assert_false(b.is_available(tail, hurt), "tail lost: no tail sweep")
	assert_false(b.is_available(claw, _sense(30.0, {&"arm": false, &"arm_lost": true})), "no arms: no swipe")


func test_variety_memory_penalises_repeats() -> void:
	var b := _brain()
	var s := _sense(30.0)
	var claw: AttackStats = _attack(&"claw_swipe")
	var w0: float = b.weight(claw, s)
	b.recent = [&"claw_swipe"]
	assert_almost_eq(b.weight(claw, s), w0 * stats.variety_penalty, 0.0001)
	b.recent = [&"claw_swipe", &"stomp", &"claw_swipe"]
	assert_almost_eq(b.weight(claw, s), w0 * stats.variety_penalty * stats.variety_penalty, 0.0001)


func test_variety_memory_favours_unused_and_new_attacks() -> void:
	var vm := func(repeats: int, since: float, used: bool) -> float: return MonsterBrain.variety_mult(stats, repeats, since, used)
	assert_almost_eq(float(vm.call(0, 0.0, true)), 1.0, 0.0001, "just used, no repeats")
	assert_lt(float(vm.call(0, 5.0, true)), float(vm.call(0, 30.0, true)), "longer unused weighs more")
	assert_almost_eq(float(vm.call(0, stats.stale_time * 3.0, true)), 1.0 + stats.stale_weight, 0.0001, "staleness is capped")
	assert_almost_eq(float(vm.call(0, 0.0, false)), stats.novelty_weight, 0.0001, "a move not shown yet")
	assert_almost_eq(float(vm.call(1, 0.0, true)), stats.variety_penalty, 0.0001)


func test_using_an_attack_spends_its_novelty() -> void:
	var b := _brain([&"claw_swipe"])
	var s := _sense(30.0)
	var claw: AttackStats = _attack(&"claw_swipe")
	var before: float = b.weight(claw, s)
	b.start()
	_until(b, s, S.TELEGRAPH)
	assert_almost_eq(b.weight(claw, s), before * stats.variety_penalty / stats.novelty_weight, 0.01)


func test_memory_keeps_the_last_attacks() -> void:
	var b := _brain([&"claw_swipe", &"stomp", &"tail_sweep"])
	var s := _sense(30.0)
	b.start()
	_trace(b, s, 60.0)
	assert_eq(b.recent.size(), stats.variety_memory)


func test_flank_and_band_weights() -> void:
	var b := _brain()
	var tail: AttackStats = _attack(&"tail_sweep")
	var front := _sense(30.0)
	var side := _sense(30.0)
	side.flank = true
	assert_almost_eq(b.weight(tail, side), b.weight(tail, front) * stats.flank_weight, 0.0001)
	var acid: AttackStats = _attack(&"acid_spit")
	assert_almost_eq(b.weight(acid, _sense(100.0)), b.weight(acid, _sense(30.0)) * stats.in_band_weight, 0.0001,
		"attacks usable from the current band are favoured")


func test_pressure_rises_at_range_and_raises_attack_frequency() -> void:
	var b := _brain()
	b.phase = 2
	var far := _sense(300.0)
	var charge: AttackStats = _attack(&"charge")
	var base_interval: float = b.attack_interval()
	var base_w: float = b.weight(charge, far)
	for i: int in 300:
		b.update(DT, far)
	assert_almost_eq(b.pressure, stats.pressure_rise * 5.0, 0.01, "camping builds pressure")
	assert_lt(b.attack_interval(), base_interval, "pressure shortens the pause between attacks")
	assert_gt(b.weight(charge, far), base_w, "and favours gap closers")
	var close := _sense(30.0)
	for i: int in 600:
		b.update(DT, close)
	assert_eq(b.pressure, 0.0, "pressure drains up close")


func test_grab_struggle_states() -> void:
	var b := _brain([&"grab"])
	b.phase = 3
	var s := _sense(30.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.1)
	assert_eq(b.state, S.TELEGRAPH)
	_trace(b, s, b.windup_time() + 0.05)
	assert_eq(b.state, S.ATTACK)
	b.grab_connected()
	assert_eq(b.state, S.GRABBING)
	_trace(b, s, 1.0)
	assert_eq(b.state, S.GRABBING)
	b.end_grab()
	b.update(DT, s)
	assert_eq(b.state, S.RECOVER)
	var miss := _brain([&"grab"])
	miss.phase = 3
	miss.start()
	var states: Array[int] = _trace(miss, s, stats.intro_time + 3.0)
	assert_eq(states.slice(0, 4), [S.REPOSITION, S.TELEGRAPH, S.ATTACK, S.RECOVER] as Array[int], "a missed grab recovers")


func test_charge_can_end_early() -> void:
	var b := _brain([&"charge"])
	b.phase = 2
	var s := _sense(100.0)
	b.start()
	_trace(b, s, stats.intro_time + 0.1)
	_trace(b, s, b.windup_time() + 0.05)
	assert_eq(b.state, S.ATTACK)
	b.end_attack()
	assert_eq(b.state, S.RECOVER)


func test_a_high_mech_is_only_attacked_with_what_reaches_it() -> void:
	var b := _brain()
	b.phase = 4
	var s := _sense(30.0, {&"core_open": true})
	s.high = true
	var reach := PackedStringArray()
	for a: AttackStats in stats.attacks:
		if b.is_available(a, s):
			reach.append(String(a.id))
	reach.sort()
	assert_eq(reach, PackedStringArray(["acid_spit", "core_beam", "roar"]), "in the air: spit, beam, EMP roar")
	s.perched = true
	for id: StringName in [&"claw_swipe", &"stomp", &"charge"]:
		assert_true(b.is_available(_attack(id), s), "%s brings the perch down" % id)
	for id: StringName in [&"tail_sweep", &"grab"]:
		assert_false(b.is_available(_attack(id), s), "%s cannot touch a perch" % id)
	var low := _brain()
	var ground := _sense(30.0)
	ground.high = true
	assert_null(low.choose(ground), "phase 1 has nothing that reaches the air: it waits")
