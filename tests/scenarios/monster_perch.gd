extends Scenario
## The mech on top of a tall building, out of the monster's reach: no blow
## or ground wave may land on it while it is up there, every attack the
## monster starts must be one that can reach it (MonsterBrain.reaches), and
## the monster brings the building down, and the heap of rubble it leaves,
## within a minute and a half.

const PATIENCE: float = 90.0  ## s the monster has to bring the mech down

var monster: Monster = null
var mech: Mech = null
var high_hits: int = 0
var bad: PackedStringArray = []


func run() -> void:
	timeout_sec = 300.0
	GameState.god_mode = true
	monster = arena.monster
	mech = arena.mech
	mech.set_controller(ScriptedPilot.new())
	Events.monster_telegraph.connect(_on_attack)  # when it picks one (the strike may come once the perch gave way)
	Events.mech_damaged.connect(_on_damaged)
	var best: Building = null
	for b: Building in arena.city.buildings:
		if b.global_position.distance_to(monster.global_position) < 150.0 and (best == null or b.height() > best.height()):
			best = b
	check(best != null and best.height() > monster.stats.reach_height + 20.0, "a tall perch near the monster (%.0f m)" % best.height())
	mech.global_position = best.global_position + Vector3(0.0, best.height() + 2.0, 0.0)
	mech.velocity = Vector3.ZERO
	var t: float = 0.0
	var was_perched: bool = false
	while t < PATIENCE and mech.global_position.y > monster.stats.reach_height:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		was_perched = was_perched or monster.ai.sense.perched
	check(was_perched, "the monster saw the mech standing on the building")
	check(high_hits == 0, "nothing hit the mech while it was out of reach (%d)" % high_hits)
	check(bad.is_empty(), "only attacks that reach it were started %s" % [bad])
	check(mech.global_position.y <= monster.stats.reach_height, "the monster brought the perch down (%.0f s)" % t)


func _high() -> bool:
	return mech.global_position.y - monster.global_position.y > monster.stats.reach_height


func _on_attack(id: StringName, _at: Vector3) -> void:
	var a: AttackStats = monster.ai.brain.current
	if _high() and (a == null or not MonsterBrain.reaches(a, monster.ai.sense)):
		bad.append(String(id))
		print("out of reach: %s started, mech %.1f m over the monster, perched %s" % [id, mech.global_position.y - monster.global_position.y, monster.ai.sense.perched])


func _on_damaged(c: StringName, a: float, t: int, _p: Vector3) -> void:
	# EXPLOSIVE is the tower coming down round it, none of the monster's blows.
	if _high() and mech.is_on_floor() and t != DamageInfo.Type.EXPLOSIVE:
		high_hits += 1
		print("hit while out of reach: %s %.0f (type %d)" % [c, a, t])
