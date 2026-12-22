extends Scenario
## S6a (spec v2 Hunt, map sizes): a run's first Hunt is fought on a Small
## (3 km) map. The fight core sits in the middle, streamed blocks fill the
## rest out to the edge, the monster starts 1 to 3 km off (kept inside the
## map) and walks in, and the streamer keeps real buildings around it.


func _init() -> void:
	in_run = true


func configure_arena(_a: Arena) -> void:
	RunState.choose(RunState.choices()[0])


func run() -> void:
	timeout_sec = 120.0
	GameState.god_mode = true
	var monster: Monster = arena.monster
	var maps: RunMapConfig = RunMapConfig.get_config()
	check(arena.map_half == maps.map_half[0] and GameState.map_half == arena.map_half, "a first-region Hunt is a Small map (%.0f m half)" % arena.map_half)
	var d0: float = monster.global_position.distance_to(arena.mech.global_position)
	check(d0 >= 900.0 and d0 <= 3000.0, "the monster starts %.0f m off" % d0)
	var p: Vector3 = monster.global_position
	check(absf(p.x) < arena.map_half and absf(p.z) < arena.map_half, "inside the map (%.0f, %.0f)" % [p.x, p.z])
	check(arena.streamer != null, "the outskirts stream")
	var core: int = arena.city.buildings.size()
	var limit: float = 60.0
	while not arena.streamer.near_ready() and limit > 0.0:
		await wait(0.5)
		limit -= 0.5
	check(arena.streamer.near_ready(), "the near chunks are built")
	var near_monster: int = 0
	var core_half: float = CityGenerator.blocks_half(arena.city.layout)
	for b: Building in arena.city.buildings:
		var q: Vector3 = b.global_position
		if maxf(absf(q.x), absf(q.z)) > core_half:
			check(maxf(absf(q.x), absf(q.z)) < arena.map_half, "no block past the edge (%.0f, %.0f)" % [q.x, q.z])
			if q.distance_to(monster.global_position) < 320.0:
				near_monster += 1
	check(arena.city.buildings.size() > core, "streamed buildings join the city (%d -> %d)" % [core, arena.city.buildings.size()])
	check(near_monster > 0, "real buildings stand around the far monster (%d)" % near_monster)
	await wait(20.0)
	var d1: float = monster.global_position.distance_to(arena.mech.global_position)
	check(d0 - d1 > 150.0, "it walks in (%.0f -> %.0f m)" % [d0, d1])
	check(monster.ai.brain.state == MonsterBrain.State.REPOSITION, "and starts nothing out of reach")
