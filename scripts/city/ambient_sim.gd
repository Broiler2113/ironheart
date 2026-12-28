class_name AmbientSim
extends RefCounted
## Spec v2.3 4.4 ambient life as data: the cars and people on the streets
## round the player. No nodes, and nothing shared while it steps: AmbientLife
## runs it on a worker thread and draws it.
##
## Calm, cars keep to their lanes, their distance and the traffic lights, and
## people to the sidewalks, waiting for the lights too. What frightens them
## (`dangers`: the monster, the mechs, blasts) sends whoever is in its reach
## off, and nobody minds the rules any more: cars turn round in the road and
## race down whatever track of it is free, the wrong side and the sidewalk
## included, and jump the lights; where one is stuck its driver tries another
## way, and in the end leaves it and runs. People run down
## the road between them and leap aside, but a few drivers stop for nobody, and
## who is not quick enough then is run over. Others run into the nearest house,
## and out of the houses near the monster. All take the streets that lead best
## away, and calm down once nothing has frightened them for a while.
##
## An agent moves in legs of at most LEG s, which the GPU draws (row()), and
## is only woken to decide on the next. A car takes up a leg's velocity and
## heading over EASE s (ambient_car.gdshader draws the same curve).
##
## No car passes through another or through what lies in the road (user
## request): whoever takes up a leg looks out for all the legs under way
## (_look_out) and takes another when that one ends in something. What nobody
## avoids is a collision (_crash): a bump, or a blow that dents both and sends
## them sliding and spinning, into others too.
##
## Wrecks, abandoned cars and the dead stay for good (user request): their
## rows go to StreetRemains and the wrecks are in the living ones' way. The
## agent itself comes back out of the player's sight as somebody else, so the
## streets never run empty.

enum State { MOVING, FLEEING, GONE, WRECKED }  ## the last: a car out of its driver's hands, until it stands
enum Then { GO_ON, BOLT, HIDE, CRASH, HIT, LEAP }  ## what the end of its leg brings

const LEG: float = 2.4
const EASE: float = 0.9
const SLIDE: float = 1.5  ## and one that crashed slides and spins as long
const LONG: float = 2.3  ## m: half a car, whatever its model
const SLACK: float = 0.08  ## m left between two that touch
const BUMP: float = 5.0  ## m/s: below it a collision does no damage
const BOUNCE: float = 0.15  ## how much of its speed a blow gives back,
const GRIP: float = 0.4  ## how far bodywork takes along what scrapes it,
const TWIST: float = 2.1  ## m2: and a car's moment of inertia over its mass
const SHOCK: float = 0.2  ## s until a driver minds what suddenly brakes or slides into the way
const BODY: float = 5.0  ## m from one car's middle to the next one's, bumper to bumper,
const APART: float = 6.5  ## and standing in a queue
const BESIDE: float = 2.2  ## m apart, two cars pass each other,
const ACROSS: float = 3.6  ## and one the other's bows
const SIGHT: float = 45.0  ## m a driver sees ahead
const TURN := Vector2(6.0, 7.0)  ## m before and after its corner a turning car cuts it
const TRACK: float = 2.7  ## m between the tracks a fleeing car weighs
const BUMPER: float = 1.4  ## m from a car's middle line someone is caught by it
const FLUNG: float = 0.55  ## s a body flies or is dragged
const MAIMED: float = 0.3  ## of those at a blast's edge live on without an arm or a leg, for a while
const TRAIL: float = 30.0  ## m a car's tyres print the blood of whom it ran over
const FLAT: float = 0.35  ## how high a crushed car still is, of a whole one,
const STAMP: float = 20.0  ## m/s: and how hard a crash that sounds like
const STYLES: int = 256  ## looks a person can have
const PAINTS: int = 8  ## at most
const CELL: float = 48.0  ## m of road looked up together
const DRIFT: float = 30.0  ## m an agent gets at most from where its leg began
const SQUARE: float = 128.0  ## m: cells are found by squares of land
const SLOT: float = 0.05  ## s of the calendar
const SLOTS: int = 128


## Where another street meets a road.
class Stop:
	var at: float  ## along this road
	var road: int  ## the other one
	var there: float  ## the same place along that
	var way: float  ## how one can go on along it: 1, -1, or 0 for both
	var mouth: float  ## the side of this road it leaves on (1: right), 0 when this one ends here
	var phase: float  ## s its lights are ahead of the clock


class Road:
	var street: StreetPlan.Street
	var ends: Vector2  ## where it starts and ends, along it
	var stops: Array[Stop] = []  ## in order


## The streets of a square of land, by Street.id, and where they meet. Ids
## and cells are the same in every net, so one can take another's place at
## any time. Thread safe to make.
class Net:
	var centre: Vector2
	var roads: Dictionary[int, Road] = {}
	var squares: Dictionary[Vector2i, Array] = {}  ## the cells whose middles lie in each

	## `narrowest`: m a street must be wide to have traffic.
	func _init(plan: StreetPlan, p_centre: Vector2, half: float, narrowest: float) -> void:
		centre = p_centre
		var area: Rect2 = Rect2(centre - Vector2.ONE * half, Vector2.ONE * half * 2.0).intersection(plan.land)
		for s: StreetPlan.Street in plan.within(area)["streets"]:
			var rd := Road.new()
			rd.street = s
			rd.ends = _inside(s, area)
			var shut: Vector2 = _inside(s, plan.barred)
			if shut.x < shut.y and plan.barred.has_area():  # what is left of it on this side
				if centre.dot(s.dir) < (shut.x + shut.y) * 0.5:
					rd.ends.y = minf(rd.ends.y, shut.x)
				else:
					rd.ends.x = maxf(rd.ends.x, shut.y)
			if s.width >= narrowest and rd.ends.y - rd.ends.x > 1.0:
				roads[s.id] = rd
		for id: int in roads:
			var rd: Road = roads[id]
			for k: int in 2:
				var o: StreetPlan.Street = rd.street.over[k]
				if o == null or not roads.has(o.id) or not is_equal_approx(rd.ends[k], rd.street.crosses(o)):
					continue  # it leaves the area first
				var there: float = o.dir.dot(rd.street.point(rd.ends[k]))
				if there < roads[o.id].ends.x - 1.0 or there > roads[o.id].ends.y + 1.0:
					continue  # beyond the bar
				var phase: float = float(absi(hash([id, k])) % 1000) * 0.1
				_stop(rd, rd.ends[k], roads[o.id], there, 0.0, phase)
				_stop(roads[o.id], there, rd, rd.ends[k], 1.0 if k == 0 else -1.0, phase)
			for c: int in range(AmbientSim.cell(id, rd.ends.x), AmbientSim.cell(id, rd.ends.y) + 1):
				var middle: Vector2 = rd.street.point(AmbientSim.along(c) + CELL * 0.5)
				var key := Vector2i((middle / SQUARE).floor())
				if not squares.has(key):
					squares[key] = []
				squares[key].append(c)
		for rd: Road in roads.values():
			rd.stops.sort_custom(func(a: Stop, b: Stop) -> bool: return a.at < b.at)

	func _inside(s: StreetPlan.Street, area: Rect2) -> Vector2:
		var out := Vector2(-INF, INF)
		for n: Array in [[Vector2.RIGHT, area.end.x], [Vector2.LEFT, -area.position.x], [Vector2.DOWN, area.end.y], [Vector2.UP, -area.position.y]]:
			var slope: float = s.dir.dot(n[0])
			var room: float = float(n[1]) - (s.side * s.at).dot(n[0])
			if absf(slope) < 1e-4:
				out = out if room >= 0.0 else Vector2(1.0, 0.0)
			elif slope > 0.0:
				out.y = minf(out.y, room / slope)
			else:
				out.x = maxf(out.x, room / slope)
		if s.over[0]:
			out.x = maxf(out.x, s.crosses(s.over[0]))
		if s.over[1]:
			out.y = minf(out.y, s.crosses(s.over[1]))
		return out

	func _stop(on: Road, at: float, other: Road, there: float, way: float, phase: float) -> void:
		var s := Stop.new()
		s.at = at
		s.road = other.street.id
		s.there = there
		s.way = way
		s.mouth = signf(other.street.dir.dot(on.street.side) * way)
		s.phase = phase
		on.stops.append(s)

	## The cells whose agents may be within `radius` of `p`.
	func near(p: Vector2, radius: float) -> Array[int]:
		var out: Array[int] = []
		var reach: Vector2 = Vector2.ONE * (radius + DRIFT + CELL * 0.5 + 15.0)
		var a := Vector2i(((p - reach) / SQUARE).floor())
		var b := Vector2i(((p + reach) / SQUARE).floor())
		for x: int in range(a.x, b.x + 1):
			for y: int in range(a.y, b.y + 1):
				out.append_array(squares.get(Vector2i(x, y), []))
		return out


var cfg: AmbientConfig = null
var net: Net = null
var paved: bool = true  ## a town's streets: kerbs and traffic lights
var cars: int = 0  ## agents [0, cars) are cars, the rest people
var clock: float = 0.0
# What the main thread sets between steps:
var centre := Vector2.ZERO  ## the player: it all happens within cfg.reach of here
var view := Vector2.ZERO  ## which way the player looks: nobody appears there but far off
var share: float = 1.0  ## of the agents, how many may be about (the governor's)
var dangers: Array[Vector3] = []  ## what there is to run from: x, z and how far off (m) it frightens
# and what it finds after one:
var crashes := PackedVector3Array()  ## where cars were wrecked in it (x, z) and how hard (m/s)
var jams := PackedVector2Array()  ## and where they were held up
var new_wrecks: Array[PackedFloat32Array] = []  ## the rows of the cars that will not move again, as in `wreck_at`
var flattened := PackedInt32Array()  ## wrecks (of `wreck_at`) stepped on
var new_dead: Array[PackedFloat32Array] = []  ## the rows of those killed (8: 1 for one crushed by something huge; 9: how near a blast was, up to 1)
var maimed: Array[PackedFloat32Array] = []  ## the rows of those a blast tore something off who live, for now
var trails: Array[PackedFloat32Array] = []  ## bloody tyre tracks: from x, y, to x, y, when, for how long (s), m since they got bloody
var wants: Array[int] = []  ## people who would rather hide: see hide()
var killed: int = 0
var wreck_at := PackedVector2Array()
var wreck_flat := PackedByteArray()

