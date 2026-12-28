extends Scenario
## M6: shoot out the ground floor of the tallest building. It must collapse
## within 16.8 s (spec v2.8 5: 14 s at most, 20 % either way), leave rubble and count as destroyed, with the debris pool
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
	while t < 18.0 and not (tower.destroyed and not tower.is_busy()):
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		_track(city)
	check(started.has(tower), "the collapse started")
	check(tower.destroyed and t <= 16.8, "the tallest building came down in %.1f s" % t)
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
	# The wall itself, and at most what its own chunk hits on the way out.
	check(other.grid.alive_count < before and other.grid.alive_count >= before - 3 and not started.has(other), "a wall shot out collapses nothing")

	city.debug_debris_storm()
	for k: int in 180:
		await get_tree().physics_frame
		_track(city)
	check(max_debris <= city.debris.cap, "debris never above the cap (peak %d / %d)" % [max_debris, city.debris.cap])
	check(max_bodies <= city.debris.cap + DebrisPool.PART_RESERVE, "active rigid bodies never above the cap (peak %d)" % max_bodies)
	check(city.debris.get_children().filter(func(n: Node) -> bool: return n is RigidBody3D).size() == city.debris.cap, "the pool made no new bodies")
	var reg: DebrisRegistry = city.debris.registry
	check(reg.records() > 0, "settled chunks stay on the map (%d)" % reg.records())
	check(reg.created == reg.active + reg.frozen + reg.baked, "no debris deleted (%d made, %d active, %d frozen, %d baked)" % [reg.created, reg.active, reg.frozen, reg.baked])
	await _plow(city)


## Spec v2 13.4: boosting into a mid-height building plows through it; a
## tower over the threshold blocks.
func _plow(city: City) -> void:
	var mech: Mech = arena.mech
	var top: float = PlowRule.max_height(mech.stats, mech.stats.boost_speed * 0.6)
	var low: Building = null
	var tall: Building = null
	for b: Building in city.buildings:
		if b.destroyed or b.is_busy() or b.intact_fraction() < 0.99 or _open_side(city, b) == Vector3.ZERO:
			continue
		if low == null and b.height() > city.low_height + 2.0 and b.height() < top - 4.0:
			low = b
		if tall == null or b.height() > tall.height():
			tall = b
	var plowed: Array[Node] = []  ## a packed street can put a low building in the way too
	Events.mech_plowed.connect(func(b: Node, _n: int) -> void: plowed.append(b))
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	var before: int = low.grid.alive_count
	await _charge(mech, pilot, low, _open_side(city, low))
	check(plowed.has(low) and low.grid.alive_count < before,
		"boosting into a %.0f m building plows through it (%d cells)" % [low.height(), before - low.grid.alive_count])
	plowed.clear()
	check(tall.height() > PlowRule.max_height(mech.stats, mech.stats.boost_speed),
		"the tallest standing building (%.0f m) is over the boost threshold (%.0f m)" % [tall.height(), PlowRule.max_height(mech.stats, mech.stats.boost_speed)])
	await _charge(mech, pilot, tall, _open_side(city, tall))
	check(not plowed.has(tall), "a %.0f m tower blocks the charge" % tall.height())


## The side (its own axes) the mech can charge `b` from, with nothing else
## standing on the way; none: zero.
func _open_side(city: City, b: Building) -> Vector3:
	var half := Vector3(b.footprint_size().x * 0.5, 0.0, b.footprint_size().y * 0.5)
	for side: Vector3 in [Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT, Vector3.LEFT]:
		var way := PackedVector2Array()
		for c: Vector2 in [Vector2(1.0, -8.0), Vector2(32.0, -8.0), Vector2(32.0, 8.0), Vector2(1.0, 8.0)]:
			var p: Vector3 = b.to_global(side * (absf(half.dot(side)) + c.x) + side.cross(Vector3.UP) * c.y)
			way.append(Vector2(p.x, p.z))
		if not city.buildings.any(func(o: Building) -> bool:
				return o != b and not o.destroyed and not Geometry2D.intersect_polygons(way, o.outline()).is_empty()):
			return side
	return Vector3.ZERO


func _charge(mech: Mech, pilot: ScriptedPilot, b: Building, side: Vector3) -> void:
	var start: Vector3 = b.to_global(side * (absf(side.x) * b.footprint_size().x * 0.5 + absf(side.z) * b.footprint_size().y * 0.5 + 24.0))
	var dir: Vector3 = (b.global_position - start) * Vector3(1.0, 0.0, 1.0)
	mech.global_position = Vector3(start.x, 0.5, start.z)
	mech.velocity = Vector3.ZERO
	mech.speed = 0.0
	mech.legs_heading = atan2(-dir.x, -dir.z)
	await wait(0.3)
	pilot.target.move = 1.0
	pilot.target.sprint = true
	pilot.press(&"boost_pressed")
	await wait(1.2)
	pilot.target.move = 0.0
	pilot.target.sprint = false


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
