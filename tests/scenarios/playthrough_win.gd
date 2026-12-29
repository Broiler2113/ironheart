extends Scenario
## M11 acceptance: the bot pilot fights the whole battle at default tuning
## (no god mode, the monster's own AI from its first roar) and wins with
## the pile bunker finisher in 5 to 8 minutes (spec v2 M11); the victory
## screen follows.

var won: bool = false
var lost: StringName = &""
var finisher: bool = false
var grapples: Array[StringName] = []
var mech_damage: Dictionary = {}  ## attack in progress -> damage taken


func run() -> void:
	if OS.has_environment("BOT_TRACE"):
		Events.comms.connect(func(text: String, sec: float) -> void: print("  say t=%.1f (%.1f s, %.2f) %s" % [GameState.fight_time, sec, Comms.intensity, text]))
	timeout_sec = 1500.0
	seed(20261213)
	arena.monster.ai.brain.rng.seed = 7
	var bot := BotPilot.new()
	arena.mech.set_controller(bot)
	Events.fight_won.connect(func() -> void: won = true)
	Events.fight_lost.connect(func(r: StringName) -> void: lost = r)
	Events.grapple_finished.connect(func(p: StringName, ok: bool) -> void:
		if ok and p == &"core":
			finisher = true
		elif ok:
			grapples.append(p))
	Events.mech_damaged.connect(_on_mech_damaged)
	var t: float = 0.0
	while not won and lost == &"" and t < 1200.0:
		await wait(15.0)
		t += 15.0
		_status(bot)
	print("damage taken by attack: %s" % [mech_damage])
	print("stats: %s  time %.0f s" % [GameState.stats, GameState.fight_time])
	check(won and finisher, "the bot wins with the finisher (lost: %s)" % lost)
	# Spec v2 M11: a 5 to 8 minute fight; headless runs vary, so a margin.
	check(GameState.fight_time > 240.0 and GameState.fight_time < 540.0, "in 5 to 8 minutes, give or take (%d:%02d)" % [int(GameState.fight_time / 60.0), int(GameState.fight_time) % 60])
	print("grapples won: %s" % [grapples])
	await wait(arena.flow.stats.victory_delay + 1.0)
	check(arena.flow.menu.showing_end and arena.flow.menu._title.text.contains("DESTROYED"), "the victory screen shows")


func _on_mech_damaged(c: StringName, amount: float, type: int, p: Vector3) -> void:
	var b: MonsterBrain = arena.monster.ai.brain
	var key: String = String(b.current.id) if b.current else "other " + String(DamageInfo.Type.find_key(type)).to_lower()
	mech_damage[key] = snappedf(float(mech_damage.get(key, 0.0)) + amount, 1.0)
	if amount >= 40.0 and OS.has_environment("BOT_TRACE"):
		print("  dmg t=%.1f %s %.0f type %d %s state %s d %.0f at %s" % [GameState.fight_time, c, amount, type, key,
			MonsterBrain.State.keys()[b.state], arena.monster.global_position.distance_to(arena.mech.global_position), p.snapped(Vector3.ONE)])


func _status(bot: BotPilot) -> void:
	var mon: Monster = arena.monster
	var mech: Mech = arena.mech
	var m: MonsterDamageModel = mon.model
	var plates: int = m.broken_plates()
	var comps: PackedStringArray = []
	for c: StringName in mech.integrity.ids:
		comps.append("%s %d" % [String(c).left(4), int(mech.integrity.fraction(c) * 100.0)])
	print("t=%4.0f ph%d hp %.2f plates %d core %.0f%% | %s struct %d rep %d | d %.0f %s aim %s off %.0f heat %.2f" % [
		GameState.fight_time, m.phase, m.overall_health(), plates, m.fraction(&"core") * 100.0,
		" ".join(comps), int(mech.integrity.structure), mech.integrity.charges,
		mon.global_position.distance_to(mech.global_position), MonsterBrain.State.keys()[mon.ai.brain.state],
		bot.aim_part, bot._off_axis(mon), mech.heat.fraction()])
