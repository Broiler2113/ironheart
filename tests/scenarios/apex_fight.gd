extends Scenario
## M20: an apex fight. The bot pilot (god mode) against Vorgath, a
## hand-authored apex monster: four phases, each change with Control's line
## and a set piece (the quake brings buildings down, a firestorm, a rock
## barrage), and the finisher at the end.

var phases: Array[int] = []
var said: Array[String] = []


func configure_arena(a: Arena) -> void:
	a.monster_stats = MonsterGenerator.apex(ApexDef.get_def(&"vorgath"), 11)


func run() -> void:
	timeout_sec = 1500.0
	GameState.god_mode = true
	var def: ApexDef = ApexDef.get_def(&"vorgath")
	var s: MonsterStats = arena.monster.stats
	check(s.apex == def.id and s.display_name == def.display_name and s.plan == BodyPlan.Style.BIPED, "the apex is Vorgath, a biped")
	check(s.final_phase() == 4, "it fights in four phases")
	check(s.abilities == def.abilities and s.traits == def.traits, "its abilities and traits are the hand-picked ones")
	var director := arena.get_node_or_null(^"Apex") as ApexDirector
	check(director != null, "the arena runs its set pieces")
	Events.phase_changed.connect(func(_o: int, n: int) -> void: phases.append(n))
	Events.comms.connect(func(text: String, _d: float) -> void: said.append(text))
	var core: Array = arena.city.buildings.duplicate()  # streamed outskirts join the list later
	var standing: int = _standing(core)
	arena.mech.set_controller(BotPilot.new())
	while GameState.flow != GameState.Flow.WON and GameState.fight_time < 1200.0:
		await wait(1.0)
		if director.fired.size() == 1 and standing >= 0:
			await wait(5.5)
			check(_standing(core) < standing, "the quake brings buildings down (%d -> %d)" % [standing, _standing(core)])
			standing = -1
	var t: int = int(GameState.fight_time)
	var clock: String = "%d:%02d" % [floori(t / 60.0), t % 60]
	print("apex fight %s  phases %s  set pieces %s" % [clock, phases, director.fired])
	check(phases == [2, 3, 4], "phases 2, 3 and 4 came in order")
	check(director.fired == def.set_pieces, "a set piece at each phase change (%s)" % [director.fired])
	for line: String in def.phase_lines:
		check(said.has(line), "Control calls it: %s" % line)
	check(GameState.flow == GameState.Flow.WON, "the bot kills the apex (%s)" % clock)


func _standing(core: Array) -> int:
	return core.filter(func(b: Building) -> bool: return not b.destroyed).size()