var road := PackedInt32Array()  ## Street.id
var dir := PackedFloat32Array()  ## +1 / -1 along it
var lane := PackedByteArray()  ## cars: which one from the middle
var off := PackedFloat32Array()  ## people: m right of its middle
var past := PackedFloat32Array()  ## the last crossing taken (along the road): it looks for turns past that
var from := PackedVector2Array()  ## where its leg began
var before := PackedVector2Array()  ## cars: the velocity it had then
var vel := PackedVector2Array()
var speed := PackedFloat32Array()  ## what it would like
var since := PackedFloat32Array()  ## when its leg began
var next := PackedFloat32Array()  ## and ends
var after := PackedByteArray()  ## Then
var facing := PackedFloat32Array()  ## yaw at the end of the leg's EASE, and how far (radians) it was off at its start
var turned := PackedFloat32Array()
var turn: Array[Stop] = []  ## what it turns at next (null: its road's end)
var turn_dir := PackedFloat32Array()
var turn_off := PackedFloat32Array()  ## m right of the next road's middle it aims for
var held := PackedFloat32Array()  ## s a car has been stuck
var mad := PackedByteArray()  ## 1: its driver stops for nobody
var foe := PackedInt32Array()  ## the car someone is about to be hit by, or leaps from
var gory := PackedByteArray()  ## people a car has run over
var bloody := PackedFloat32Array()  ## m its tyres still print
var scared := PackedFloat32Array()  ## when danger was last in reach
var state := PackedByteArray()
var look := PackedFloat32Array()  ## cars: model * PAINTS + paint; people: style + 0.9 * cycle phase
var dent := PackedFloat32Array()  ## a car's shape: 1 whole, FLAT, or from 2 on wrecked: 1 + how badly, and in its fraction on which side (of a turn, from its bows clockwise)
var group := PackedInt32Array()  ## whose turns it takes (a crowd's first member; else itself)

var _cell := PackedInt32Array()  ## the cell its leg began in
var _on: Dictionary[int, Array] = {}  ## cell -> the cars
var _by: Dictionary[int, Array] = {}  ## cell -> the people
var _lying: Dictionary[int, Array] = {}  ## cell -> what is in the way for good: Vector4(m along, m right of its road's middle, m it reaches to each side of that, its number)
var _still: Array[Vector3] = []  ## where that lies and its yaw; its number: count() on
var _still_half: Array[Vector2] = []
var _wreck_of: Dictionary[int, int] = {}  ## number -> which of `wreck_at` it is
var _idle_cars: Array[int] = []  ## GONE ones to bring back
var _idle_people: Array[int] = []
var _due: Array[Array] = []  ## the calendar: whom to wake in each SLOT, round and round
var _slot: int = 0
var _routed := PackedInt32Array()  ## the net its turn was picked on
var _nets: int = 0
var _coming := Vector2.ZERO  ## cars and people due to come back
var _changed: Dictionary[int, bool] = {}
var _rng := RandomNumberGenerator.new()
var _seed: int = 0

static var _wide := PackedFloat32Array()  ## half as wide as each model of car


## `at`: where the player is.
func setup(p_net: Net, p_cfg: AmbientConfig, p_seed: int, n_cars: int, n_people: int, p_paved: bool = true, at := Vector2.ZERO) -> void:
	cfg = p_cfg
	paved = p_paved
	centre = at
	_rng.seed = p_seed
	_seed = p_seed
	cars = n_cars
	var n: int = n_cars + n_people + (cfg.drivers if n_cars > 0 else 0)
	for a: Variant in [road, dir, lane, off, past, from, before, vel, speed, since, next, after, facing, turned, turn, turn_dir, turn_off, held, mad, foe, gory, bloody, scared, state,
			look, dent, group, _cell, _routed]:
		a.resize(n)  # by reference, unlike a packed array read out of an Array later
	if _wide.is_empty():
		for model: int in Prop.CAR_VARIANTS:
			_wide.append(Prop._mesh(PropStats.Kind.CAR, model).get_aabb().size.x * 0.5)
	state.fill(State.GONE)
	next.fill(INF)
	_cell.fill(-1)
	for k: int in SLOTS:
		_due.append([])
	for i: int in n:
		look[i] = float(cfg.car_models[_rng.randi() % cfg.car_models.size()] * PAINTS + _rng.randi() % cfg.car_colors.size()) if i < cars else _rng.randi() % STYLES + 0.9 * _rng.randf()
		(_idle_cars if i < cars else _idle_people).append(i)
	use(p_net)
	_coming = Vector2(n, n)
	_come_in(true)


## Goes on with the streets of `p_net`.
func use(p_net: Net) -> void:
	net = p_net
	_nets += 1


func count() -> int:
	return state.size()


## The cell `m` m along road `id`, and where a cell begins.
static func cell(id: int, m: float) -> int:
	return id * 1024 + floori(m / CELL) + 512


static func along(c: int) -> float:
	return float(c % 1024 - 512) * CELL


# --- where an agent is ------------------------------------------------------------

## Agent i's place (map metres) at the time `at`, and its velocity.
func spot(i: int, at: float) -> Vector2:
	var t: float = at - since[i]
	if i >= cars:
		return from[i] + vel[i] * t
	if t < 0.0:
		return from[i] + before[i] * t
	var rest: float = _rest(i, at)
	return from[i] + vel[i] * t + (before[i] - vel[i]) * (1.0 - rest * rest * rest) * _easing(i) / 3.0


func going(i: int, at: float) -> Vector2:
	var rest: float = _rest(i, at)
	return vel[i] if i >= cars else vel[i] + (before[i] - vel[i]) * rest * rest


## How long it takes agent i to take up its leg, and how much of that (1 to 0)
## is left.
func _easing(i: int) -> float:
	return EASE if dent[i] < 2.0 else SLIDE


func _rest(i: int, at: float) -> float:
	return 1.0 - clampf((at - since[i]) / _easing(i), 0.0, 1.0)


func _yaw(i: int, at: float) -> float:
	var rest: float = _rest(i, at)
	return facing[i] + turned[i] * (smoothstep(0.0, 1.0, rest) if dent[i] < 2.0 else rest * rest * rest)


## Where car i is (x, z) and its yaw, or what lies in the road, from count() on.
func pose(i: int, at: float) -> Vector3:
	if i >= state.size():
		return _still[i - state.size()]
	var p: Vector2 = spot(i, at)
	return Vector3(p.x, p.y, _yaw(i, at))


## Half its width and length.
func half(i: int) -> Vector2:
	return _still_half[i - state.size()] if i >= state.size() else Vector2(_wide[floori(look[i] / PAINTS)], LONG)


func position(i: int) -> Vector3:
	var p: Vector2 = spot(i, clock)
	return Vector3(p.x, height(i), p.y)


## The sidewalks are a kerb higher than the road.
func height(i: int) -> float:
	var rd: Road = net.roads.get(road[i])
	return WorldGen.Pieces.PAD if paved and rd and absf(from[i].dot(rd.street.side) - rd.street.at) > rd.street.width * 0.5 else 0.0


## The same anywhere.
func floor_at(p: Vector2) -> float:
	if not paved:
		return 0.0
	for c: int in net.near(p, 0.0):
		var rd: Road = net.roads[floori(c / 1024.0)]
		var m: float = p.dot(rd.street.dir)
		if absf(p.dot(rd.street.side) - rd.street.at) < rd.street.width * 0.5 and m > rd.ends.x and m < rd.ends.y:
			return 0.0
	return WorldGen.Pieces.PAD


## How agent i is drawn: the 12 floats of its instance in MultiMesh.buffer,
## in place of a transform (ambient_motion.gdshaderinc unpacks them).
func row(i: int) -> PackedFloat32Array:
	if i < cars:
		return PackedFloat32Array([facing[i], turned[i], look[i] + 0.2 * gory[i], from[i].x,
			vel[i].x, vel[i].y, since[i], height(i), before[i].x, before[i].y, dent[i], from[i].y])
	return _person(i, from[i], vel[i], since[i], height(i), 3.0 if vel[i] == Vector2.ZERO else float(state[i]))


## `cycle`: 0 walks, 1 runs, 2 is down, 3 stands.
func _person(i: int, p: Vector2, v: Vector2, at: float, y: float, cycle: float) -> PackedFloat32Array:
	return PackedFloat32Array([facing[i], turned[i], look[i], p.x,
		v.x, v.y, at, y, 0.0, 0.0, cycle, p.y])


# --- the clock ----------------------------------------------------------------------

## Advances the clock by dt and returns the agents whose leg changed, to
## redraw. However the time is cut up, the same happens at the same moment,
## and what is due by then has happened: legs begin up to a SLOT after it.
## `blows`: crush() calls (x, z, radius, push) that came in since.
func step(dt: float, blows: Array[Vector4] = []) -> Array[int]:
	for a: Variant in [crashes, jams, new_wrecks, flattened, new_dead, maimed, trails]:
		a.clear()
	for b: Vector4 in blows:
		crush(Vector2(b.x, b.y), b.z, b.w)
	clock += dt
	while float(_slot) * SLOT <= clock:
		while not _due[_slot % SLOTS].is_empty():
			var now: Array = _due[_slot % SLOTS]
			_due[_slot % SLOTS] = []
			now.sort_custom(func(a: int, b: int) -> bool: return next[a] < next[b])  # nobody looks out for what has not happened yet
			for i: int in now:
				if next[i] < float(_slot + 1) * SLOT:  # else it has been woken for another time since
					_decide(i, next[i])
		_slot += 1
	_coming += Vector2(cars, count() - cars) * dt / 40.0
	_come_in(false)
	var out: Array[int] = _changed.keys()
	_changed.clear()
	return out


## Agent i decides again at the time `at`, or when the calendar ends if that is
## sooner: beyond it nobody would ever wake it.
func _wake(i: int, at: float) -> void:
	next[i] = minf(at, float(_slot + SLOTS - 1) * SLOT) if at < INF else INF
	if at < INF:
		_due[maxi(floori(next[i] / SLOT), _slot) % SLOTS].append(i)


