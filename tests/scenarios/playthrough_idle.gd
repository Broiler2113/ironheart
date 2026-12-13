extends Scenario
## M11 acceptance: a mech that does nothing loses. The idle bot stands in
## the street from the first roar; the monster's own AI must destroy it,
## the flow ends LOST with a reason and the defeat screen follows.

var lost: StringName = &""


func run() -> void:
	timeout_sec = 1200.0
	seed(20261213)
	var bot := BotPilot.new()
	bot.idle = true
	arena.mech.set_controller(bot)
	Events.fight_lost.connect(func(r: StringName) -> void: lost = r)
	var t: float = 0.0
	while lost == &"" and t < 900.0:
		await wait(15.0)
		t += 15.0
	print("lost to %s after %.0f s, monster health %.2f" % [lost, GameState.fight_time, arena.monster.overall_health()])
	check(lost != &"" and GameState.flow == GameState.Flow.LOST, "the idle mech loses (%s)" % lost)
	check(arena.monster.overall_health() > 0.95, "without fighting back")
	await wait(arena.flow.stats.defeat_delay + 1.0)
	check(arena.flow.menu.showing_end and arena.flow.menu._title.text == "IRONHEART LOST", "the defeat screen shows")
