extends Scenario
## M17: a generated monster of each body plan (one scene per plan, set in
## its .tscn) fights a mech that stands still: it walks in at its size
## class's pace and attacks; a small one sidesteps; a flyer (M20) flies
## and dives to strike; a hive launches its brood swarm; a severed arm falls
## off at the body's scale; the finisher kills it in its final phase.

@export var plan: BodyPlan.Style = BodyPlan.Style.BIPED
@export var size: int = 0

var stats: MonsterStats = null
var attacks: Dictionary = {}


func configure_arena(a: Arena) -> void:
	var i: int = 0
	stats = MonsterGenerator.generate(i, size)
	while stats.plan != plan:
		i += 1
		stats = MonsterGenerator.generate(i, size)
	a.monster_stats = stats
	Events.monster_attack_started.connect(func(id: StringName) -> void: attacks[id] = int(attacks.get(id, 0)) + 1)


func run() -> void:
	timeout_sec = 150.0
	GameState.god_mode = true
	var mon: Monster = arena.monster
	var mech: Mech = arena.mech
	print("monster %s: %s" % [stats.display_name, " / ".join(MonsterGenerator.intel(stats, true))])
	check(mon.stats == stats and is_equal_approx(mon.body.scale.x, stats.body_scale), "the arena fields the generated %s" % stats.size_class)
	var start: float = mon.global_position.distance_to(mech.global_position)
	var sidestep: float = 0.0
	var t: float = 0.0
	var peak_hover: float = 0.0
	var landed: bool = false
	var hive: bool = plan == BodyPlan.Style.HIVE
	while t < 90.0 and (attacks.size() < 3 or (hive and not attacks.has(&"brood_swarm")) or (stats.fly_height > 0.0 and not landed)):
		var to: Vector3 = (mech.global_position - mon.global_position) * Vector3(1.0, 0.0, 1.0)
		sidestep = maxf(sidestep, absf(mon.velocity.dot(to.normalized().cross(Vector3.UP))))
		peak_hover = maxf(peak_hover, mon.hover)
		var cur: AttackStats = mon.ai.brain.current
		landed = landed or (mon.ai.brain.state == MonsterBrain.State.ATTACK and cur != null
			and cur.shape not in [AttackStats.Shape.PROJECTILE, AttackStats.Shape.BEAM] and mon.hover < 1.0)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	check(mon.global_position.distance_to(mech.global_position) < start - 50.0, "it closes in")
	check(attacks.size() >= 3, "it uses three different attacks: %s" % [attacks])
	if stats.fly_height > 0.0:
		check(peak_hover > stats.fly_height * 0.8, "it flies (%.0f m up)" % peak_hover)
		check(landed, "it dives to the ground for close attacks")
	if hive:
		check(attacks.has(&"brood_swarm"), "it launches its brood swarm")
	if stats.evade_interval > 0.0:
		check(sidestep > stats.evade_speed * 0.8, "it sidesteps across the line of fire (%.0f m/s)" % sidestep)
	mon.kill_part(&"left_arm")
	await wait(0.5)
	var arm: RigidBody3D = null
	for c: Node in arena.get_children():
		if c is RigidBody3D and c.get_meta(&"severed_part", &"") == &"left_arm":
			arm = c as RigidBody3D
	check(arm != null and mon.model.severed[&"left_arm"], "the %s comes off" % stats.part_name(&"left_arm").to_lower())
	mon.ai.frozen = true
	mon.model.phase = stats.final_phase()
	mon.force_core_open()
	mon.kill_part(&"core")
	await wait(1.0)
	check(mon.dead, "the finisher kills it")