## Agent i goes at `v` for `time` s from the time `at` on. False when that
## brings a car up against something (_look_out): it can be given another leg at
## the same moment, or it comes to that.
func _leg(i: int, at: float, v: Vector2, time: float) -> bool:
	var p: Vector2 = spot(i, at)
	var yaw: float = _yaw(i, at)
	var go: Vector2 = going(i, at)
	var stays: bool = v == Vector2.ZERO and vel[i] == Vector2.ZERO and go.length_squared() < 0.0001  # who comes to it has looked out for it
	before[i] = go
	from[i] = p
	vel[i] = v
	since[i] = at
	after[i] = Then.GO_ON
	if v.length_squared() > 0.2:
		facing[i] = atan2(-v.x, -v.y) if i < cars else atan2(v.x, v.y)
	elif i < cars:  # it does not turn on the spot
		facing[i] = yaw
	turned[i] = angle_difference(facing[i], yaw)
	_file(i)
	_wake(i, at + time)
	_changed[i] = true
	return i >= cars or stays or _look_out(i, at)


## Keeps agent i with the others of its cell (none when it is gone).
func _file(i: int) -> void:
	var c: int = -1 if state[i] == State.GONE else cell(road[i], from[i].dot(net.roads[road[i]].street.dir))
	if c == _cell[i]:
		return
	var lists: Dictionary[int, Array] = _on if i < cars else _by
	if _cell[i] >= 0:
		lists[_cell[i]].erase(i)
	_cell[i] = c
	if c >= 0:
		if not lists.has(c):
			lists[c] = []
		lists[c].append(i)


func _decide(i: int, at: float) -> void:
	if after[i] == Then.CRASH and _crash(i, at):
		return
	if state[i] == State.WRECKED:  # it has come to rest
		_bail(i, at)
		return
	var p: Vector2 = spot(i, at)
	if after[i] == Then.HIDE or not net.roads.has(road[i]) or p.distance_squared_to(centre) > cfg.reach * cfg.reach:
		_leave(i)
		return
	if after[i] == Then.HIT and state[foe[i]] == State.FLEEING and spot(foe[i], at).distance_to(p) < BUMPER * 2.0:
		_run_over(foe[i], i, at)
		return
	if after[i] == Then.LEAP and state[foe[i]] == State.FLEEING:
		_leap(i, at, p)
		return
	var alarmed: bool = _alarmed(p)
	if alarmed:
		scared[i] = at
	if (after[i] == Then.BOLT or (state[i] == State.MOVING and alarmed)) and _bolt(i, at, p):
		return
	if state[i] == State.FLEEING and at - scared[i] > cfg.calm_time:
		_calm(i, p)
	if _routed[i] != _nets:
		_route(i, p)
	if i < cars:
		if state[i] == State.FLEEING:
			_race(i, at, p)
		else:
			_drive(i, at, p)
	elif state[i] == State.FLEEING:
		_run(i, at, p)
	else:
		_walk(i, at, p)


func _alarmed(p: Vector2) -> bool:
	for g: Vector3 in dangers:
		if p.distance_squared_to(Vector2(g.x, g.y)) < g.z * g.z:
			return true
	return false


## Nothing to fear for a while: back to the rules.
func _calm(i: int, p: Vector2) -> void:
	var r: StreetPlan.Street = net.roads[road[i]].street
	state[i] = State.MOVING
	speed[i] = (cfg.car_speed if i < cars else cfg.walk_speed) * _rng.randf_range(0.85, 1.15)
	if i >= cars:
		off[i] = (1.0 if p.dot(r.side) > r.at else -1.0) * (r.width * 0.5 + cfg.sidewalk)
	past[i] = p.dot(r.dir) - dir[i] * r.width * 0.5
	_routed[i] = 0


# --- coming and going --------------------------------------------------------------

## Brings cars and crowds back onto the streets, out of the player's sight
## (`anywhere`: the first ones). Few come where there is something to run from.
func _come_in(anywhere: bool) -> void:
	_coming = _coming.min(Vector2(_idle_cars.size() - roundi(cars * (1.0 - share)), _idle_people.size() - _kept() - roundi((count() - cars) * (1.0 - share)))).max(Vector2.ZERO)
	var tries: int = 20000 if anywhere else 18
	while _coming.x >= 1.0 and tries > 0:
		tries -= 1
		if _enter(_idle_cars[-1], anywhere):
			_idle_cars.pop_back()
			_coming.x -= 1.0
	tries = 6000 if anywhere else 9
	while _coming.y >= 1.0 and tries > 0:
		tries -= 1
		if _enter(_idle_people[-1], anywhere):
			var crowd: int = mini(_rng.randi_range(1, maxi(cfg.crowd, 1)), floori(_coming.y))
			_coming.y -= crowd
			var lead: int = _idle_people.pop_back()
			for n: int in range(1, crowd):  # each a step behind the one before
				_follow(_idle_people.pop_back(), lead, n)


## People kept back to step out of cars and houses.
func _kept() -> int:
	return cfg.drivers if cars > 0 else 0


## How far off, in the direction `way`, nobody can be seen appearing.
func _unseen(way: Vector2) -> float:
	return cfg.behind if view.dot(way) < -0.2 else cfg.unseen


## Where the player might see someone appear.
func _seen(p: Vector2) -> bool:
	var to: Vector2 = p - centre
	return to.length() < _unseen(to.normalized())


## A cell near `q`, sooner of a wide street; -1 when there is none.
func _pick(q: Vector2) -> int:
	var cells: Array = net.squares.get(Vector2i((q / SQUARE).floor()), [])
	if cells.is_empty():
		return -1
	var a: int = cells[_rng.randi() % cells.size()]
	var b: int = cells[_rng.randi() % cells.size()]
	return a if net.roads[floori(a / 1024.0)].street.width >= net.roads[floori(b / 1024.0)].street.width else b


func _enter(i: int, anywhere: bool) -> bool:
	var way := Vector2.from_angle(_rng.randf() * TAU)
	var least: float = 0.0 if anywhere else _unseen(way)
	var out: float = cfg.reach * _rng.randf() if anywhere and i >= cars else sqrt(lerpf(least * least, cfg.reach * cfg.reach, _rng.randf()))  # the first crowds are thickest where the player looks
	var c: int = _pick(centre + way * out)
	if c < 0:
		return false
	var rd: Road = net.roads[floori(c / 1024.0)]
	var r: StreetPlan.Street = rd.street
	var m: float = clampf(along(c) + _rng.randf() * CELL, rd.ends.x, rd.ends.y)
	dir[i] = 1.0 if _rng.randf() < 0.5 else -1.0
	lane[i] = _rng.randi() % 2
	off[i] = _lane(i, r) if i < cars else (1.0 if _rng.randf() < 0.5 else -1.0) * (r.width * 0.5 + cfg.sidewalk)
	var p: Vector2 = r.point(m, off[i])
	if p.distance_to(centre) > cfg.reach or (not anywhere and _seen(p)):
		return false
	if _alarmed(p) and _rng.randf() > cfg.stragglers:  # one less who comes
		_coming -= Vector2.RIGHT if i < cars else Vector2.DOWN
		return false
	if i < cars and (rd.stops.any(func(s: Stop) -> bool: return absf(s.at - m) < net.roads[s.road].street.width * 0.5 + TURN.x + 2.0) or not _room(i, r, p, clock, BODY * 1.6)):
		return false  # nor on a crossing
	group[i] = i
	_put(i, r.id, p, clock)
	if i < cars:
		_warn(i, clock, r, p)
	return true


func _follow(i: int, lead: int, n: int) -> void:
	var r: StreetPlan.Street = net.roads[road[lead]].street
	dir[i] = dir[lead]
	off[i] = signf(off[lead]) * (r.width * 0.5 + cfg.sidewalk * _rng.randf_range(0.4, 1.4))
	group[i] = lead
	_put(i, r.id, r.point(from[lead].dot(r.dir) - dir[i] * (float(n) + _rng.randf_range(-0.3, 0.3)), off[i]), clock)
	past[i] = past[lead]


## A place at a kerb in the reach of `g` for someone to run out to: the road's
## id, the place, and the way to the house there; [] when there is none.
func kerb_near(g: Vector3) -> Array:
	var c: int = _pick(Vector2(g.x, g.y) + Vector2.from_angle(_rng.randf() * TAU) * g.z * _rng.randf_range(0.15, 0.7))
	if c < 0 or _idle_people.is_empty():
		return []
	var rd: Road = net.roads[floori(c / 1024.0)]
	var side: float = 1.0 if _rng.randf() < 0.5 else -1.0
	var kerb: Vector2 = rd.street.point(clampf(along(c) + _rng.randf() * CELL, rd.ends.x, rd.ends.y), side * rd.street.width * 0.5)
	return [rd.street.id, kerb, rd.street.side * side] if kerb.distance_to(centre) < cfg.reach else []


## Someone runs out of a house, `wall` m off `kerb` (kerb_near), and away.
func come_out(id: int, kerb: Vector2, way: Vector2, wall: float) -> void:
	var i: int = _idle_people.pop_back()
	dir[i] = 1.0
	group[i] = i
	_put(i, id, kerb + way * wall, clock)
	state[i] = State.FLEEING
	_leg(i, clock, -way * cfg.run_speed, (wall + 1.0) / cfg.run_speed)
	after[i] = Then.BOLT


## Somebody who looks like `as_seen` gets up at `p`, off the road, and runs away.
func join(p: Vector2, as_seen: float) -> void:
	var c: int = _pick(p)
	if c < 0 or _idle_people.is_empty():
		return
	var st: StreetPlan.Street = net.roads[floori(c / 1024.0)].street
	var across: float = p.dot(st.side) - st.at
	var side: float = 1.0 if across > 0.0 else -1.0
	var wall: float = maxf(absf(across) - st.width * 0.5, 0.1)
	look[_idle_people[-1]] = as_seen
	come_out(st.id, p - st.side * side * wall, st.side * side, wall)


## Agent i runs into the house `wall` m off towards `way`.
func hide(i: int, way: Vector2, wall: float) -> void:
	_leg(i, clock, way * speed[i], (wall + 0.4) / speed[i])
	after[i] = Then.HIDE


