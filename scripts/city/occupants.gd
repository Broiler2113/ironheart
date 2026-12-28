class_name Occupants
extends Node3D
## The people in the buildings (user request). Behind the panes they are
## pictures (shaders/room.gdshaderinc) of who Building.room_of says is there.
## Once a building is hit, set alight or neared by a monster (Building.alarm)
## they run to and fro and wave at the windows; the worse it gets, the more
## open one, or break it, climb out on the sill and jump. From here on they
## are the crowds' civilian (crowd.gdshader), each on a leg this script works
## out once. What the fall does goes by its height (harm()): they run on with
## the crowds, limp off, or lie there. A blast kills who is in the rooms it
## breaks and throws them out; who stands in a room laid open falls with its
## floor. The dead are StreetRemains', and bleed as all others.

enum Does { OPENS, WAITS, RUNS, FALLS, LIES, LIMPS }
enum Shape { RUNS = 1, FALLS = 4, CROUCHES, WAVES, KNEELS, LIMPS }  ## crowd.gdshader's cycles

const ROOM: int = 256  ## people out of their rooms at once
const SEEN: float = 500.0  ## m from the eye beyond which nobody is seen to jump
const TICK: float = 0.25
const EARLIEST: float = 5.0  ## s after the alarm the first are at their windows
const FRIGHT: float = 45.0  ## m from a building's wall a monster empties it
const LEAPS: int = 16  ## at once out of what falls
const SASHES: Array[StringName] = [&"apartments", &"house", &"cottage"]  ## the kits whose windows open: the others' are broken
const PULL: float = Wreckage.PULL  ## m/s2: as fast as the rubble round them


class Person:
	var does: Does = Does.WAITS
	var shape: float = 0.0
	var look: float = 0.0
	var yaw: float = 0.0
	var at: Vector3  ## his feet as this leg began, in the city's space
	var vel: Vector3
	var tumble: float = 0.0  ## rad/s
	var since: float = 0.0
	var until: float = 0.0
	var top: float = 0.0  ## where he fell from
	var lands: Vector3
	var harm: float = 0.0  ## from 1 on he is dead
	var on: Variant = null  ## the Building he stands or lies on, null: the ground
	var cell: int = -1
	var out: Vector3  ## the way to the open


var people: Array[Person] = []
var alarmed: Array[Building] = []
var remains := StreetRemains.new()
var clock: float = 0.0
var jumped: int = 0

var _city: City = null
var _mm: MultiMesh = null
var _dirty: bool = false
var _wait: float = 0.0
var _rng := RandomNumberGenerator.new()


## What a fall from `high` m does to somebody: a storey hurts, two or three
## maim, 12 m kill.
static func harm(high: float) -> float:
	return clampf((sqrt(2.0 * 9.81 * maxf(high, 0.0)) - 5.0) / 10.0, 0.0, 3.0)


func setup(city: City) -> void:
	_city = city
	_rng.seed = city.city_seed + 29
	var cfg := load("res://data/city/ambient.tres") as AmbientConfig
	var meshes: Array[Mesh] = [null, null]
	for k: int in 2:
		meshes[k] = city.ambient.herds[2 + k].mm.mesh if city.ambient else AmbientLife._people_mesh(cfg, ["", "far_"][k])
	remains.name = "Remains"
	add_child(remains)
	remains.meshes[StreetRemains.Kind.BODY] = meshes[0]
	remains.far_meshes[StreetRemains.Kind.BODY] = meshes[1]
	var node: MultiMeshInstance3D = StreetRemains.instances(meshes[0], ROOM, AABB(Vector3(-4000.0, -20.0, -4000.0), Vector3(8000.0, 420.0, 8000.0)))
	_mm = node.multimesh
	add_child(node)


func _ready() -> void:
	Events.explosion.connect(func(pos: Vector3, radius: float, _damage: float) -> void: crush(pos, radius, 9.0))
	Events.mech_footstep.connect(func(pos: Vector3, _side: int) -> void: crush(pos, 3.0))
	Events.monster_footstep.connect(func(pos: Vector3, strength: float) -> void: crush(pos, 5.0 + 6.0 * strength))
	Events.monster_landed.connect(func(pos: Vector3) -> void: crush(pos, 30.0))


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"occupants.process", probe_t0)


