extends Scenario
## M19: the biome mechanics live in the arena. Mountains: a blast by a snow
## slab sets off an avalanche. Tundra: blasts and heavy steps break the
## lake ice and its water slows the mech. Volcanic: a vent warns over comms,
## erupts and grows its lava pool, which burns the mech. Dam: blasts breach
## the dam, the valley floods, the water slows and hurts the mech and puts
## the fires out. A pond is a basin whose water answers what gets into it.

const ARENA: String = "res://scenes/arena/arena.tscn"


func _init() -> void:
	scene_path = ""


func run() -> void:
	timeout_sec = 300.0
	await _mountains()
	await _pond()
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


## In the mountains' first lake.
func _pond() -> void:
	var w: BiomeWorld = GameState.biome
	var rc: Rect2 = w.sim.ponds()[0]
	var mid: Vector2 = rc.get_center()
	var at := Vector3(mid.x, 0.0, mid.y)
	var top: float = w.surface(mid)
	check(top > 0.0 and w.sim.bed(mid) < -3.0, "pond: %.1f m deep in the middle" % (top - w.sim.bed(mid)))
	check(w.surface(rc.position) == -INF, "dry at its corner")
	arena.mech.global_position = at + Vector3.UP * 12.0
	await wait(2.0)
	var seen: Dictionary = VfxManager.spawned.duplicate()
	check(absf(arena.mech.global_position.y - w.sim.bed(mid)) < 0.6, "the mech stands on its bed (%.2f)" % arena.mech.global_position.y)
	check(int(seen.get(&"water_splash", 0)) > 0, "its jump in splashes")
	check(w.ripples.awake > 0.0 and w.ripples.middle.distance_to(mid) < Ripples.SLACK, "and stirs the water there")
	GameState.projectiles.fire(ProjectileManager.Kind.BULLET, at + Vector3(10.0, 20.0, 0.0), Vector3.DOWN * 200.0,
		DamageInfo.make(20.0, DamageInfo.Type.KINETIC, at, Vector3.DOWN, null), Layers.WORLD, 2.0)
	arena.city.debris.spawn(at + Vector3(-12.0, 20.0, 0.0), Vector3.ONE * 2.0, Vector3.ZERO)
	await wait(2.6)
	check(int(VfxManager.spawned.get(&"water_hit", 0)) > int(seen.get(&"water_hit", 0)), "a shot throws up a jet")
	check(int(VfxManager.spawned.get(&"water_splash", 0)) > int(seen.get(&"water_splash", 0)), "a falling block splashes")
	check(int(VfxManager.spawned.get(&"debris_dust", 0)) == int(seen.get(&"debris_dust", 0)), "and raises no dust")
	arena.city.start_fire(at, 6.0, 60.0)
	check(arena.city.fires().is_empty(), "nothing burns on it")
	var pilot := ScriptedPilot.new()
	arena.mech.set_controller(pilot)
	arena.mech.input.move = 1.0
	var slow: float = 0.0
	for k: int in 40:
		await wait(0.25)
		if w.sim.bed(BiomeWorld._v2(arena.mech.global_position)) < -3.0:
			slow = maxf(slow, arena.mech.ground_speed())
		if not rc.has_point(BiomeWorld._v2(arena.mech.global_position)):
			break
	check(arena.mech.global_position.y > -0.5 and not rc.has_point(BiomeWorld._v2(arena.mech.global_position)), "it walks out up the shore (%.1v)" % arena.mech.global_position)
	check(slow < arena.mech.stats.cruise_speed * 0.9, "wading is slower (%.0f of %.0f m/s)" % [slow, arena.mech.stats.cruise_speed])
	arena.monster.global_position = at + Vector3.UP * 8.0
	seen = VfxManager.spawned.duplicate()
	await wait(2.0)
	check(int(VfxManager.spawned.get(&"water_splash", 0)) > int(seen.get(&"water_splash", 0)) and arena.monster.body.feet()[0].y < -1.0, "a kaiju's feet splash and stand on the bed too (%.1f)" % arena.monster.body.feet()[0].y)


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
