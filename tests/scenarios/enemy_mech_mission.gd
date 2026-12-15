extends Scenario
## Spec v2.1 X7 live scenario: runs a Rival Skirmish mission inside an active run.
## Verifies SquadBuilder spawns an enemy lance (including the persistent Rival) with
## no monster, MissionTracker drives the mech mission objective, BotPilot engages
## enemy mechs when no monster is present, defeating the lance wins the mission,
## DropResolver produces a guaranteed Rival SalvageOffer, and claiming a module
## adds it to RunState.inventory while recording Rival defeat & player damage adaptation.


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
	timeout_sec = 90.0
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

	# Cleanly disarm Rival's right arm, then destroy all hostiles in the lance to trigger mission win.
	var inv_before: int = RunState.inventory.size()
	var money_before: int = RunState.money
	if rival_mech != null:
		var arm_box: Area3D = rival_mech.body.hitboxes[&"right_arm"] as Area3D
		for _s: int in 14:
			if rival_mech.integrity.destroyed(&"right_arm"):
				break
			Combat.hit(arm_box, DamageInfo.make(200.0, DamageInfo.Type.KINETIC,
				arm_box.global_position, Vector3.FORWARD, player))
		await wait(0.1)
		check(rival_mech.integrity.destroyed(&"right_arm"), "Rival right arm cleanly disarmed")
		check(not RunState.rival.damage_by_type.is_empty(), "player damage recorded for Rival adaptation")

	for em: Node3D in GameState.enemy_mechs.duplicate():
		var m: Mech = em as Mech
		if m == null or not is_instance_valid(m) or m.destroyed or m.ejected:
			continue
		var rbox: Area3D = m.body.hitboxes[&"reactor"] as Area3D
		Combat.hit(rbox, DamageInfo.make(6000.0, DamageInfo.Type.EXPLOSIVE,
			rbox.global_position, Vector3.FORWARD, player))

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
