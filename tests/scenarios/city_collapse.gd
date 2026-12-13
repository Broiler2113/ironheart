extends Scenario
## M6: shoot out the ground floor of the tallest building. It must collapse
## within 10 s, leave rubble and count as destroyed, with the debris pool
## (and every awake rigid body in the tree) never above the cap. Then a wall
## shot out of another building collapses nothing, and an F8 debris storm
## stays at the cap.

var started: Array[Node] = []
var destroyed: Array[Node] = []
var max_debris: int = 0
var max_bodies: int = 0


func run() -> void:
	timeout_sec = 120.0
	arena.monster.ai.frozen = true
	Events.building_collapse_started.connect(func(b: Node, _p: Vector3, _m: float) -> void: started.append(b))
	Events.building_destroyed.connect(func(b: Node) -> void: destroyed.append(b))
	var city: City = arena.city
	var tower: Building = city.tallest()
	var g: BuildingGrid = tower.grid
	print("city seed %d, %d buildings; tallest: %s, %.0f m" % [city.city_seed, city.buildings.size(), tower.debug_line(), tower.height()])
	for z: int in g.nz:
		for x: int in g.nx:
			var i: int = g.idx(x, 0, z)
			if g.is_alive(i):
				_shoot(tower, i)
	var t: float = 0.0
	while t < 12.0 and not (tower.destroyed and not tower.is_busy()):
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		_track(city)
	check(started.has(tower), "the collapse started")
	check(tower.destroyed and t <= 10.0, "the tallest building came down in %.1f s" % t)
	check(g.alive_count == 0, "nothing of it stands (%d cells)" % g.alive_count)
	check(tower.rubble_height > 2.0, "it left a rubble pile (%.1f m)" % tower.rubble_height)
	check(destroyed.has(tower) and int(GameState.stats["buildings_destroyed"]) >= 1, "it counts as destroyed")

	var other: Building = null
	for b: Building in city.buildings:
		if b != tower and b.archetype.kind == BuildingArchetype.Kind.TOWER and b.grid.ny >= 3:
			other = b
			break
	var wall: int = -1
	for i: int in other.grid.size():
		if other.grid.type[i] == BuildingGrid.Cell.WALL and other.grid.coords(i).y == 1:
			wall = i
			break
	var before: int = other.grid.alive_count
	_shoot(other, wall)
	await wait(1.0)
	check(other.grid.alive_count == before - 1 and not started.has(other), "a wall shot out collapses nothing")

	city.debug_debris_storm()
	for k: int in 180:
		await get_tree().physics_frame
		_track(city)
	check(max_debris <= city.debris.cap, "debris never above the cap (peak %d / %d)" % [max_debris, city.debris.cap])
	check(max_bodies <= city.debris.cap, "active rigid bodies never above the cap (peak %d)" % max_bodies)
	check(city.debris.get_child_count() == city.debris.cap, "the pool made no new bodies")


func _shoot(b: Building, i: int) -> void:
	var p: Vector3 = b.to_global(b.grid.center(i))
	Combat.hit(b, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, p, Vector3.FORWARD, null))


func _track(city: City) -> void:
	max_debris = maxi(max_debris, city.debris.active_count())
	var n: int = 0
	for b: Node in get_tree().root.find_children("*", "RigidBody3D", true, false):
		var body := b as RigidBody3D
		if body.can_process() and not body.freeze and not body.sleeping:
			n += 1
	max_bodies = maxi(max_bodies, n)