func _probed_process(delta: float) -> void:
	if _city.ambient and _city.ambient.sim.count() > 0:
		clock = _city.ambient._clock
	else:
		clock += minf(delta, AmbientLife.MAX_STEP)
		RenderingServer.global_shader_parameter_set(&"ambient_now", clock)
		RenderingServer.global_shader_parameter_set(&"ambient_time", GameState.shader_time)
	_wait -= delta
	if _wait <= 0.0:
		_wait = TICK
		_look_round()
	for k: int in range(people.size() - 1, -1, -1):
		if not _live(people[k]):
			people.remove_at(k)
			_dirty = true
	if _dirty:
		_draw_people()
	remains.send(4)
	remains.pour(clock)


# --- the houses ----------------------------------------------------------------------

## Building.alarm: its people know.
func warn(b: Building) -> void:
	alarmed.append(b)


## Who is frightened by what comes near, and who jumps.
func _look_round() -> void:
	var beast: Variant = GameState.monster  # it may have been freed
	if is_instance_valid(beast) and not beast.get(&"dead"):
		var p: Vector3 = (beast as Node3D).global_position
		for b: Building in _city.buildings:
			if b.alarmed_at > GameState.shader_time and b.global_position.distance_squared_to(p) < pow(FRIGHT + b.footprint_size().length() * 0.5, 2.0):
				b.alarm()
	alarmed = alarmed.filter(func(b: Variant) -> bool: return is_instance_valid(b) and (b as Building).grid.alive_count > 0)
	if _city.ambient:
		_city.ambient.houses.clear()
	var eye: Vector3 = VfxManager.blood._eye()
	for b: Building in alarmed:
		if b.global_position.distance_to(eye) > SEEN:
			continue
		var since: float = GameState.shader_time - b.alarmed_at
		if _city.ambient and since < 60.0:
			var p: Vector3 = to_local(b.global_position)
			_city.ambient.houses.append(Vector3(p.x, p.z, b.footprint_size().length() * 0.5 + 20.0))
		if since < EARLIEST or b.archetype.rooms.is_empty():
			continue
		var bad: float = despair(b)
		for k: int in ceili(b.grid.size() / 30.0):
			if _rng.randf() < bad:
				_climb_out(b, _rng.randi() % b.grid.size())


## How sure somebody in `b` is that it is the window or death.
func despair(b: Building) -> float:
	if not b.falling.is_empty():
		return 1.0
	var burns: bool = _city.fire != null and _city.fire.is_burning(Vector2(b.position.x, b.position.z))
	return clampf(3.0 * (1.0 - float(b.grid.alive_count) / maxf(b._initial, 1.0)) + 0.4 * float(burns), 0.02, 1.0)


## Whoever waves at the window of cell `i` opens it, or breaks it, and gets on the sill.
func _climb_out(b: Building, i: int) -> void:
	if people.size() >= ROOM or not b.grid.is_alive(i) or b.grid.type[i] != BuildingGrid.Cell.WALL or b._rooms.has(i) or b.who_in(i) < 4:
		return
	var p: Person = _person(b, i, b._outward(i).x)
	if p.out == Vector3.ZERO:
		return
	if b.archetype.kit in SASHES and not b._burst_windows.has(i):
		p.does = Does.OPENS
		p.until = clock + 0.8
	else:
		if not b._burst_windows.has(i):
			b._shatter(i)
			VfxManager.spawn(&"glass_shards", to_global(p.at) + Vector3.UP, p.out, 0.35)
		_perch(p)


## Out on the sill he looks down, and thinks about it.
func _perch(p: Person) -> void:
	(p.on as Building).vacate(p.cell)
	_leg(p, Does.WAITS, Shape.CROUCHES, Vector3.ZERO, _rng.randf_range(0.5, 3.0) * (1.5 - despair(p.on as Building)))


## A room is laid open towards `side` (of BuildingGrid.DIRS): who is in it stands there.
func expose(b: Building, i: int, side: int) -> void:
	if b.vacate(i) == 0 or people.size() >= ROOM:
		return
	var p: Person = _person(b, i, side)
	p.at -= p.out * _rng.randf_range(0.6, 2.4)
	_leg(p, Does.WAITS, [Shape.KNEELS, Shape.CROUCHES, Shape.WAVES][_rng.randi() % 3], Vector3.ZERO, _rng.randf_range(2.0, 12.0))