## Agent i stands on road k at `p`, calm, about to go.
func _put(i: int, k: int, p: Vector2, at: float) -> void:
	var r: StreetPlan.Street = net.roads[k].street
	state[i] = State.MOVING
	speed[i] = (cfg.car_speed if i < cars else cfg.walk_speed) * _rng.randf_range(0.85, 1.15)
	past[i] = p.dot(r.dir)
	held[i] = 0.0
	mad[i] = 0
	gory[i] = 0
	bloody[i] = 0.0
	dent[i] = 1.0
	scared[i] = -INF
	road[i] = k
	from[i] = p
	since[i] = at
	vel[i] = Vector2.ZERO
	before[i] = r.dir * dir[i] * speed[i]
	facing[i] = atan2(-before[i].x, -before[i].y) if i < cars else atan2(before[i].x, before[i].y)
	turned[i] = 0.0
	_routed[i] = 0
	_leg(i, at, before[i], _rng.randf_range(0.1, 0.5))


## It is out of sight: too far off, or in a house.
func _leave(i: int) -> void:
	state[i] = State.GONE
	_file(i)
	_wake(i, INF)
	(_idle_cars if i < cars else _idle_people).append(i)
	_changed[i] = true


# --- the way ----------------------------------------------------------------------------

## Picks what it turns at next on its road: calm ones now and then, a
## fleeing one where a street leads better away.
func _route(i: int, p: Vector2) -> void:
	_routed[i] = _nets
	turn[i] = null
	var rd: Road = net.roads[road[i]]
	var r: StreetPlan.Street = rd.street
	var d: float = dir[i]
	var end: float = rd.ends.y if d > 0.0 else rd.ends.x
	var flees: bool = state[i] == State.FLEEING
	var away: Vector2 = _away(p) if flees else Vector2.ZERO
	for k: int in rd.stops.size():
		var s: Stop = rd.stops[k if d > 0.0 else rd.stops.size() - 1 - k]
		var last: bool = s.way == 0.0 and s.at == end
		if not last and (s.way == 0.0 or (s.at - past[i]) * d < r.width):
			continue  # behind it, or the crossing it has just taken
		var o: StreetPlan.Street = net.roads[s.road].street
		var way: float = s.way if s.way != 0.0 else (1.0 if _roll(i, s, 1) < 0.5 else -1.0)
		if flees:
			if s.way == 0.0 and absf(away.dot(o.dir)) > 0.01:
				way = signf(away.dot(o.dir))
			if not last and away.dot(o.dir) * way <= away.dot(r.dir) * d:
				continue
		elif not last and (_roll(i, s, 0) >= cfg.turn_chance or (i < cars and s.mouth * d < 0.0)):
			continue  # calm drivers only turn right: none has to cross the oncoming traffic
		turn[i] = s
		turn_dir[i] = way
		if i < cars:
			turn_off[i] = way * maxf(o.width * cfg.car_lanes.x, 1.6)
		else:  # mostly on this side of it, else over to the other
			var side: float = signf(off[i]) * signf(r.side.dot(o.side)) if absf(r.side.dot(o.side)) > 0.7 else -signf(d * r.dir.dot(o.side))
			turn_off[i] = side * (1.0 if _roll(i, s, 2) < 0.7 else -1.0) * (o.width * 0.5 + clampf(absf(off[i]) - r.width * 0.5, 0.2, 2.0))
		return


## Which way leads out of danger at `p`.
func _away(p: Vector2) -> Vector2:
	var out := Vector2.ZERO
	for g: Vector3 in dangers:
		var d: Vector2 = p - Vector2(g.x, g.y)
		out += d * g.z / maxf(d.length_squared(), 1.0)
	return out.normalized()


## A draw in [0, 1) fixed by the crowd, where it is and what for.
func _roll(i: int, s: Stop, what: int) -> float:
	return float(absi(hash([group[i], s.road, roundi(s.at * 10.0), what, _seed])) % 10007) / 10007.0


## Onto the road of its turn.
func _take(i: int) -> void:
	past[i] = turn[i].there
	road[i] = turn[i].road
	dir[i] = turn_dir[i]
	off[i] = turn_off[i]


## m to where it turns off road `rd`, from `m` along it on its track `across`.
func _to_turn(i: int, rd: Road, m: float, across: float) -> float:
	if turn[i]:
		return (rd.street.crosses(net.roads[turn[i].road].street, across, turn_off[i]) - m) * dir[i]
	return (rd.ends.y - m) if dir[i] > 0.0 else (m - rd.ends.x)


## How long (s) from the time `at` on the lights at stop `s` are still red:
## those of the road that goes on, or else of the one that ends there.
func _red(s: Stop, at: float) -> float:
	if not paved:
		return 0.0
	var whole: float = cfg.light_green.x + cfg.light_green.y + cfg.light_clear * 2.0
	var x: float = fposmod(at + s.phase - (0.0 if s.way != 0.0 else cfg.light_green.x + cfg.light_clear), whole)
	return 0.0 if x < (cfg.light_green.x if s.way != 0.0 else cfg.light_green.y) else whole - x


# --- calm ---------------------------------------------------------------------------------

## m right of road r's middle for car i.
func _lane(i: int, r: StreetPlan.Street) -> float:
	return dir[i] * maxf(r.width * (cfg.car_lanes.y if lane[i] == 1 and r.width > 14.0 else cfg.car_lanes.x), 1.6)


## What is beside and before car i, up to SIGHT: m along its way, m right of
## its road's middle, its speed that way, and how far to its sides it is in
## the way, over all of its leg (negative: it will never move again). Traffic
## on the streets it crosses counts when it is there already or gets there
## first, where it will be by then: of two cars, only one waits.
func _ahead(i: int, at: float, p: Vector2) -> Array[Vector4]:
	var out: Array[Vector4] = []
	var rd: Road = net.roads[road[i]]
	var r: StreetPlan.Street = rd.street
	var d: float = dir[i]
	var m: float = p.dot(r.dir)
	var wide: float = half(i).x + 0.2
	for c: int in range(cell(r.id, m - (DRIFT if d > 0.0 else SIGHT + DRIFT)), cell(r.id, m + (SIGHT + DRIFT if d > 0.0 else DRIFT)) + 1):
		for j: int in _on.get(c, []):
			var q: Vector2 = spot(j, at)
			var ahead: float = (q.dot(r.dir) - m) * d
			if ahead == 0.0:
				ahead = 0.01 if j < i else -0.01
			if j != i and ahead > -BODY * 3.0 and ahead < SIGHT:
				var x: float = q.dot(r.side) - r.at
				var to: float = _ends_at(j, r)
				out.append(Vector4(ahead, (x + to) * 0.5, minf(going(j, at).dot(r.dir) * d, vel[j].dot(r.dir) * d), wide + half(j).x + absf(to - x) * 0.5))
		for v: Vector4 in _lying.get(c, []):
			if (v.x - m) * d > 0.0 and (v.x - m) * d < SIGHT:
				out.append(Vector4((v.x - m) * d, v.y, 0.0, -wide - v.z))
	var pace: float = maxf(going(i, at).length(), 5.0)
	for s: Stop in rd.stops:
		var o: StreetPlan.Street = net.roads[s.road].street
		var to: float = (s.at - m) * d
		if to < -o.width * 0.5 or to > SIGHT:
			continue
		var mine: float = maxf(to - o.width * 0.5, 0.0) / pace
		var reach: float = r.width * 0.5 + DRIFT * 2.0
		for c: int in range(cell(o.id, s.there - reach), cell(o.id, s.there + reach) + 1):
			for j: int in _on.get(c, []):
				var q: Vector2 = spot(j, at)
				var x: float = q.dot(r.side) - r.at
				var out_of_it: float = absf(x) - r.width * 0.5
				var u: float = going(j, at).dot(r.side) * -signf(x)
				if (u < 1.0 or out_of_it / u > mine) if out_of_it > 0.0 else (mine == 0.0 and i < j):
					continue
				q = spot(j, minf(at + mine, next[j]))
				var ahead: float = (q.dot(r.dir) - m) * d
				if ahead > 0.0 and ahead < SIGHT:
					out.append(Vector4(ahead, q.dot(r.side) - r.at, 0.0, ACROSS))
	return out


## Whether a car can come to `p` on street r at the time `at`: nothing else is
## there, or within `apart` m before or behind it, nor, when it is a calm one,
## is someone on foot in its way. `queue`: m more before it where nobody may
## be standing.
func _room(i: int, r: StreetPlan.Street, p: Vector2, at: float, apart: float, queue: float = 0.0) -> bool:
	var m: float = p.dot(r.dir)
	var across: float = p.dot(r.side) - r.at
	for c: int in range(cell(r.id, m - DRIFT - apart - queue), cell(r.id, m + DRIFT + apart + queue) + 1):
		for j: int in _on.get(c, []):
			if j == i:
				continue
			var by: Vector2 = Geometry2D.get_closest_point_to_segment(p, spot(j, minf(at, next[j])), spot(j, at)) - p
			var ahead: float = by.dot(r.dir)
			if absf(by.dot(r.side)) < BESIDE + 0.3 and (absf(ahead) < apart or (queue > 0.0 and ahead * turn_dir[i] > 0.0 and absf(ahead) < apart + queue and vel[j].length() < 2.0)):
				return false
		for v: Vector4 in _lying.get(c, []):
			if absf(v.x - m) < apart and absf(v.y - across) < v.z + 1.3:
				return false
		if state[i] == State.MOVING:
			for j: int in _by.get(c, []):
				if spot(j, at).distance_to(p) < 3.0:
					return false
	return true


