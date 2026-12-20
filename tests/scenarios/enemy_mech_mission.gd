extends Scenario
## Spec v2.1 X7 live scenario: runs a Rival Skirmish mission inside an active run.
## Verifies SquadBuilder spawns an enemy lance (including the persistent Rival) with
## no monster, MissionTracker drives the mech mission objective, BotPilot fights
## the lance with its own weapons until defeating it wins the mission,
## DropResolver produces a guaranteed Rival SalvageOffer, and claiming a module
## adds it to RunState.inventory while recording Rival defeat & player damage adaptation.


const FIGHT_LIMIT: float = 600.0


func _init() -> void:
	in_run = true
	run_seed = 77


func configure_arena(_a: Arena) -> void:
	# Point RunState at node 0 converted into a Rival Skirmish so Arena spawns a
	# full hostile lance containing the run's Rival (and no monster).
	var n: RunMap.MapNode = RunState.map.nodes[0]
	n.type = RunMap.Type.CONTRACT
	n.mission = &"skirmish"
	n.ambush = false
	RunState.path = [0]
	RunState.pending = true
	if not RunState.rival.encounter_nodes.has(0):
		RunState.rival.encounter_nodes.insert(0, 0)


func run() -> void:
	timeout_sec = FIGHT_LIMIT + 240.0
	GameState.god_mode = true
	var player: Mech = arena.mech
	var bot := BotPilot.new()
	player.set_controller(bot)

	await wait(0.4)
	check(arena.monster == null, "mech mission spawns no monster")
	check(GameState.enemy_mechs.size() >= 2, "Skirmish lance spawned >= 2 enemy mechs (%d)" % GameState.enemy_mechs.size())
	check(arena.mission != null and arena.mission.objective.status().contains("SKIRMISH"),
		"MissionTracker displays SKIRMISH objective status")
	var rival_mech: Mech = null
	for em: Node3D in GameState.enemy_mechs:
		var m: Mech = em as Mech
		if m != null and m.get_meta(&"is_rival", false):
			rival_mech = m
	check(rival_mech != null, "Rival mech present in Rival Skirmish lance")

	# Let BotPilot run briefly against enemy mechs to confirm target acquisition & firing.
	await wait(1.0)
	check(player.input.aim_target.is_finite(), "BotPilot acquires enemy mech aim target without monster")

	# The bot fights the lance with its own weapons (god mode: this scenario is
	# about the mission flow, mech_duel about winning a fair fight).
	var inv_before: int = RunState.inventory.size()
	var money_before: int = RunState.money
	while GameState.flow == GameState.Flow.FIGHT and GameState.fight_time < FIGHT_LIMIT:
		await wait(1.0)
	check(GameState.flow == GameState.Flow.FINISHER or GameState.flow == GameState.Flow.WON,
		"the bot destroyed the lance in a real fight (%.0f s)" % GameState.fight_time)
	check(not RunState.rival.damage_by_type.is_empty(), "player damage recorded for Rival adaptation")

	# Wait for FightFlow end delay (8.0 s victory_delay) to resolve payout & salvage.
	for _w: int in 120:
		if arena.flow.salvage != null:
			break
		await wait(0.1)
	check(GameState.flow == GameState.Flow.WON, "defeating hostile lance wins the Skirmish mission")
	check(arena.flow.rival_defeated and RunState.rival.defeats == 1, "Rival defeat recorded in RunState")
	check(arena.flow.salvage != null and not arena.flow.salvage.is_empty(),
		"SalvageOffer generated with guaranteed Rival / clean-disarm candidates (%d)" % (arena.flow.salvage.size() if arena.flow.salvage else 0))

	# Claim candidate 0 -> module added to RunState.inventory and run payout/credits applied.
	var claimed: Dictionary = arena.flow.claim_salvage(0)
	check(not claimed.is_empty() and arena.flow.salvage.resolved, "claiming salvage resolves offer")
	check(RunState.inventory.size() == inv_before + 1, "claimed salvage module added to RunState.inventory")
	check(RunState.money >= money_before, "credits updated from payout and converted salvage")