## Cell `i` is blown away: so is who was in it, at `vel`.
func blown(b: Building, i: int, vel: Vector3) -> void:
	if b.vacate(i) == 0 or people.size() >= ROOM:
		return
	var p: Person = _person(b, i, b._outward(i).x)
	p.harm = 1.0
	var v: Vector3 = vel.limit_length(16.0) * _rng.randf_range(0.6, 1.1)
	VfxManager.squirt(to_global(p.at) + Vector3.UP, v * 0.8 + Vector3.UP * 2.0, StreetRemains.HOLDS * 0.15, 2.5, 0.1)
	_fall(p, v)


## `cells` of `b` begin to fall: some get out before they strike, at once.
func bail(b: Building, cells: PackedInt32Array) -> void:
	if b.archetype.rooms.is_empty() or b.global_position.distance_to(VfxManager.blood._eye()) > SEEN:
		return
	var n: int = 0
	for k: int in mini(cells.size(), LEAPS * 8):
		var i: int = cells[_rng.randi() % cells.size()]
		if n >= LEAPS or people.size() >= ROOM or b._part[i] not in Building.LIT or b._main[i] < 0 or b.who_in(i) == 0:
			continue
		var p: Person = _person(b, i, b._outward(i).x)
		b.vacate(i)
		b._shatter(i)
		n += 1
		_leg(p, Does.WAITS, Shape.CROUCHES, Vector3.ZERO, _rng.randf() * 1.4)


## `cells` of a building came down round `at` (world), `half` m wide: who was in them.
func bury(at: Vector3, half: Vector2, cells: int) -> void:
	for k: int in mini(ceili(cells / 10.0), 6):
		var a: float = _rng.randf() * TAU
		var from: Vector3 = at + Vector3(cos(a) * (half.x + 3.0), 0.0, sin(a) * (half.y + 3.0)) * _rng.randf_range(0.5, 1.15)
		var hit: Dictionary = VfxManager.ray(from + Vector3.UP * 30.0, from + Vector3.DOWN * 5.0)
		if not hit.is_empty() and not hit["collider"] is Building:
			var p := Person.new()
			p.look = _look()
			p.at = to_local(hit["position"])
			_dies(p, Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(1.0, 6.0), false)


# --- the people ----------------------------------------------------------------------

## Whoever is in cell `i`, at its edge on the `side` (of BuildingGrid.DIRS; -1: none).
func _person(b: Building, i: int, side: int) -> Person:
	var p := Person.new()
	p.on = b
	p.cell = i
	p.look = _look()
	var out := Vector3.ZERO if side < 0 else Vector3(BuildingGrid.DIRS[side].x, 0.0, BuildingGrid.DIRS[side].y)
	var c: Vector3 = b.grid.cell
	var beside: float = 0.4 if side >= 0 and b.archetype.kit in SASHES else _rng.randf_range(-1.6, 1.6)
	p.at = to_local(b.to_global(b.grid.center(i) + out * (c.x * 0.5 - 0.1) + Vector3(-out.z, 0.0, out.x) * -beside + Vector3.DOWN * c.y * 0.3))
	p.out = global_basis.inverse() * b.global_basis * out
	p.yaw = atan2(p.out.x, p.out.z)
	p.since = clock
	people.append(p)
	_dirty = true
	return p


func _look() -> float:
	return floorf(_rng.randf() * AmbientSim.STYLES) + _rng.randf() * 0.9


func _leg(p: Person, does: Does, shape: float, vel: Vector3, time: float) -> void:
	p.does = does
	p.shape = shape
	p.vel = vel
	p.tumble = 0.0
	p.since = clock
	p.until = clock + time
	_dirty = true