## The next leg of a car that keeps to the rules.
func _drive(i: int, at: float, p: Vector2) -> void:
	var rd: Road = net.roads[road[i]]
	var r: StreetPlan.Street = rd.street
	var d: float = dir[i]
	var m: float = p.dot(r.dir)
	var across: float = p.dot(r.side) - r.at
	var to_turn: float = _to_turn(i, rd, m, across)
	if to_turn <= TURN.x:
		_corner(i, at, r, p, cfg.turn_speed)
		return
	if turn[i] and to_turn < 50.0:  # right turns from the kerb's lane, left ones from the other
		lane[i] = 1 if net.roads[turn[i].road].street.dir.dot(r.side) * turn_dir[i] * d > 0.0 else 0
	var w: float = _lane(i, r)
	var fast: float = maxf(going(i, at).dot(r.dir) * d, 0.0)
	var roll: float = fast * EASE / 3.0  # what it still does while it slows down
	var near: Array[Vector4] = _ahead(i, at, p)
	if absf(w - across) > BESIDE * 0.5:
		if near.any(func(q: Vector4) -> bool: return q.x < BODY + 1.0 and q.x > -BODY - 1.0 - maxf(q.z - fast, 0.0) * 1.5 and absf(q.y - w) < BESIDE and absf(q.y - across) > BESIDE * 0.5):
			w = across  # someone is beside it there
		else:
			_warn(i, at, r, p + r.side * (w - across))
	var most: float = minf(speed[i], cfg.turn_speed + (to_turn - TURN.x) / cfg.headway)
	var red: float = 0.0
	var ask: float = INF  # m to where it looks at the lights again
	for s: Stop in rd.stops:  # it only drives onto a crossing when it can get off it again
		var wide: float = net.roads[s.road].street.width
		var line: float = (s.at - m) * d - wide * 0.5 - 4.0
		if line < -1.0 or line > SIGHT or (s.way == 0.0 and s != turn[i]):
			continue
		var pace: float = clampf(fast + cfg.car_accel, minf(cfg.turn_speed, speed[i]), speed[i])
		var there: float = at + maxf(line, 0.0) / pace
		var over: float = maxf(there + (wide + 4.0 + BODY) / pace - cfg.light_clear - 1.0, there)
		var wait: float = 0.0
		for t: float in [there, over]:
			if _red(s, t) > 0.0:
				wait = t + _red(s, t) - at
		if line > 0.0:
			ask = minf(ask, line)
		if wait == 0.0 and (_landing(i, r, across, at + (line + wide) / cfg.turn_speed) != INF if s == turn[i] else _clear(near, across, w, line + wide + 4.0 + BODY)):
			continue
		red = maxf(red, wait)
		most = minf(most, maxf(line - roll, 0.0) / cfg.headway)
	var free: float = _pace(near, across, w, most, roll)
	if free < 1.0 and near.any(func(q: Vector4) -> bool: return q.w < 0.0 and q.x > 0.0 and q.x < 20.0 and absf(q.y - w) < BESIDE):
		lane[i] = 1 - lane[i]  # round what will not move again, on the wrong side if need be
		for o: float in [_lane(i, r), -absf(w) * d]:
			if _pace(near, across, o, most, roll) > 3.0:
				w = o
				free = _pace(near, across, o, most, roll)
				break
	var time: float = LEG if free >= speed[i] else LEG * 0.5
	var v: float = minf(free, fast + cfg.car_accel * time)
	if v < 0.4:
		_queue(i, at, p, red)
		return
	if fast < 0.5:
		_warn(i, at, r, p, 0.7)  # off it goes, and then the one behind it
	elif v < fast - 2.0:
		_warn(i, at, r, p)
	if absf(w - across) > 0.5:
		time = clampf(absf(w - across) / (v * 0.3), EASE, time)
	time = minf(minf(time, _till(near, across, w, v)), minf(to_turn - TURN.x, maxf(ask - v * EASE / 3.0, 1.0)) / v)
	time = maxf(time, 0.3)
	var go: Vector2 = r.dir * d * v + r.side * clampf((w - across) / time, -v * 0.3, v * 0.3)
	var waited: float = held[i]
	held[i] = 0.0
	if not (_leg(i, at, go, time) or _leg(i, at, go * 0.5, time)):
		held[i] = waited
		_queue(i, at, p, 0.0)


## m right of road r's middle, where car j's leg ends.
func _ends_at(j: int, r: StreetPlan.Street) -> float:
	return spot(j, next[j]).dot(r.side) - r.at


## Car i brakes, starts, or comes out, at `p` on road r: whoever is behind it
## there sees it `after_it` s later.
func _warn(i: int, at: float, r: StreetPlan.Street, p: Vector2, after_it: float = 0.3) -> void:
	var m: float = p.dot(r.dir)
	var across: float = p.dot(r.side) - r.at
	var d: float = dir[i]
	var who: int = -1
	var best: float = SIGHT * 0.7
	for c: int in range(cell(r.id, m - (best + DRIFT if d > 0.0 else DRIFT)), cell(r.id, m + (DRIFT if d > 0.0 else best + DRIFT)) + 1):
		for j: int in _on.get(c, []):
			var q: Vector2 = spot(j, at)
			var behind: float = (m - q.dot(r.dir)) * d
			var x: float = q.dot(r.side) - r.at
			if j != i and dir[j] == d and behind > 0.0 and behind < best and absf(clampf(across, minf(x, _ends_at(j, r)), maxf(x, _ends_at(j, r))) - across) < BESIDE:
				best = behind
				who = j
	if who >= 0 and state[who] != State.WRECKED and after[who] == Then.GO_ON and next[who] > at + after_it:
		_wake(who, at + after_it)


## Calm car i waits, for `red` s when it is the lights it waits for, else till
## the one before it starts. Where that takes too long it turns round, or is
## gone once nobody looks.
func _queue(i: int, at: float, p: Vector2, red: float) -> void:
	var time: float = red + _rng.randf_range(0.1, 0.5) if red > 0.0 else _rng.randf_range(1.0, 2.0)
	held[i] = 0.0 if red > 0.0 else held[i] + time
	if vel[i] != Vector2.ZERO:
		_warn(i, at, net.roads[road[i]].street, p)
	if held[i] > cfg.patience * 2.0 and not _seen(p):
		_leave(i)
	elif held[i] < cfg.patience * 4.0 or not _round(i, at, p):
		_leg(i, at, Vector2.ZERO, time)


## Car i turns round in the road, if there is room for it.
func _round(i: int, at: float, p: Vector2) -> bool:
	var r: StreetPlan.Street = net.roads[road[i]].street
	var across: float = p.dot(r.side) - r.at
	var over: float = -5.0 if across * dir[i] > 0.5 or (across * dir[i] > -0.5 and dir[i] > 0.0) else 5.0
	var to: Vector2 = p + (r.side * over - r.dir) * dir[i]
	if absf(to.dot(r.side) - r.at) > r.width * 0.5 or not _room(i, r, to, at + EASE, BODY) \
			or not _leg(i, at, (to - p - going(i, at) * EASE / 3.0) / (EASE * 2.0 / 3.0), EASE):
		return false
	held[i] = 0.0
	dir[i] = -dir[i]
	past[i] = p.dot(r.dir) - dir[i] * r.width * 0.5
	_route(i, p)
	return true


## The speed, `most` at best, that keeps its distance from `near` on the way
## from the track `across` over to `w`, for a car that first rolls `roll` m on.
func _pace(near: Array[Vector4], across: float, w: float, most: float, roll: float) -> float:
	for q: Vector4 in near:
		if q.x > 0.0 and _touches(q, across, w, 0.3):
			most = minf(most, q.z + (q.x - roll - APART) / cfg.headway)
	return most


## How long (s) a car can go at `v` until it has to brake for one of `near`.
func _till(near: Array[Vector4], across: float, w: float, v: float) -> float:
	var out: float = INF
	for q: Vector4 in near:
		if q.x > 0.0 and q.z < v and _touches(q, across, w, 0.3):
			out = minf(out, (q.x - APART - v * EASE / 3.0) / (v - q.z))
	return out


## Whether there is room `over` m on, behind whoever stands there first, for a
## car on that way and all those between them.
func _clear(near: Array[Vector4], across: float, w: float, over: float) -> bool:
	var ahead: Array[Vector4] = near.filter(func(q: Vector4) -> bool: return q.x > 0.0 and _touches(q, across, w, 0.3))
	var stands: float = INF
	for q: Vector4 in ahead:
		if q.z < 2.0:
			stands = minf(stands, q.x)
	for q: Vector4 in ahead:
		over += APART if q.x < stands else 0.0
	return over < stands


## Whether a car that goes from the track `across` over to `w`, `slope` m
## aside for every one ahead, gets too close to `q` (of _ahead) in passing.
static func _touches(q: Vector4, across: float, w: float, slope: float) -> bool:
	var a: float = move_toward(across, w, maxf(q.x - BODY, 0.0) * slope)
	var b: float = move_toward(across, w, maxf(q.x + BODY, 0.0) * slope)
	return absf(q.y - clampf(q.y, minf(a, b), maxf(a, b))) < absf(q.w)


## Round the corner onto its next road, or off the map; false when there is
## no room for a fleeing one there (a calm one waits for it).
func _corner(i: int, at: float, r: StreetPlan.Street, p: Vector2, pace: float) -> bool:
	if turn[i] == null:
		_leave(i)
		return true
	var o: StreetPlan.Street = net.roads[turn[i].road].street
	var across: float = p.dot(r.side) - r.at
	var go: Vector2 = going(i, at)
	var w: float = _landing(i, r, across, at + 1.5)
	if w == INF:
		if state[i] == State.FLEEING:
			return false
		w = turn_off[i]
	turn_off[i] = w
	var corner: Vector2 = r.point(r.crosses(o, across, w), across)
	var to: Vector2 = corner + o.dir * turn_dir[i] * TURN.y
	var time: float = maxf(p.distance_to(to) / clampf(go.length(), 3.0, pace), EASE)
	if not _leg(i, at, (to - p - go * EASE / 3.0) / (time - EASE / 3.0), time):
		if state[i] == State.FLEEING:
			return false
		_queue(i, at, p, 0.0)
		return true
	_take(i)
	_file(i)
	held[i] = 0.0
	lane[i] = 1 if absf(w) > o.width * 0.2 else 0
	_print(i, at)
	_route(i, corner)
	_warn(i, at, o, to)
	return true


## The track, m right of the next road's middle, on which car i, `across` m
## right of r's, has room there at the time `at`; INF when there is none.
func _landing(i: int, r: StreetPlan.Street, across: float, at: float) -> float:
	var o: StreetPlan.Street = net.roads[turn[i].road].street
	var tracks: Array[float] = [turn_dir[i] * maxf(o.width * cfg.car_lanes.x, 1.6)]
	var queue: float = 0.0
	if o.width > 14.0:
		tracks.append(turn_dir[i] * o.width * cfg.car_lanes.y)
	if state[i] == State.FLEEING:
		tracks.append_array([-tracks[0], turn_dir[i] * o.width * 0.38, turn_dir[i] * -o.width * 0.38])
	else:  # there must be room for those who turn in there before it, too
		var m: float = from[i].dot(r.dir)
		for c: int in range(cell(r.id, m - DRIFT * 2.0), cell(r.id, m + DRIFT * 2.0) + 1):
			for j: int in _on.get(c, []):
				if j != i and turn[j] == turn[i] and turn_dir[j] == turn_dir[i] and (from[j].dot(r.dir) - m) * dir[i] > 0.0:
					queue += APART
	for w: float in tracks:
		if _room(i, o, r.point(r.crosses(o, across, w), across) + o.dir * turn_dir[i] * TURN.y, at, BODY * (1.0 if state[i] == State.FLEEING else 1.6), queue):
			return w
	return INF


