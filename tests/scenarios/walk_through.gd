extends Scenario
## User request: whatever the kaiju or the mech runs into breaks, and neither
## is ever inside it, not for one frame. The kaiju fights its way through rows
## of buildings to the mech, then the mech walks and dashes through houses, a
## block of flats and into a tower. After every physics frame no ball of any
## limb (Contact) may overlap a live cell, a stump, a car or a lamp post.

const DEEP: float = 0.25  ## m of overlap that counts

var frames: int = 0
var inside: Dictionary[String, int] = {}  ## who in what -> frames
var _ball := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func run() -> void:
	timeout_sec = 200.0
	GameState.god_mode = true
	_query.shape = _ball
	_query.collision_mask = Layers.PROPS
	var city: City = arena.city
	var monster: Monster = arena.monster
	var mech: Mech = arena.mech
	var rows: Array[Building] = []
	for k: int in 3:
		for x: float in [-26.0, 26.0]:
			rows.append(_add(city, ["residential", "house", "office"][k], 8, [6, 2, 8][k], 4, Vector3(x, 0.0, -20.0 - 42.0 * k)))
	mech.global_position = Vector3(0.0, 0.5, 60.0)
	monster.global_position = Vector3(0.0, 0.0, -190.0)
	var before: int = _cells(rows)
	await _watch(monster, 14.0)
	check(_cells(rows) < before, "the kaiju broke %d of %d cells on its way" % [before - _cells(rows), before])
	_judge("the kaiju")

	monster.ai.frozen = true
	monster.global_position = Vector3(0.0, 0.0, 700.0)
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	var way: Array[Building] = [_add(city, "house", 4, 2, 3, Vector3(0.0, 0.0, 180.0)), _add(city, "residential", 6, 5, 4, Vector3(0.0, 0.0, 130.0)),
		_add(city, "tower_stone", 6, 24, 6, Vector3(0.0, 0.0, 50.0))]
	before = _cells(way)
	mech.global_position = Vector3(0.0, 0.5, 235.0)
	mech.legs_heading = 0.0
	mech.input.move = 1.0
	await _watch(mech, 7.0)
	var came: float = mech.global_position.z
	check(came < 110.0, "the mech walked through house and flats (z %.0f)" % came)
	for k: int in 3:
		pilot.press(&"boost_pressed", true)
		await _watch(mech, 1.0)
	mech.input.turn = 1.0  # and swings its guns through what is left
	await _watch(mech, 4.0)
	check(_cells(way) < before, "it broke %d of %d cells" % [before - _cells(way), before])
	_judge("the mech")


func _judge(who: String) -> void:
	check(inside.is_empty(), "%s was never inside anything in %d frames %s" % [who, frames, inside])
	inside.clear()
	frames = 0


func _watch(body: Node3D, secs: float) -> void:
	var t: float = 0.0
	while t < secs:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		frames += 1
		_look(body)


func _look(body: Node3D) -> void:
	var contact: Contact = body.get(&"contact")
	if contact == null:
		return
	for l: Contact.Limb in contact.limbs:
		if not is_instance_valid(l.node) or (l.node.get_parent() is Area3D and (l.node.get_parent() as Area3D).collision_layer == 0):
			continue
		var xf: Transform3D = l.node.global_transform
		var r: float = l.radius * xf.basis.x.length() - DEEP
		var who: String = "%s/%s" % [l.node.get_parent().name, l.node.name]
		for ball: Vector3 in l.balls:
			var p: Vector3 = xf * ball
			for b: Building in arena.city.buildings:
				if is_instance_valid(b) and not b.destroyed and Vector2(b.global_position.x - p.x, b.global_position.z - p.z).length() < b.footprint_size().length() * 0.5 + r and p.y - r < b.height() + 5.0:
					_in(b, p, r, body.global_position.y + 1.5 if b.collision_layer == Layers.BUILDINGS else -INF, who)
			_ball.radius = r
			_query.transform.origin = p
			for hit: Dictionary in body.get_world_3d().direct_space_state.intersect_shape(_query, 4):
				_note(who, "a prop %s" % (hit["collider"] as Prop).stats.resource_path.get_file())


func _in(b: Building, p: Vector3, r: float, floor_y: float, who: String) -> void:
	var g: BuildingGrid = b.grid
	var o: Vector3 = b.to_local(p)
	var lo: Vector3i = g.cell_of(o - Vector3.ONE * r)
	var hi: Vector3i = g.cell_of(o + Vector3.ONE * r)
	for y: int in range(maxi(lo.y, 0), mini(hi.y, g.ny - 1) + 1):
		if b.global_position.y + g.cell.y * float(y + 1) < floor_y:
			continue
		for z: int in range(maxi(lo.z, 0), mini(hi.z, g.nz - 1) + 1):
			for x: int in range(maxi(lo.x, 0), mini(hi.x, g.nx - 1) + 1):
				var i: int = g.idx(x, y, z)
				if g._box_distance(i, o) > r:
					continue
				if g.is_alive(i):
					_note(who, "a %s cell" % b.archetype.kit)
				elif b.wreck != null and b.wreck.stands(i):
					var s: Wreckage.Standing = b.wreck._standing[i]
					for f: int in s.piece.at.size():
						if ((s.low >> f & 1) if f < 24 else (s.high >> (f - 24) & 1)) and (s.xf * (s.piece.at[f] * b.wreck.fit)).distance_to(o) < r:
							_note(who, "a %s stump" % b.archetype.kit)
							break


func _note(who: String, what: String) -> void:
	inside[who + " in " + what] = inside.get(who + " in " + what, 0) + 1


func _cells(list: Array[Building]) -> int:
	return list.reduce(func(n: int, b: Building) -> int: return n + b.grid.alive_count, 0)


func _add(city: City, arch: String, nx: int, ny: int, nz: int, pos: Vector3) -> Building:
	var b := Building.new()
	city.add_child(b)
	b.setup({"archetype": load("res://data/city/building_archetype_%s.tres" % arch), "pos": pos,
		"nx": nx, "ny": ny, "nz": nz, "seed": 7}, city.layout, city)
	city.buildings.append(b)
	return b