## He lets go at `v`, and where he comes down is worked out now.
func _fall(p: Person, v: Vector3) -> void:
	_leg(p, Does.FALLS, Shape.FALLS, v, 0.0)
	p.top = p.at.y
	var left: Building = p.on as Building if is_instance_valid(p.on) else null
	p.on = null
	var was: Vector3 = p.at
	for k: int in 24:
		var t: float = (k + 1) * 0.35
		var to: Vector3 = p.at + v * t + Vector3.DOWN * 0.5 * PULL * t * t
		var hit: Dictionary = VfxManager.ray(to_global(was), to_global(to))
		if not hit.is_empty():
			p.lands = to_local(hit["position"])
			if absf((hit["normal"] as Vector3).y) < 0.5:  # a wall: down along it
				var off: Vector3 = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * 0.5
				hit = VfxManager.ray(off, off + Vector3.DOWN * 400.0)
				p.lands = to_local(hit["position"]) if not hit.is_empty() else p.lands
				p.vel.x = 0.0
				p.vel.z = 0.0
			p.on = hit.get("collider") as Building
			break
		was = to
		p.lands = to
	if p.on == null and left != null and left.wreck != null:
		p.lands.y += 0.3  # on the rubble, not in it
	var drop: float = p.at.y - p.lands.y
	p.until = clock + (v.y + sqrt(maxf(v.y * v.y + 2.0 * PULL * drop, 0.0))) / PULL
	p.tumble = _rng.randf_range(-1.0, 1.0) * (4.0 if p.harm >= 1.0 else 0.25 * minf(drop, 12.0))
	if p.vel.x == 0.0 and p.vel.z == 0.0:
		p.at = Vector3(p.lands.x, p.at.y, p.lands.z)


## Whether he is still ours: what he does next once a leg is over.
func _live(p: Person) -> bool:
	var house: Building = p.on as Building if is_instance_valid(p.on) else null
	if p.does == Does.OPENS:
		if house == null or not house.grid.is_alive(p.cell) or house._rooms.has(p.cell):
			return false
		house.open_window(p.cell, clampi(ceili((1.0 - (p.until - clock) / 0.8) * 8.0), 1, 8))
		if clock >= p.until:
			_perch(p)
		return true
	if p.does in [Does.WAITS, Does.LIES, Does.RUNS] and p.cell >= 0 and (house == null or not house.grid.is_alive(p.cell)):  # his floor is gone
		p.cell = -1
		if p.does == Does.RUNS:
			p.at += p.vel * (clock - p.since)
		_fall(p, p.out * _rng.randf_range(0.5, 2.5) + Vector3.DOWN)
		return true
	if clock < p.until:
		return true
	match p.does:
		Does.WAITS:
			var edge: float = 0.0
			if house != null:
				var from: Vector3 = house.to_local(to_global(p.at)) - house.grid.center(p.cell)
				edge = house.grid.cell.x * 0.5 - 0.1 - from.dot(house.global_basis.inverse() * global_basis * p.out)
			if p.out == Vector3.ZERO or (house != null and house.grid.coords(p.cell).y > 2 and _rng.randf() > despair(house) + 0.05 and p.shape != Shape.CROUCHES):
				p.until = clock + _rng.randf_range(3.0, 10.0)  # he waits for help
			elif edge > 0.3:
				_leg(p, Does.RUNS, Shape.RUNS, p.out * 4.0, edge / 4.0)
			else:
				_jump(p)
		Does.RUNS:
			p.at += p.vel * (p.until - p.since)
			if p.cell >= 0:
				_jump(p)
			else:
				_leg(p, Does.WAITS, Shape.KNEELS, Vector3.ZERO, 20.0)
				p.out = Vector3.ZERO
		Does.FALLS:
			return _lands(p)
		Does.LIES:
			if p.harm >= 1.0:
				p.until = INF
			elif house != null:  # on a ledge, or the floor below: he tries again
				_leg(p, Does.WAITS, Shape.KNEELS, Vector3.ZERO, _rng.randf_range(2.0, 6.0))
			elif p.harm < 0.25:  # shaken: he runs on with the others, or away from here
				if _city.ambient and _city.ambient.sim.count() > 0:
					_city.ambient.newcomers.append([Vector2(p.at.x, p.at.z), p.look])
					return false
				_leg(p, Does.RUNS, Shape.RUNS, p.out * 5.0, 5.0)
			else:
				_leg(p, Does.LIMPS, Shape.LIMPS, p.out.rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6)) * 0.8, _rng.randf_range(5.0, 14.0))
				p.yaw = atan2(p.vel.x, p.vel.z)
		Does.LIMPS:
			p.at += p.vel * (p.until - p.since)
			_leg(p, Does.WAITS, Shape.KNEELS, Vector3.ZERO, 1.0e6)
			p.out = Vector3.ZERO
	return true


