extends Scenario
## M7: the monster charges through a low building in its path. Every cell in
## its corridor over the ground floor is destroyed, not all of the ground floor's far ends are, and
## nothing stops or stuns it (concrete: a low steel hall would come down whole, Building._gives_way). Then a tall building met at full speed stops
## and stuns it before it gets through. Last, the phase 2 transition smashes
## the nearest building and sets the arena burning.

var staggers: int = 0


func run() -> void:
	timeout_sec = 120.0
	GameState.god_mode = true
	var monster: Monster = arena.monster
	var city: City = arena.city
	var charge: AttackStats = null
	for a: AttackStats in monster.stats.attacks:
		if a.id == &"charge":
			charge = a
	Events.monster_staggered.connect(func(_c: bool) -> void: staggers += 1)

	var low: Building = _add(city, "residential", 12, 4, 3, Vector3(0.0, 0.0, 40.0))
	check(low.collision_layer == Layers.LOW_BUILDINGS, "the first building is low (%.0f m)" % low.height())
	while monster.ai.brain.state != MonsterBrain.State.REPOSITION:
		await get_tree().physics_frame
	monster.ai.brain.force_attack(charge)
	await _charge_over(monster)
	var g: BuildingGrid = low.grid
	var corridor: int = 0
	var left: int = 0
	var sides: int = 0
	var standing: int = 0
	for i: int in g.size():
		var c: Vector3 = g.center(i)
		if absf(c.x) <= 5.0:
			corridor += 1
			left += int(g.is_alive(i) and g.coords(i).y > 0)  # a ground cell can stand between its legs
		elif absf(c.x) >= 20.0 and g.coords(i).y == 0:
			sides += 1
			standing += int(g.is_alive(i))
	check(corridor > 0 and left == 0, "the charge destroyed its corridor (%d of %d cells left above the ground floor)" % [left, corridor])
	check(standing * 3 >= sides and sides > 0, "not all of the far ends fell to its arms and tail (%d of %d ground cells)" % [standing, sides])
	check(staggers == 0, "a low building does not stun the monster")
	check(monster.global_position.z > 60.0, "the monster went through (z %.0f)" % monster.global_position.z)

	monster.ai.frozen = true
	await wait(2.0)
	var tall: Building = _add(city, "office", 6, 8, 4, Vector3(0.0, 0.0, -20.0))
	check(tall.collision_layer == Layers.BUILDINGS, "the second building is tall (%.0f m)" % tall.height())
	monster.global_position = Vector3(0.0, 0.0, -110.0)
	monster.rotation.y = PI
	monster.ai.frozen = false
	monster.ai.brain.force_attack(charge)
	await _charge_over(monster)
	check(staggers >= 1, "a tall building met at full speed stuns the monster")
	check(monster.global_position.z < -20.0, "and stops it (z %.0f)" % monster.global_position.z)

	while tall.is_busy():
		await get_tree().physics_frame
	var fires: int = city.fire_count()
	var target: Array = [null, 0]  ## nearest standing building when phase 2 starts, its cells
	Events.phase_changed.connect(func(_o: int, _n: int) -> void:
		var best: float = monster.stats.transition_smash_range
		for b: Building in city.buildings:
			var d: float = Vector2(b.global_position.x - monster.global_position.x, b.global_position.z - monster.global_position.z).length()
			if d < best and not b.destroyed and b.grid.alive_count > 0:
				best = d
				target[0] = b
				target[1] = b.grid.alive_count)
	monster.debug_next_phase()
	var t: float = 0.0
	while GameState.phase < 2 and t < 15.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	await wait(0.5)
	check(GameState.phase == 2, "phase 2 began")
	var hit: Building = target[0]
	check(hit != null and hit.grid.alive_count < int(target[1]), "the transition smashed the nearest building (%d -> %d cells)" % [int(target[1]), hit.grid.alive_count if hit else 0])
	var expect: int = mini(fires + city.layout.phase_fires, city.layout.max_fires)
	check(city.fire_count() >= expect, "the arena started burning (%d -> %d fires)" % [fires, city.fire_count()])


## Adds a building from an archetype to the city (origin at the footprint centre).
func _add(city: City, arch: String, nx: int, ny: int, nz: int, pos: Vector3) -> Building:
	var b := Building.new()
	city.add_child(b)
	b.setup({"archetype": load("res://data/city/building_archetype_%s.tres" % arch), "pos": pos,
		"nx": nx, "ny": ny, "nz": nz, "seed": 7}, city.layout, city)
	city.buildings.append(b)
	return b


func _charge_over(monster: Monster) -> void:
	var brain: MonsterBrain = monster.ai.brain
	while brain.state == MonsterBrain.State.TELEGRAPH or brain.state == MonsterBrain.State.ATTACK:
		await get_tree().physics_frame
	await wait(0.5)