## The next leg of someone on the sidewalk: to the next kerb, over the side
## street when the lights allow, round the corner.
func _walk(i: int, at: float, p: Vector2) -> void:
	var rd: Road = net.roads[road[i]]
	var m: float = p.dot(rd.street.dir)
	var to: float = _to_turn(i, rd, m, off[i])
	if to < 0.05:
		if turn[i] == null:
			_leave(i)
			return
		_take(i)
		_route(i, p)
		rd = net.roads[road[i]]
		m = p.dot(rd.street.dir)
		to = _to_turn(i, rd, m, off[i])
	var aside: float = off[i] - (p.dot(rd.street.side) - rd.street.at)
	if absf(aside) > 0.4:  # back onto the sidewalk first
		_leg(i, at, (rd.street.dir * dir[i] * 0.6 + rd.street.side * signf(aside) * 0.8) * speed[i], minf(absf(aside) / (speed[i] * 0.8), LEG))
		return
	if paved:
		for s: Stop in rd.stops:
			var kerb: float = (s.at - m) * dir[i] - net.roads[s.road].street.width * 0.5 - 0.5
			if s.mouth != signf(off[i]) or kerb < -0.3 or kerb > to:
				continue
			if kerb >= 0.3:
				to = kerb
			elif _red(s, at) > 0.0:
				_leg(i, at, Vector2.ZERO, _red(s, at) + _rng.randf())
				return
	_leg(i, at, rd.street.dir * dir[i] * speed[i], clampf(to / speed[i], 0.02, LEG))


# --- panic ----------------------------------------------------------------------------------

## The danger has sunk in. True when it does something else before it goes on.
func _bolt(i: int, at: float, p: Vector2) -> bool:
	var r: StreetPlan.Street = net.roads[road[i]].street
	var away: float = _away(p).dot(r.dir)
	var back: bool = absf(away) > 0.05 and away * dir[i] < 0.0
	var first: bool = state[i] == State.MOVING
	state[i] = State.FLEEING
	after[i] = Then.GO_ON
	speed[i] = (cfg.flee_speed if i < cars else cfg.run_speed) * _rng.randf_range(1.0 - cfg.nerve, 1.0 + cfg.nerve)
	if i < cars:
		mad[i] = 1 if _rng.randf() < cfg.ruthless else 0
		var close: bool = dangers.any(func(g: Vector3) -> bool: return p.distance_to(Vector2(g.x, g.y)) < minf(cfg.abandon_radius, g.z * 0.4))
		if first and close and _rng.randf() < cfg.abandon_chance:  # it rolls to a halt, and out they get
			state[i] = State.WRECKED
			_leg(i, at, Vector2.ZERO, EASE)
			return true
		if back and _round(i, at, p):
			return true
		if back and held[i] < 3.0:
			_stuck(i, at, p)
			after[i] = Then.BOLT
			return true
		back = false  # no room to turn round in: on to the next street
	elif _rng.randf() < cfg.hide_chance:
		wants.append(i)
	if back:
		dir[i] = -dir[i]
	past[i] = p.dot(r.dir) - dir[i] * r.width * 0.5
	_route(i, p)
	return false


## The next leg of a car whose driver only wants to get away: of all the
## tracks from kerb to kerb and a wheel over it, the one that goes fastest,
## and, unless they are past caring, the one with the fewest people on it.
func _race(i: int, at: float, p: Vector2) -> void:
	var rd: Road = net.roads[road[i]]
	var r: StreetPlan.Street = rd.street
	var d: float = dir[i]
	var m: float = p.dot(r.dir)
	var across: float = p.dot(r.side) - r.at
	var fast: float = going(i, at).dot(r.dir) * d
	var to_turn: float = _to_turn(i, rd, m, across)
	if to_turn <= TURN.x:
		if _corner(i, at, r, p, cfg.flee_speed * 0.7):
			return
		if turn[i].way != 0.0:  # on along this road then
			past[i] = turn[i].at
			_route(i, p)
			to_turn = _to_turn(i, rd, m, across)
		if to_turn <= TURN.x:
			turn_dir[i] = -turn_dir[i]  # or the other way
			if not _corner(i, at, r, p, cfg.flee_speed * 0.7):
				_stuck(i, at, p)
			return
	var near: Array[Vector4] = _ahead(i, at, p)
	var folk: Array[int] = []
	var ends := Vector2(m - DRIFT, m + SIGHT) if d > 0.0 else Vector2(m - SIGHT, m + DRIFT)
	for c: int in range(cell(r.id, ends.x), cell(r.id, ends.y) + 1):
		folk.append_array(_by.get(c, []))
	var before_it: Array[Vector2] = []
	if mad[i] == 0 and held[i] < 3.0:  # nor does anybody wait for them for long
		for j: int in folk:
			var q: Vector2 = spot(j, at + 0.7)
			var ahead: float = (q.dot(r.dir) - m) * d
			if ahead > 2.0 and ahead < 8.0 + maxf(fast, 0.0) * 1.2:
				before_it.append(Vector2(ahead, q.dot(r.side) - r.at))
	var most: float = minf(speed[i], cfg.flee_speed * 0.7 + (to_turn - TURN.x))
	var ways: Array[Vector3] = []  # each track: how good it is, how fast it goes, and where
	var kerb: float = r.width * 0.5
	var slope: float = 0.45 if fast > 5.0 else 0.9  # m aside for each one on
	for n: int in range(roundi(across / TRACK) - 2, roundi(across / TRACK) + 3):
		var track: float = clampf(float(n) * TRACK, -kerb - 0.3, kerb + 0.3)
		var free: float = most
		for q: Vector4 in near:
			if q.x > (0.0 if absf(q.y - across) < BESIDE else -BODY) and _touches(q, across, track, slope):
				free = minf(free, (q.z + q.x - BODY * 1.4 - fast * EASE / 3.0) / (1.0 - EASE / 3.0))  # so that it can still get round it
		for q: Vector2 in before_it:  # it brakes for them if it has to
			if absf(q.y - track) < BUMPER + 0.4:
				free = minf(free, maxf(q.x * 0.6, 4.0))
		ways.append(Vector3(free - absf(track - across) * 0.5 - (3.0 if absf(track) > kerb - 1.0 else 0.0) + _rng.randf() * 3.0, free, track))
	ways.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x > b.x)
	var blind: bool = _rng.randf() < cfg.crash_chance
	for n: int in ways.size() * 2:  # sooner anywhere at speed than slowly
		var q: Vector3 = ways[n % ways.size()]
		var v: float = minf(most if blind else q.y, maxf(fast, 0.0) + cfg.flee_accel) * (1.0 if n < ways.size() else 0.5)
		if v < 1.0:
			continue
		var time: float = clampf((to_turn - TURN.x) / v, 0.3, 1.0)
		if _leg(i, at, r.dir * d * v + r.side * clampf((q.z - across) / time, -v * slope, v * slope), time) or blind:
			held[i] = 0.0
			_print(i, at)
			for j: int in folk:
				_meet(i, j, at)
			return
	_stuck(i, at, p)


## Racing car c and someone on its road: when they are about to meet, before
## either's leg is over, they leap aside, unless its driver stops for nobody
## and they are not quick enough.
func _meet(c: int, i: int, at: float) -> void:
	var gap: Vector2 = spot(i, at) - spot(c, at)
	var go: Vector2 = vel[i] - vel[c]
	var t: float = -gap.dot(go) / maxf(go.length_squared(), 0.01)
	if t <= 0.0 or at + t >= minf(next[c], next[i]) or (gap + go * t).length() >= BUMPER:
		return
	foe[i] = c
	if mad[c] == 1 and _rng.randf() >= cfg.dodge:
		_wake(i, at + t)
		after[i] = Then.HIT
	else:
		_wake(i, at + maxf(t - 0.45, 0.0))
		after[i] = Then.LEAP


## Person i leaps out of the way of the car that comes at them.
func _leap(i: int, at: float, p: Vector2) -> void:
	var r: StreetPlan.Street = net.roads[road[i]].street
	var across: float = p.dot(r.side) - r.at
	var it: float = spot(foe[i], at + 0.45).dot(r.side) - r.at
	var most: float = r.width * 0.5 + 1.7
	var to: float = it + (2.6 if across > it else -2.6)
	if absf(to) > most:
		to = it * 2.0 - to
	_leg(i, at, r.side * clampf((to - across) / 0.45, -8.0, 8.0) + r.dir * vel[i].dot(r.dir) * 0.4, 0.45)


## Car i cannot go on: it honks, which sends whoever waits before it at a red
## light off too, tries the other way, and in the end its driver leaves it
## there, or, where nobody looks, it is gone.
func _stuck(i: int, at: float, p: Vector2) -> void:
	held[i] += 1.0
	jams.append(p)
	var r: StreetPlan.Street = net.roads[road[i]].street
	if vel[i] != Vector2.ZERO:
		_warn(i, at, r, p)
	for c: int in [] if dangers.is_empty() else range(cell(r.id, p.dot(r.dir) - SIGHT), cell(r.id, p.dot(r.dir) + SIGHT) + 1):
		for j: int in _on.get(c, []):
			if state[j] == State.MOVING and (spot(j, at) - p).dot(r.dir) * dir[i] > 0.0:
				scared[j] = at
				after[j] = Then.BOLT
				_wake(j, minf(next[j], at + _rng.randf_range(0.2, 0.8)))
	var most: float = cfg.patience * (0.5 + fposmod(float(i) * 0.618, 1.0))
	if held[i] > most and not _seen(p):
		_leave(i)
	elif held[i] > most * 2.0:
		_bail(i, at)
	elif held[i] < most or not _round(i, at, p):
		_leg(i, at, Vector2.ZERO, 1.0)


