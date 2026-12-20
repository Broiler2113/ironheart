extends Scenario
## M18: a Defend Site contract in the arena. The mech stays far off (god
## mode), so the monster walks to the site's beacon instead of the fight,
## wears the site down and the mission fails: the end screen says why and
## the run is over.

var lost: StringName = &""


func _init() -> void:
	in_run = true


func configure_arena(_a: Arena) -> void:
	var n: RunMap.MapNode = RunState.map.nodes[RunState.choices()[0]]
	n.type = RunMap.Type.CONTRACT
	n.mission = &"defend"
	n.bonus = &"site_full"
	n.size = 0  # Standard
	RunState.choose(RunState.choices()[0])


func run() -> void:
	timeout_sec = 150.0
	GameState.god_mode = true
	Events.fight_lost.connect(func(r: StringName) -> void: lost = r)
	var mech: Mech = arena.mech
	var mission: MissionTracker = arena.mission
	var site: Vector3 = mission.objective.def.site
	mech.global_position = Vector3(260.0, 2.0, -250.0)
	check(arena.monster.ai.goal == site, "the monster is sent for the site")
	check(mission.objective.status() == "DEFEND THE SITE  100%", "the HUD shows the site")
	var start: float = arena.monster.global_position.distance_to(site)
	var limit: float = 100.0
	while lost == &"" and limit > 0.0:
		await wait(0.5)
		limit -= 0.5
		mech.global_position = Vector3(260.0, mech.global_position.y, -250.0)
	print("site %.0f / %.0f, time %.0f s" % [mission.objective.site_hp, mission.objective.def.site_hp, GameState.fight_time])
	check(start > mission.objective.def.radius + 100.0, "it starts well away (%.0f m)" % start)
	check(lost == &"site_destroyed", "the site falls and the mission is lost (%s)" % lost)
	check(not mission.bonus_met(), "no bonus for a lost site")
	await wait(arena.flow.stats.defeat_delay + 0.5)
	check(arena.flow.menu.showing_end and arena.flow.menu._title.text == "MISSION FAILED", "the end screen: %s" % arena.flow.menu._title.text)
	check(arena.flow.menu._body.text.begins_with("THE SITE IS DESTROYED"), "and why")
	check(not RunState.active and not SaveManager.has_run(), "the run is over")
