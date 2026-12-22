extends Scenario
## M19: the biome mechanics live in the arena. Mountains: a blast by a snow
## slab sets off an avalanche. Tundra: blasts and heavy steps break the
## lake ice and its water slows the mech. Volcanic: a vent warns over comms,
## erupts and grows its lava pool, which burns the mech. Dam: blasts breach
## the dam, the valley floods, the water slows and hurts the mech and puts
## the fires out.

const ARENA: String = "res://scenes/arena/arena.tscn"


func _init() -> void:
	scene_path = ""


func run() -> void:
	timeout_sec = 300.0
	await _mountains()
	await _tundra()
	await _volcanic()
	await _dam()


func _arena(id: StringName) -> BiomeWorld:
	if arena:
		arena.queue_free()
		await get_tree().physics_frame
	arena = (load(ARENA) as PackedScene).instantiate() as Arena
	arena.play_intro = false
	arena.biome = BiomeDef.get_def(id)
	add_child(arena)
	await get_tree().physics_frame
	arena.monster.ai.frozen = true
	return GameState.biome


func _blast(at: Vector3, radius: float, damage: float, mask: int = 0) -> void:
	Combat.explode(arena.get_world_3d().direct_space_state, at, radius, DamageInfo.make(damage, DamageInfo.Type.KINETIC, at, Vector3.DOWN, null), mask)


func _mountains() -> void:
	var w: BiomeWorld = await _arena(&"mountains")
	check(w != null and w.sim.features["slabs"].size() > 0, "mountains: peaks with snow slabs")
	var slab: Vector3 = w.sim.features["slabs"][0]["pos"]
	var awake: int = DebugOverlay.awake_rigid_bodies()
	_blast(slab + Vector3.UP * 3.0, 8.0, w.def.avalanche_force * 0.4)
	await wait(0.2)
	check(w.sim.released[0] == 0, "a small blast leaves the slab")
	_blast(slab + Vector3.UP * 3.0, 8.0, w.def.avalanche_force * 2.0)
	await wait(0.3)
	check(w.sim.released[0] == 1, "a big blast by it sets it off")
	check(DebugOverlay.awake_rigid_bodies() >= awake + floori(w.def.avalanche_chunks / 2.0), "it slides as chunks (%d bodies)" % DebugOverlay.awake_rigid_bodies())


func _tundra() -> void:
	var w: BiomeWorld = await _arena(&"tundra")
	var lake: Rect2 = w.sim.features["lakes"][0]
	var at := Vector3(lake.get_center().x, 0.0, lake.get_center().y)
	arena.mech.global_position = at + Vector3.UP
	await wait(1.0)
	var before: float = arena.mech.mobility_mult()
	var c: Vector2i = w.sim.cell_at(Vector2(at.x, at.z))
	for k: int in 4:
		_blast(at, 6.0, w.def.ice_hp * 0.4)
	await wait(0.5)
	check(w.sim.state(w.sim.ice[c.x][c.y]) == BiomeSim.Ice.BROKEN, "tundra: blasts break the ice under the mech")
	check(arena.mech.mobility_mult() < before * 0.7, "the icy water slows it (%.2f -> %.2f)" % [before, arena.mech.mobility_mult()])
	var step := Vector3(lake.position.x + 4.0, 0.0, lake.position.y + 4.0)
	var s: Vector2i = w.sim.cell_at(Vector2(step.x, step.z))
	for k: int in 4:
		Events.monster_footstep.emit(step, 1.5)
	check(w.sim.state(w.sim.ice[s.x][s.y]) != BiomeSim.Ice.WHOLE, "the monster's heavy steps crack it")


func _volcanic() -> void:
	var w: BiomeWorld = await _arena(&"volcanic")
	var vent: Vector2 = w.sim.features["vents"][0]
	for v: int in w.sim.next_eruption.size():
		w.sim.next_eruption[v] = 1000.0
	w.sim.next_eruption[0] = w.def.eruption_warning + 1.0
	var lava0: float = w.sim.lava[0]
	arena.mech.global_position = Vector3(vent.x + lava0 - 3.0, 1.0, vent.y)
	var said: Array[String] = []
	Events.comms.connect(func(text: String, _d: float) -> void: said.append(text))
	var blasts: Array[Vector3] = []
	Events.explosion.connect(func(pos: Vector3, _r: float, _dmg: float) -> void: blasts.append(pos))
	var hurt: float = float(GameState.stats["damage_taken"])
	await wait(1.5)
	check(said.any(func(t: String) -> bool: return t.contains("vent")), "volcanic: comms warn of the eruption")
	check(blasts.is_empty(), "nothing yet")
	await wait(w.def.eruption_warning + 0.5)
	check(blasts.any(func(p: Vector3) -> bool: return Vector2(p.x, p.z).distance_to(vent) < 1.0), "the vent erupts")
	check(w.sim.lava[0] > lava0, "its lava pool grows (%.0f -> %.0f m)" % [lava0, w.sim.lava[0]])
	check(float(GameState.stats["damage_taken"]) > hurt, "the lava and the blast burn the mech (%.0f)" % (float(GameState.stats["damage_taken"]) - hurt))


func _dam() -> void:
	var w: BiomeWorld = await _arena(&"dam")
	check(w.dam != null, "dam: the dam stands at the north end")
	arena.city.start_fire(Vector3(60.0, 0.0, 60.0), 6.0, 300.0)
	var shots: int = 0
	while not w.sim.breached and shots < 80:
		_blast(w.dam.global_position + Vector3(float(shots % 10) * 26.0 - 117.0, 4.0 + float(shots / 10.0) * 4.0, 0.0), 14.0, 4000.0, Layers.BUILDINGS)
		shots += 1
		await get_tree().physics_frame
	check(w.sim.breached, "blasts breach the dam (%d)" % shots)
	arena.mech.global_position = Vector3(0.0, 1.0, 100.0)
	await wait(1.0)
	var before: float = arena.mech.mobility_mult()
	var hurt: float = float(GameState.stats["damage_taken"])
	await wait(w.def.flood_rise * 0.7)
	check(w.sim.flood_level() > w.def.flood_depth * 0.5, "the valley floods (%.1f m)" % w.sim.flood_level())
	check(arena.mech.mobility_mult() < before * 0.85, "the water slows the mech (%.2f -> %.2f)" % [before, arena.mech.mobility_mult()])
	check(float(GameState.stats["damage_taken"]) > hurt, "and batters it")
	# Fires the flood reaches (burning buildings elsewhere may start new ones).
	var wet: Array[Fire] = arena.city.fires().filter(func(f: Fire) -> bool: return w.sim.water_depth(f.global_position) > 0.0)
	check(wet.is_empty(), "the flood puts the fires out (%d still burn in it)" % wet.size())