## Car c hits person i: the body is dragged along and bleeds, and so do the
## tyres from there on.
func _run_over(c: int, i: int, at: float) -> void:
	var go: Vector2 = going(c, at)
	gory[c] = mini(gory[c] + 1, 4)
	bloody[c] = TRAIL
	_print(c, at)
	_changed[c] = true
	_die(i, at, go * _rng.randf_range(0.35, 0.8) + go.orthogonal() * _rng.randf_range(-0.12, 0.12), false)


## Car i's tyres print over the rest of its leg.
func _print(i: int, at: float) -> void:
	if bloody[i] <= 0.0:
		return
	var a: Vector2 = spot(i, at)
	var b: Vector2 = spot(i, next[i])
	if a.distance_to(b) > 0.5:
		trails.append(PackedFloat32Array([a.x, a.y, b.x, b.y, at, next[i] - at, TRAIL - bloody[i]]))
		bloody[i] -= a.distance_to(b)


## Its driver leaves car i where it stands and runs.
func _bail(i: int, at: float) -> void:
	_wreck(i, at)
	if _idle_people.is_empty() or not net.roads.has(road[i]):
		return
	var who: int = _idle_people.pop_back()
	dir[who] = dir[i]
	group[who] = who
	_put(who, road[i], wreck_at[-1] - Vector2(cos(facing[i]), -sin(facing[i])) * 1.6, at)
	state[who] = State.FLEEING
	scared[who] = at
	_leg(who, at, Vector2.ZERO, _rng.randf_range(0.8, 1.8))
	after[who] = Then.BOLT


## The next leg of someone running: down the road, weaving.
func _run(i: int, at: float, p: Vector2) -> void:
	var rd: Road = net.roads[road[i]]
	if _to_turn(i, rd, p.dot(rd.street.dir), p.dot(rd.street.side) - rd.street.at) < 1.0:
		if turn[i] == null:
			_leave(i)
			return
		_take(i)
		_route(i, p)
		rd = net.roads[road[i]]
	var r: StreetPlan.Street = rd.street
	var m: float = p.dot(r.dir)
	var across: float = p.dot(r.side) - r.at
	var time: float = _rng.randf_range(0.8, 2.0)
	var most: float = r.width * 0.5 + cfg.sidewalk
	var w: float = clampf(across + _rng.randf_range(-4.0, 4.0), -most, most)
	var racing: Array[int] = []
	for c: int in range(cell(r.id, m - DRIFT), cell(r.id, m + DRIFT) + 1):
		for j: int in _on.get(c, []):
			if state[j] == State.FLEEING:
				racing.append(j)
		for v: Vector4 in _lying.get(c, []):  # not through a wreck
			var ahead: float = (v.x - m) * dir[i]
			var beside: float = w - v.y
			if ahead > 0.0 and ahead < speed[i] * time + 2.0 and absf(beside) < v.z + 0.6:
				w += (v.z + 1.0 if beside > 0.0 else -v.z - 1.0) - beside
	time = clampf(_to_turn(i, rd, m, w) / speed[i], 0.3, time)
	_leg(i, at, (r.dir * dir[i] + r.side * clampf((w - across) / (speed[i] * time), -0.8, 0.8)).normalized() * speed[i], time)
	for j: int in racing:
		if after[i] == Then.GO_ON:
			_meet(j, i, at)


# --- harm ----------------------------------------------------------------------------------------

## Crushes who and what is within `radius` of `p`. `push`: a blast flings
## them off at up to that (m/s); 0: a foot, which leaves them flat; -1: a
## piece of a house, whose rubble stays in the way too.
func crush(p: Vector2, radius: float, push: float = 0.0) -> void:
	var hit: Array[int] = []
	for c: int in net.near(p, radius):
		for list: Array in [_on.get(c, []), _by.get(c, [])]:
			for i: int in list:
				if spot(i, clock).distance_to(p) < radius + (2.0 if i < cars else 0.3):
					hit.append(i)
		for v: Vector4 in _lying.get(c, []):
			var w: int = _wreck_of.get(int(v.w), -1)
			if push <= 0.0 and w >= 0 and wreck_flat[w] == 0 and wreck_at[w].distance_to(p) < radius + 1.0:
				wreck_flat[w] = 1
				flattened.append(w)
				crashes.append(Vector3(wreck_at[w].x, wreck_at[w].y, STAMP))
	for i: int in hit:
		var off_it: Vector2 = spot(i, clock) - p
		var fling: Vector2 = off_it.normalized() * maxf(push, 0.0) * maxf(1.0 - off_it.length() / (radius + 2.0), 0.3)
		if i < cars and push > 0.0:
			_knock(i, clock, going(i, clock) + fling, _rng.randf_range(-1.5, 1.5), p, push)
			_slide(i, clock)
		elif i < cars:
			var q: Vector2 = spot(i, clock)
			crashes.append(Vector3(q.x, q.y, STAMP))
			_wreck(i, clock, true)
		else:
			var near: float = clampf(1.0 - off_it.length() / radius, 0.0, 1.0) if push > 0.0 else 0.0
			if push > 0.0 and near < 0.3 and _rng.randf() < MAIMED:
				maimed.append(_person(i, spot(i, clock), fling, clock, floor_at(spot(i, clock)), 2.0))
				_leave(i)
			else:
				_die(i, clock, fling, push <= 0.0 or near > 0.6, near)
	if push < 0.0:
		for x: int in range(-floori(radius / 3.0), floori(radius / 3.0) + 1):
			for z: int in range(-floori(radius / 3.0), floori(radius / 3.0) + 1):
				if Vector2(x, z).length() * 3.0 <= radius:
					_lay(Vector3(p.x + float(x) * 3.0, p.y + float(z) * 3.0, 0.0), Vector2(1.5, 1.5))


## Something that will not move again lies at `q` (x, z and yaw), half as wide
## and long as `size`: every road there has it in the way. Its number.
func _lay(q: Vector3, size: Vector2) -> int:
	var p := Vector2(q.x, q.y)
	var k: int = state.size() + _still.size()
	var ahead := Vector2(-sin(q.z), -cos(q.z))
	_still.append(q)
	_still_half.append(size)
	for c: int in net.near(p, 0.0):
		var r: StreetPlan.Street = net.roads[floori(c / 1024.0)].street
		var across: float = p.dot(r.side) - r.at
		if cell(r.id, p.dot(r.dir)) == c and absf(across) < r.width * 0.5 + 4.0:
			if not _lying.has(c):
				_lying[c] = []
			_lying[c].append(Vector4(p.dot(r.dir), across, absf(ahead.dot(r.side)) * size.y + absf(ahead.cross(r.side)) * size.x, float(k)))
	return k


## A car of the props' `model` is parked at `p`.
func park(p: Vector2, yaw: float, model: int) -> void:
	_lay(Vector3(p.x, p.y, yaw), Vector2(_wide[model], LONG))


## Car i will not move again: it stays as it is, or `flat`, and is somebody
## else's from here on.
func _wreck(i: int, at: float, flat: bool = false) -> void:
	_place(i, at, pose(i, at), Vector2.ZERO, 0.0)
	if flat:
		dent[i] = FLAT
	new_wrecks.append(row(i))
	wreck_flat.append(1 if flat else 0)
	wreck_at.append(from[i])
	_wreck_of[_lay(Vector3(from[i].x, from[i].y, facing[i]), half(i))] = wreck_at.size() - 1
	_leave(i)


# --- collisions ----------------------------------------------------------------------------------

## Whether car i gets through its leg, from the time `at` on, and could stop
## after it, without touching another car or what lies in the road. Else its leg
## ends where they meet (Then.CRASH), if none of them does something else before.
## One that stops is seen by whoever was going to come that way later on.
func _look_out(i: int, at: float) -> bool:
	var rd: Road = net.roads.get(road[i])
	if rd == null:
		return true
	var r: StreetPlan.Street = rd.street
	var races: bool = state[i] == State.FLEEING  # nobody keeps to any rules: the others go on, it may have to brake
	var stops: bool = vel[i] == Vector2.ZERO
	var until: float = next[i] + (SLOT * SLOTS if stops else (EASE if races else EASE / 3.0))
	var a: float = from[i].dot(r.dir)
	var end: Vector2 = spot(i, next[i]) + going(i, next[i]) * (0.0 if stops else EASE / 3.0)
	var b: float = end.dot(r.dir)
	var middle: Vector2 = (from[i] + end) * 0.5
	var far: float = from[i].distance_to(end) * 0.5 + before[i].length() * EASE / 3.0 + BODY + DRIFT
	far *= far
	var lo: float = minf(a, b) - BODY
	var hi: float = maxf(a, b) + BODY
	var places: Array[Vector3] = [Vector3(r.id, lo, hi)]
	for s: Stop in rd.stops:  # and those on the streets it crosses
		var reach: float = net.roads[s.road].street.width * 0.5 + BODY
		if s.at > lo - reach and s.at < hi + reach:
			reach = r.width * 0.5 + BODY * 2.4
			places.append(Vector3(s.road, s.there - reach, s.there + reach))
	var what: int = -1
	for q: Vector3 in places:
		for c: int in range(cell(int(q.x), q.y - DRIFT), cell(int(q.x), q.z + DRIFT) + 1):
			for j: int in _on.get(c, []):
				if j != i and from[j].distance_squared_to(middle) < far:
					var t: float = _meets(i, j, at, until if vel[j] == Vector2.ZERO or (races and not stops and state[j] == State.FLEEING) else minf(until, next[j]))
					if t < until:
						until = t
						what = j
			for v: Vector4 in _lying.get(c, []):
				if v.x < q.y or v.x > q.z:
					continue
				var t: float = _meets(i, int(v.w), at, until)
				if t < until:
					until = t
					what = int(v.w)
	if what >= 0 and until < next[i]:
		after[i] = Then.CRASH
		foe[i] = what
		_wake(i, maxf(until, at + 0.01))
	if stops and what >= 0 and what < cars and vel[what] != Vector2.ZERO and next[what] > at + SHOCK:
		_wake(what, at + SHOCK)
	return what < 0


## Where car i is at the time t if it brakes at the end of its leg.
func _braking(i: int, t: float) -> Vector3:
	if t <= next[i]:
		return pose(i, t)
	var q: Vector3 = pose(i, next[i])
	var rest: float = maxf(1.0 - (t - next[i]) / EASE, 0.0)
	var p: Vector2 = going(i, next[i]) * (1.0 - rest * rest * rest) * EASE / 3.0
	return Vector3(q.x + p.x, q.y + p.y, q.z)


