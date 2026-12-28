extends GutTest
## Spec v2.8 6 and 12.7 (rooms) and the user's people in the buildings.

const HOUSES: PackedStringArray = ["residential", "office", "warehouse", "shed", "house", "cottage", "tower_glass", "tower_stone", "tower_fins", "landmark"]

var city: City
var b: Building


func before_each() -> void:
	WorkScheduler.enabled = false
	GameState.city = null
	city = City.new()
	add_child_autofree(city)
	city.build_streamed(null, 9)
	city.occupants.set_process(false)
	var ground := StaticBody3D.new()
	var plane := CollisionShape3D.new()
	plane.shape = WorldBoundaryShape3D.new()
	ground.collision_layer = Layers.WORLD
	ground.add_child(plane)
	city.add_child(ground)


func after_each() -> void:
	WorkScheduler.enabled = true


func _put_up(kind: String, record: Dictionary = {}, floors: int = 8) -> void:
	b = Building.new()
	city.add_child(b)
	var spec: Dictionary = {"archetype": load("res://data/city/building_archetype_%s.tres" % kind), "pos": Vector3.ZERO, "nx": 5, "nz": 4, "ny": floors, "seed": 5, "rot": 0.0}
	if not record.is_empty():
		spec["record"] = record
	b.setup(spec, city.layout, city)
	city.join(b)
	await wait_physics_frames(3)


func _hit(damage: float, radius: float, at: Vector3) -> void:
	var info := DamageInfo.make(damage, DamageInfo.Type.EXPLOSIVE, at, Vector3.FORWARD, null)
	info.radius = radius
	b.take_hit(info, b)
	for k: int in 20:
		b._probed_physics_process(1.0 / 60.0)


## Lets the people go on for `sec` s.
func _live_on(sec: float) -> void:
	for k: int in roundi(sec * 20.0):
		GameState.shader_time += 0.05
		city.occupants._probed_process(0.05)
		if is_instance_valid(b):
			b._probed_physics_process(0.05)


func test_people_live_in_every_type_of_building() -> void:
	for kind: String in HOUSES:
		await _put_up(kind, {}, 2 if kind in ["house", "cottage", "shed"] else 8)
		var n: int = 0
		for i: int in b.grid.size():
			n += int(b.who_in(i) > 0)
			assert_between(b.room_of(i) & 127, 0, 71)
		assert_gt(n, 0, kind)
		b.free()


func test_a_breach_shows_the_rooms_and_only_those() -> void:
	await _put_up("residential")
	assert_eq(b._rooms.size(), 0, "a whole building builds none")
	var seen: Dictionary[int, int] = {}  # what room each window showed
	for i: int in b.grid.size():
		seen[i] = (floori(-1.0 - b._behind(i, 0)) & 127)
	_hit(300.0, 7.0, Vector3(0.0, 14.0, b.footprint_size().y * 0.5))
	assert_between(b._rooms.size(), 3, Building.MOST_ROOMS)
	var n: int = b.grid.size()
	var standing: int = 0
	for i: int in b._rooms:
		if b.wreck.stands(i + 2 * n):
			standing += 1
			assert_true(b.grid.is_alive(i), "no room without its cell")
			var s: Wreckage.Standing = b.wreck._standing[i + 2 * n]
			assert_true(s.piece == FractureSet.piece(b.wreck.kit, BuildingArchetype.ROOMS[seen[i] >> 3], (seen[i] & 127) % FractureSet.VARIANTS), "the kind of room its window showed")
			assert_almost_eq(s.look, ((seen[i] & 7) + b._lamp(i)) / 8.0, 0.002, "its colours and its lamp too")
	assert_gt(standing, 0)
	var saved: Dictionary = b.record()
	b.free()
	await _put_up("residential", saved)
	var again: int = 0
	for i: int in b._rooms:
		again += int(b.wreck.stands(i + 2 * n))
	assert_eq(again, standing, "saved with the map")


func test_what_stands_in_a_room_falls_with_its_floor() -> void:
	await _put_up("residential")
	_hit(300.0, 7.0, Vector3(0.0, 14.0, b.footprint_size().y * 0.5))
	var n: int = b.grid.size()
	var i: int = -1
	for k: int in b._rooms:
		if b.wreck.stands(k + 2 * n):
			i = k
	assert_gt(i, -1, "a room stands open")
	b.collapse(PackedInt32Array(range(n)))
	for k: int in 60:
		b._probed_physics_process(1.0 / 60.0)
	assert_false(b.wreck.stands(i + 2 * n))
	assert_true(b.wreck._batches.keys().any(func(k: String) -> bool: return k.get_slice(":", 0) in BuildingArchetype.ROOMS), "it lies in the rubble")


func test_a_fall_hurts_by_its_height() -> void:
	assert_eq(Occupants.harm(1.0), 0.0)
	assert_between(Occupants.harm(3.0), 0.2, 0.4)
	assert_between(Occupants.harm(6.5), 0.5, 0.8)
	assert_gt(Occupants.harm(12.0), 1.0)


func test_out_of_a_whole_building_they_take_the_stairs() -> void:
	await _put_up("residential")
	assert_true(range(b.grid.size()).any(func(i: int) -> bool: return b.who_in(i) >= 4), "somebody is at home")
	b.alarm()
	_live_on(Building.EMPTY + 2.0)
	assert_eq(city.occupants.jumped, 0, "nobody jumps while nothing is lost or burns")
	assert_eq(b._open.size(), 0)
	assert_false(range(b.grid.size()).any(func(i: int) -> bool: return b.who_in(i) > 0), "by then all have left")