func _jump(p: Person) -> void:
	jumped += 1
	p.at += p.out * 0.6
	p.cell = -1
	_fall(p, p.out * _rng.randf_range(1.4, 3.2) + Vector3.UP * _rng.randf_range(0.6, 2.2))


func _lands(p: Person) -> bool:
	if typeof(p.on) == TYPE_OBJECT and not is_instance_valid(p.on):  # the roof he was falling to is gone: past it
		var top: float = p.top
		p.at = p.lands
		_fall(p, p.vel + Vector3.DOWN * PULL * (p.until - p.since))
		p.top = top
		return true
	var high: float = p.top - p.lands.y
	var slide: Vector3 = p.vel * Vector3(1.0, 0.0, 1.0)
	p.harm += harm(high) * _rng.randf_range(0.75, 1.25)
	p.at = p.lands
	var house: Building = p.on as Building
	if house != null:
		var c: Vector3i = house.grid.cell_of(house.to_local(to_global(p.at)) + Vector3.DOWN * 0.5)
		p.cell = house.grid.idx(clampi(c.x, 0, house.grid.nx - 1), clampi(c.y, 0, house.grid.ny - 1), clampi(c.z, 0, house.grid.nz - 1))
	if p.harm < 1.0 and high < 1.3:
		p.harm = 0.0
	if p.harm < 1.0:
		_leg(p, Does.LIES, 2.0 if p.harm > 0.25 else float(Shape.CROUCHES), Vector3.ZERO, 0.5 + 5.0 * p.harm)
		if p.harm > 0.25:
			AudioManager.play_3d(&"body_hit", to_global(p.at), 0.5)
		return true
	_dies(p, slide * 0.5, high > 9.0, house == null)
	if house != null:  # he lies on a roof: until that goes too
		_leg(p, Does.LIES, 2.0, Vector3.ZERO, INF)
		return true
	return false


## Dead, he slides on at `push` and bleeds; `burst`: he hit the ground too hard to be whole.
func _dies(p: Person, push: Vector3, burst: bool, lies: bool = true) -> void:
	var at: Vector3 = to_global(p.at)
	AudioManager.play_3d(&"body_hit", at)
	if burst:
		VfxManager.spray(&"chunk_shower", at + Vector3.UP * 0.4, Vector3.UP, 0.12)
	var yaw: float = atan2(push.x, push.z) if push.length() > 0.5 else _rng.randf() * TAU
	remains.lay(PackedFloat32Array([yaw, 0.0, p.look, p.at.x, push.x, push.z, clock, p.at.y, float(burst), 0.0, 2.0, p.at.z]), p.at.y, lies)


## Whoever of them is within `radius` of `at` (world) dies, thrown off at `push` m/s.
func crush(at: Vector3, radius: float, push: float = 0.0) -> void:
	var from: Vector3 = to_local(at)
	for k: int in range(people.size() - 1, -1, -1):
		var p: Person = people[k]
		var off: Vector3 = p.at + (p.vel * (clock - p.since) if p.does in [Does.RUNS, Does.LIMPS] else Vector3.ZERO) - from
		if p.does in [Does.OPENS, Does.FALLS] or p.harm >= 1.0 or off.length() > radius:
			continue
		p.harm = 1.0
		if push > 0.0:
			p.at = from + off
			p.cell = -1
			_fall(p, (off.normalized() + Vector3.UP * 0.6) * push * _rng.randf_range(0.5, 1.2))
		else:
			_dies(p, Vector3.ZERO, true)
			people.remove_at(k)
			_dirty = true


func _draw_people() -> void:
	_dirty = false
	var data := PackedFloat32Array()
	var n: int = 0
	for p: Person in people:
		if p.does != Does.OPENS:
			n += 1
			data.append_array([p.yaw, 0.0, p.look, p.at.x, p.vel.x, p.vel.z, p.since, p.at.y, p.vel.y, p.tumble, p.shape, p.at.z])
	data.resize(ROOM * 12)
	_mm.buffer = data
	_mm.visible_instance_count = n
