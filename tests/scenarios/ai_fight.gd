extends Scenario
## Spec M4 acceptance: a 120-second fight against an idle mech. Phases are
## advanced on a schedule (with an arm severed and the jaw broken for the
## part-loss variants) so every attack becomes available. Checks that each
## attack was used and telegraphed first, that none was used while
## unavailable, that hits landed and that phase transitions were
## invulnerable. Then a grab is escaped by mashing boost. The mech is in
## god mode so it outlasts the run (mech_death covers losing).

var monster: Monster = null
var pilot: ScriptedPilot = null
var used: Dictionary = {}
var telegraphed: Dictionary = {}
var bad: PackedStringArray = []
var hits: int = 0
var damage: float = 0.0
var max_hit: float = 0.0  ## the largest single hit since reset
var phases: Array[int] = []
var invulnerability_ok: bool = true
var transition_frames: int = 0
var footfalls: int = 0
var attack_impacts: Dictionary = {}


func run() -> void:
	timeout_sec = 900.0
	GameState.god_mode = true
	monster = arena.monster
	monster.ai.brain.rng.seed = 4242
	pilot = ScriptedPilot.new()
	arena.mech.set_controller(pilot)
	Events.monster_telegraph.connect(_on_telegraph)
	Events.monster_attack_started.connect(_on_attack)
	Events.mech_damaged.connect(_on_mech_damaged)
	Events.phase_changed.connect(func(_o: int, n: int) -> void: phases.append(n))
	Events.impact_triggered.connect(_on_impact)

	await wait(15.0)
	monster.debug_next_phase()
	await wait(25.0)
	monster.debug_next_phase()
	monster.kill_part(&"left_arm")
	await wait(30.0)
	monster.debug_next_phase()
	await wait(15.0)
	monster.kill_part(&"jaw")
	await wait(35.0)

	for a: AttackStats in monster.stats.attacks:
		check(used.has(a.id), "%s used (%d times)" % [a.id, int(used.get(a.id, 0))])
	check(not bad.has("untelegraphed"), "every attack was telegraphed first")
	check(bad.is_empty(), "no unavailable attack was chosen %s" % [bad])
	check(phases == ([2, 3, 4] as Array[int]), "phases 2, 3, 4 in order (%s)" % [phases])
	check(transition_frames > 0 and invulnerability_ok, "invulnerable exactly during phase transitions")
	check(monster.model.core_exposed(), "phase 4 opened the core")
	check(hits >= 10 and damage > 0.0, "attacks connected (%d hits, %.0f damage)" % [hits, damage])
	# Spec v2.1 4.1: footfalls and enemy attacks feed the ImpactDirector.
	check(footfalls >= 10, "monster footfalls are impact events (%d)" % footfalls)
	for id: StringName in used:
		if id != &"charge" and id != &"grab":
			check(attack_impacts.has(id), "%s landed as an impact event" % id)
	print("attack counts: %s" % [used])
	await _grab_escape()


func _physics_process(_delta: float) -> void:
	if monster == null:
		return
	var transitioning: bool = monster.ai.brain.state == MonsterBrain.State.PHASE_TRANSITION
	if transitioning:
		transition_frames += 1
	if transitioning != monster.model.invulnerable:
		invulnerability_ok = false


func _on_impact(ev: ImpactEvent) -> void:
	if ev.instigator != monster:
		return
	if ev.kind == &"footfall":
		footfalls += 1
	elif ev.kind == &"enemy_attack":
		attack_impacts[ev.source_id] = true


func _on_telegraph(id: StringName, _pos: Vector3) -> void:
	telegraphed[id] = true
	var b: MonsterBrain = monster.ai.brain
	if b.current == null or b.current.id != id or not b.allowed(b.current, monster.ai.sense):
		bad.append("%s in phase %d" % [id, b.phase])


func _on_attack(id: StringName) -> void:
	used[id] = int(used.get(id, 0)) + 1
	if not telegraphed.has(id):
		bad.append("untelegraphed")


func _on_mech_damaged(_c: StringName, amount: float, _t: int, _p: Vector3) -> void:
	hits += 1
	damage += amount
	max_hit = maxf(max_hit, amount)


## Steers the brain into a grab, then mashes boost until the mech is free.
func _grab_escape() -> void:
	var b: MonsterBrain = monster.ai.brain
	var grab: AttackStats = null
	for a: AttackStats in monster.stats.attacks:
		if a.id == &"grab":
			grab = a
	var mech: Mech = arena.mech
	var frames: int = 0
	while (mech.held_by != null or b.state == MonsterBrain.State.GRABBING) and frames < 60 * 10:
		await get_tree().physics_frame
		frames += 1
	frames = 0
	while mech.held_by == null and frames < 60 * 40:
		if b.state == MonsterBrain.State.REPOSITION:
			b.cooldowns[&"grab"] = 0.0
			b.planned = grab
			b.gap = 0.0
		await get_tree().physics_frame
		frames += 1
	check(mech.held_by != null, "the monster grabbed the mech")
	if mech.held_by == null:
		return
	var arm_hp: float = monster.part_health(&"right_arm")
	max_hit = 0.0
	frames = 0
	while mech.held_by != null and frames < 60 * 10:
		if frames % 6 == 0:
			pilot.press(&"boost_pressed")
		await get_tree().physics_frame
		frames += 1
	check(mech.held_by == null and frames < 60 * int(grab.struggle_time), "mashing boost broke free in %.1f s" % (frames / 60.0))
	# Falling debris (capped well under the slam) may land meanwhile.
	check(max_hit < grab.damage * 0.5, "no slam damage after escaping (largest hit %.0f)" % max_hit)
	check(monster.part_health(&"right_arm") < arm_hp, "breaking free hurt the grabbing arm")