func test_people_open_their_windows_and_jump() -> void:
	await _put_up("residential")
	city.occupants._rng.seed = 3
	_hit(400.0, 11.0, Vector3(0.0, 24.0, b.footprint_size().y * 0.5))
	assert_lt(b.alarmed_at, 1.0e8, "they know")
	var before: int = city.occupants.jumped
	_live_on(30.0)
	assert_gt(b._open.size(), 0, "windows pushed open")
	assert_gt(city.occupants.jumped, before)
	assert_gt(city.occupants.remains.count(StreetRemains.Kind.BODY), 0, "from up there most die")
	gut.p("%d opened, %d jumped, %d dead" % [b._open.size(), city.occupants.jumped, city.occupants.remains.count(StreetRemains.Kind.BODY)])
	var left: int = b._left.size()
	var saved: Dictionary = b.record()
	b.free()
	await _put_up("residential", saved)
	assert_eq(b._left.size(), left)
	assert_false(range(b.grid.size()).any(func(i: int) -> bool: return b.who_in(i) > 0), "nobody is back home when the map comes back")


func test_who_is_thrown_at_a_wall_bounces_off_it_and_never_jumps_in_the_air() -> void:
	await _put_up("residential")
	var o: Occupants = city.occupants
	var p := Occupants.Person.new()
	p.at = o.to_local(b.global_position + Vector3(0.0, 24.0, b.footprint_size().y * 0.5 + 12.0))
	o.people.append(p)
	o._fall(p, Vector3(0.0, 3.0, -14.0))
	assert_ne(p.wall, Vector3.ZERO, "the wall is in his way")
	var was: Vector3 = p.at
	var bumps: int = 0
	while p.does == Occupants.Does.FALLS and p in o.people:
		o._probed_process(1.0 / 60.0)
		var t: float = o.clock - p.since
		var now: Vector3 = p.at + p.vel * t + Vector3.DOWN * 0.5 * Occupants.PULL * t * t if p in o.people and p.does == Occupants.Does.FALLS else p.at
		assert_lt(now.distance_to(was), 1.2, "at %s" % now)
		was = now
		bumps = maxi(bumps, p.bumps)
	assert_gt(bumps, 0)
	assert_lt(was.y, 2.0, "and he comes down at its foot")


func test_who_lost_a_limb_and_lives_bleeds_to_death() -> void:
	await _put_up("residential")
	var o: Occupants = city.occupants
	var z: float = b.footprint_size().y * 0.5 + 15.0
	o.maim(PackedFloat32Array([0.0, 0.0, 7.0, 0.0, 0.0, 3.0, 0.0, 0.0, 0.0, 0.0, 2.0, z]))
	assert_eq(o.remains.count(StreetRemains.Kind.LIMB), 1)
	_live_on(4.0)
	assert_eq(o.people.size(), 1, "he lives on")
	assert_eq(o.remains.count(StreetRemains.Kind.BODY), 0)
	_live_on(60.0)
	assert_eq(o.people.size(), 0)
	assert_eq(o.remains.count(StreetRemains.Kind.BODY), 1, "he lies there for good")


func test_who_falls_to_a_roof_that_is_gone_falls_on() -> void:
	await _put_up("residential")
	var o: Occupants = city.occupants
	var p: Occupants.Person = o._person(b, 0, 0)
	p.at = o.to_local(b.global_position + Vector3.UP * (b.height() + 6.0))
	o._fall(p, Vector3.ZERO)
	assert_same(p.on, b)
	var roof: float = p.lands.y
	b.free()
	await wait_physics_frames(2)
	o.clock = p.until + 0.1
	assert_true(o._lands(p))
	assert_eq(p.does, Occupants.Does.FALLS)
	assert_lt(p.lands.y, roof - 10.0, "down to the ground")
	assert_gt(p.top, roof + 4.0, "and it hurts from where he began")


func test_a_blast_kills_who_is_in_the_rooms_it_breaks() -> void:
	await _put_up("office")
	_hit(1600.0, 14.0, Vector3(0.0, 14.0, b.footprint_size().y * 0.5))
	assert_true(city.occupants.people.any(func(p: Occupants.Person) -> bool: return p.harm >= 1.0 and p.does == Occupants.Does.FALLS), "thrown out of it")
	_live_on(1.0)
	await wait_physics_frames(3)
	_live_on(8.0)
	var lie: int = city.occupants.people.filter(func(p: Occupants.Person) -> bool: return p.harm >= 1.0 and p.does == Occupants.Does.LIES).size()
	assert_gt(city.occupants.remains.count(StreetRemains.Kind.BODY) + lie, 0, "in the street, or on a floor below")


func test_there_are_never_more_than_can_be_drawn() -> void:
	for k: int in 3:
		await _put_up("tower_glass", {}, 24)
		b.collapse(PackedInt32Array(range(b.grid.size())))
		_live_on(0.5)
	assert_lte(city.occupants.people.size(), Occupants.ROOM)
	_live_on(12.0)
	assert_eq(city.occupants._mm.visible_instance_count, city.occupants.people.size())