## When car i, on the leg it takes up at the time `at`, gets within SLACK of
## `j`, a car on its own leg or what lies in the road; INF when not before
## `until`. It looks as far ahead at a time as they surely need for the gap on
## the side where they are furthest apart. Two that touch already may part, not
## come closer still.
func _meets(i: int, j: int, at: float, until: float) -> float:
	var drives: bool = j < cars
	var t: float = maxf(at, since[j]) if drives else at
	var vi: Vector2 = vel[i]
	var vj: Vector2 = vel[j] if drives else Vector2.ZERO
	var other: Vector3 = Vector3.ZERO if drives else pose(j, t)
	var d: Vector2 = (spot(j, t) if drives else Vector2(other.x, other.y)) - spot(i, t)
	var go: Vector2 = vj - vi
	var by: Vector2 = d + go * clampf(-d.dot(go) / maxf(go.length_squared(), 0.0001), 0.0, maxf(until - t, 0.0))
	var roll: float = (before[i] - vi).length() * _easing(i) / 3.0 + ((before[j] - vj).length() * _easing(j) / 3.0 if drives else 0.0)
	if by.length() > 5.4 + roll:  # nowhere near
		return INF
	var hi: Vector2 = half(i)
	var hj: Vector2 = half(j)
	var least: float = SLACK
	var was: float = t
	var races: bool = state[i] == State.FLEEING
	for n: int in 60:
		var gap: Vector3 = between(_braking(i, t) if races else pose(i, t), hi, pose(j, t) if drives else other, hj)
		if n == 0:
			least = minf(SLACK, gap.z - 0.001)
		if gap.z < least:
			break
		var way := Vector2(gap.x, gap.y)
		var stops: bool = races and t >= next[i]
		var closing: float = maxf(going(i, minf(t, next[i])).dot(way), 0.0 if stops else vi.dot(way)) + _swing(i, t)
		if drives:
			closing += _swing(j, t) - minf(going(j, t).dot(way), vj.dot(way))
		if closing < 0.03 and (stops or not races):
			return INF
		was = t
		t += maxf((gap.z - least) / maxf(closing, 0.001), 0.004)
		if races and not stops:
			t = minf(t, next[i])  # from there on it brakes
		if t >= until:
			return INF
	return was


## How fast (m/s, at most) car i's corners swing round from the time t on.
func _swing(i: int, t: float) -> float:
	if t >= since[i] + _easing(i):
		return 0.0
	return absf(turned[i]) * (1.5 if dent[i] < 2.0 else 3.0) / _easing(i) * 2.6


## The side on which two boxes (middle and yaw, half width and length) are
## furthest apart: the way there from a to b, and how far that is (z), below 0
## when they overlap.
static func between(a: Vector3, ha: Vector2, b: Vector3, hb: Vector2) -> Vector3:
	var d := Vector2(b.x - a.x, b.y - a.y)
	var fa := Vector2(-sin(a.z), -cos(a.z))
	var fb := Vector2(-sin(b.z), -cos(b.z))
	var c: float = absf(fa.dot(fb))
	var s: float = absf(fa.cross(fb))
	var ahead: float = absf(d.dot(fa)) - ha.y - hb.y * c - hb.x * s
	var beside: float = absf(d.cross(fa)) - ha.x - hb.y * s - hb.x * c
	var before_b: float = absf(d.dot(fb)) - hb.y - ha.y * c - ha.x * s
	var beside_b: float = absf(d.cross(fb)) - hb.x - ha.y * s - ha.x * c
	var gap: float = maxf(maxf(ahead, beside), maxf(before_b, beside_b))
	var way: Vector2 = fa if gap == ahead else (fa.orthogonal() if gap == beside else (fb if gap == before_b else fb.orthogonal()))
	way *= -1.0 if d.dot(way) < 0.0 else 1.0
	return Vector3(way.x, way.y, gap)


## Car i has come up against its `foe`, if that is still there. A bump takes
## away the speed that brought them together; a harder blow wrecks both, dents
## them where they meet and sends them off spinning. True when car i has no
## driver to go on.
## ponytail: all cars weigh the same, and what stands there for good does not budge.
func _crash(i: int, at: float) -> bool:
	var j: int = foe[i]
	var drives: bool = j < cars
	var a: Vector3 = pose(i, at)
	var b: Vector3 = pose(j, at)
	var gap: Vector3 = between(a, half(i), b, half(j))
	var way := Vector2(gap.x, gap.y)
	var p: Vector2 = (_nearest(b, a, half(i)) + _nearest(a, b, half(j))) * 0.5
	var ri: Vector2 = p - Vector2(a.x, a.y)
	var rj: Vector2 = p - Vector2(b.x, b.y)
	var vi: Vector2 = going(i, at)
	var vj: Vector2 = going(j, at) if drives else Vector2.ZERO
	var spin := Vector2(_turning(i, at), _turning(j, at) if drives else 0.0)
	var past_it: Vector2 = vi - ri.orthogonal() * -spin.x - vj + rj.orthogonal() * -spin.y  # where they touch
	var hard: float = past_it.dot(way)
	var wild: bool = state[i] == State.WRECKED
	if hard < 0.03 or gap.z > SLACK + 0.2 or (drives and state[j] == State.GONE):  # it has got out of the way
		if wild:
			_place(i, at, a, vi, spin.x)
			_slide(i, at)
		return wild
	if hard < BUMP or (state[i] == State.MOVING and (not drives or state[j] == State.MOVING)):
		var both: float = clampf(0.0, minf(vj.dot(way), vi.dot(way)), vi.dot(way))
		_place(i, at, a, vi + way * (both - vi.dot(way)), 0.0)
		if drives:
			_place(j, at, b, vj + way * maxf(both - vj.dot(way), 0.0), 0.0)
			if state[j] == State.WRECKED:
				_slide(j, at)
			else:
				after[j] = Then.GO_ON
				_wake(j, at)
		if wild:
			_slide(i, at)
		return wild
	var give: float = 1.0 + ri.cross(way) ** 2 / TWIST + (1.0 + rj.cross(way) ** 2 / TWIST if drives else 0.0)
	var blow: float = (1.0 + BOUNCE) * hard / give
	var scrape: Vector2 = past_it - way * hard
	var push: Vector2 = way * blow + scrape.normalized() * minf(GRIP * blow, scrape.length() / give)
	crashes.append(Vector3(p.x, p.y, hard))
	_knock(i, at, vi - push, spin.x + ri.cross(push) / TWIST, p, hard)
	if drives:
		_knock(j, at, vj + push, spin.y - rj.cross(push) / TWIST, p, hard)
		_slide(j, at)
	_slide(i, at)
	return true


## The point of box a (half `h`) nearest to the middle of `q`.
static func _nearest(q: Vector3, a: Vector3, h: Vector2) -> Vector2:
	var d := Vector2(q.x - a.x, q.y - a.y)
	var ahead := Vector2(-sin(a.z), -cos(a.z))
	return Vector2(a.x, a.y) + ahead * clampf(d.dot(ahead), -h.y, h.y) + ahead.orthogonal() * clampf(d.dot(ahead.orthogonal()), -h.x, h.x)


## A blow of `hard` m/s at `p` wrecks car i and sends it off at `v`, turning at
## `spin` radians a second: see _slide.
func _knock(i: int, at: float, v: Vector2, spin: float, p: Vector2, hard: float) -> void:
	var q: Vector3 = pose(i, at)
	var ahead := Vector2(-sin(q.z), -cos(q.z))
	var d: Vector2 = p - Vector2(q.x, q.y)
	var badly: float = clampf(roundf(hard / 4.0), 1.0, 6.0)
	if badly >= floorf(dent[i]) - 1.0:  # it shows the worst it had
		dent[i] = 1.0 + badly + minf(fposmod(atan2(d.dot(-ahead.orthogonal()), d.dot(ahead)) / TAU, 1.0), 0.999)
	state[i] = State.WRECKED
	_place(i, at, q, v, spin)


## Car i slides on until it stands, or hits something else.
func _slide(i: int, at: float) -> void:
	before[i] = _between_houses(i, from[i], before[i], SLIDE / 3.0)
	if (before[i].length() < 0.3 and absf(turned[i]) < 0.1) or not net.roads.has(road[i]):
		_bail(i, at)
		return
	after[i] = Then.GO_ON
	_file(i)
	_wake(i, at + SLIDE)
	_changed[i] = true
	_look_out(i, at)


## Car i is at `q` at the time `at`, rolling at `v` to a halt and turning at `spin`.
func _place(i: int, at: float, q: Vector3, v: Vector2, spin: float) -> void:
	from[i] = Vector2(q.x, q.y)
	before[i] = v
	vel[i] = Vector2.ZERO
	since[i] = at
	turned[i] = -spin * _easing(i) / 3.0
	facing[i] = q.z - turned[i]


## Radians a second car i turns at.
func _turning(i: int, at: float) -> float:
	var rest: float = _rest(i, at)
	return -turned[i] * (6.0 * rest * (1.0 - rest) / EASE if dent[i] < 2.0 else 3.0 * rest * rest / SLIDE)


## `v`, less what would take someone at `p` on road i through the houses in `time` s.
func _between_houses(i: int, p: Vector2, v: Vector2, time: float) -> Vector2:
	var rd: Road = net.roads.get(road[i])
	if rd == null:
		return v
	var across: float = (p + v * time).dot(rd.street.side) - rd.street.at
	var most: float = maxf(rd.street.width * 0.5 + cfg.sidewalk, absf(p.dot(rd.street.side) - rd.street.at))
	return v - rd.street.side * (across - clampf(across, -most, most)) / time


## Person i is killed and flung at `push` m/s for FLUNG s, but not through
## the houses. The body stays; the agent comes back as somebody else.
func _die(i: int, at: float, push: Vector2, crushed: bool, torn: float = 0.0) -> void:
	var p: Vector2 = spot(i, at)
	push = _between_houses(i, p, push, FLUNG)
	facing[i] = atan2(push.x, push.y) if push.length() > 1.0 else _rng.randf() * TAU
	turned[i] = 0.0
	var r: PackedFloat32Array = _person(i, p, push, at, floor_at(p + push * FLUNG), 2.0)
	r[8] = 1.0 if crushed else 0.0
	r[9] = torn
	new_dead.append(r)
	killed += 1
	_leave(i)
