extends Scenario
## M18 acceptance: a whole run played by BotPilot. A short map (one region:
## a Hunt, an Event, a Repair Depot, a Black Market, a Survive contract,
## then the Apex Hunt) travelled through RunState as the hangar does, each
## mission fought in a fresh arena; the run saves and reloads between
## nodes and ends complete with the apex dead. The bot's odds are not under
## test: god mode, monsters it can beat, no apex multipliers.

const ARENA: String = "res://scenes/arena/arena.tscn"
const ROWS: Array[RunMap.Type] = [RunMap.Type.HUNT, RunMap.Type.EVENT, RunMap.Type.DEPOT, RunMap.Type.MARKET,
	RunMap.Type.CONTRACT, RunMap.Type.APEX]


func _init() -> void:
	in_run = true
	scene_path = ""


func run() -> void:
	timeout_sec = 2400.0
	seed(20261214)
	var cfg := RunMapConfig.get_config().duplicate() as RunMapConfig
	cfg.regions = 1
	cfg.rows = Vector2i(ROWS.size() - 1, ROWS.size() - 1)
	cfg.width = Vector2i(1, 1)
	RunState.map = RunMap.generate(5, cfg)
	for i: int in ROWS.size():
		var n: RunMap.MapNode = RunState.map.nodes[i]
		n.type = ROWS[i]
		n.event = &"wreck"
		n.mission = &"survive" if n.type == RunMap.Type.CONTRACT else &"hunt"
		n.size = 1  # Large
		n.biome = &"city"
		while n.combat() and not _bot_can_win(MonsterGenerator.for_node(n)):
			n.node_seed += 1
	var base: RunMapConfig = RunMapConfig.get_config()  # in memory: a short extraction, an apex the bot can beat
	base.mission(&"survive").duration = 120.0
	for a: ApexDef in ApexDef.all():
		a.hp_mult = 1.0
		a.damage_mult = 1.0
	for i: int in ROWS.size():
		check(RunState.choices() == PackedInt32Array([i]), "node %d (%s) is the way on" % [i, RunState.map.label(i)])
		check(RunState.choose(i), "travel to it")
		var n: RunMap.MapNode = RunState.current()
		match n.type:
			RunMap.Type.EVENT:
				var money: int = RunState.money
				check(RunState.resolve_event(0) != "", "the event resolves (%d -> %d cr)" % [money, RunState.money])
			RunMap.Type.DEPOT:
				var before: float = RepairBay.hp(RunState.mech_stats(), RunState.mech, &"structure")
				RunState.use_depot()
				check(RepairBay.hp(RunState.mech_stats(), RunState.mech, &"structure") >= before, "the depot repairs")
			RunMap.Type.MARKET:
				RunState.money += 5000
				check(RunState.buy(RunState.market.stock.size() - 1, RunState.market), "a cursed module bought")
				RunState.clear_node()
			_:
				if not await _fight(n):
					return
		if RunState.complete:
			break
		var map: RunMap = RunState.map
		SaveManager.save_run()
		check(SaveManager.load_run(), "saved and reloaded after %s" % RunMap.TYPE_NAMES[n.type])
		RunState.map = map  # the reload rebuilds the run seed's own map; this run uses the short one
	check(RunState.complete and not SaveManager.has_run(), "the run is complete and its save gone")


## One mission in a fresh arena with the bot; true when won.
func _fight(n: RunMap.MapNode) -> bool:
	arena = (load(ARENA) as PackedScene).instantiate() as Arena
	arena.play_intro = false
	add_child(arena)
	await get_tree().physics_frame
	GameState.god_mode = true  # the run's flow is under test, not the bot's odds (DEVIATIONS v2.39)
	var bot := BotPilot.new()
	arena.mech.set_controller(bot)
	var t: float = 0.0
	while not arena.flow.menu.showing_end and t < 1500.0:
		await wait(5.0)
		t += 5.0
	var won: bool = GameState.flow == GameState.Flow.WON
	print("%s (%s, %s class): %s in %d:%02d, payout %d, %d cr" % [RunMap.TYPE_NAMES[n.type], arena.monster.stats.display_name,
		arena.monster.stats.size_class, "won" if won else "lost (%s)" % arena.flow.loss_reason, int(GameState.fight_time / 60.0),
		int(GameState.fight_time) % 60, arena.flow.payout, RunState.money])
	check(won, "the bot wins the %s" % RunMap.TYPE_NAMES[n.type])
	arena.queue_free()
	arena = null
	await get_tree().physics_frame
	return won


## The bot is tuned on KORVAN: it wins against large bipeds without the
## tanky traits (DEVIATIONS v2.39).
static func _bot_can_win(s: MonsterStats) -> bool:
	return s.plan == BodyPlan.Style.BIPED and not s.traits.any(func(t: StringName) -> bool: return t in [&"armored", &"thick_hide", &"regenerator"])
