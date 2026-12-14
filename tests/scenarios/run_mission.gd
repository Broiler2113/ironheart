extends Scenario
## M15: a fight as a run's mission (M18: the map's first Hunt). The mech
## goes out with the run's loadout (a bought module installed) and its
## consumables; winning pays out, clears the node one step deeper, uses the
## consumables up, saves the run and offers only the way back to the
## hangar.

var stock_before: Array = []


func _init() -> void:
	in_run = true


func configure_arena(_a: Arena) -> void:
	RunState.inventory.append(ModuleInstance.make(&"gauss"))
	RunState.install(&"right_arm", RunState.inventory[RunState.inventory.size() - 1])
	RunState.consumables.assign([&"power_cell"])
	RunState.money = 300
	RunState.choose(RunState.choices()[0])
	stock_before = RunState.shop.to_dict()["stock"]


func run() -> void:
	timeout_sec = 60.0
	GameState.god_mode = true
	var mech: Mech = arena.mech
	var monster: Monster = arena.monster
	monster.ai.frozen = true
	check(arena.flow.run, "the fight is a run's mission")
	check(monster.stats.display_name != "" and monster.stats.final_phase() == 3, "the run's monster is generated (%s)" % monster.stats.display_name)
	check(arena.mission != null and arena.mission.objective.status() == "HUNT: KILL THE MONSTER", "the node's Hunt objective")
	check(monster.stats.display_name == MonsterGenerator.for_node(RunState.current()).display_name, "the node's monster")
	check(mech.weapons.right.stats.id == &"gauss", "the mech carries the installed gauss rifle")
	var base: MechStats = load(Mech.STATS_PATH) as MechStats
	check(mech.stats.reactor_output == base.reactor_output + 25.0, "the power cell adds 25 output")
	await wait(0.5)
	monster.model.phase = monster.stats.final_phase()
	monster.force_core_open()
	monster.kill_part(&"core")
	var flow: FightFlow = arena.flow
	var limit: float = 20.0
	while not flow.menu.showing_end and limit > 0.0:
		await wait(0.25)
		limit -= 0.25
	check(flow.menu.showing_end, "the victory screen shows")
	check(flow.payout >= 800 and RunState.money == 300 + flow.payout, "the mission pays %d" % flow.payout)
	check(RunState.depth == 1 and RunState.missions == 1 and not RunState.pending, "the node is cleared, one step deeper")
	check(RunState.consumables.is_empty(), "the consumables are used up")
	check(RunState.shop.to_dict()["stock"] == stock_before, "the shop keeps its stock within the region")
	check(SaveManager.has_run(), "the run is saved")
	var labels: Array = flow.menu.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
		return b.is_visible_in_tree()).map(func(b: Button) -> String: return b.text)
	check(labels == ["Return to hangar"], "the only way on is the hangar %s" % [labels])
	SaveManager.clear_run()
