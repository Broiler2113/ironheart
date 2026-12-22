class_name AmbientSim
extends RefCounted
## Spec v2.3 4.4 ambient life as data on the fight core's street grid: cars
## drive right of the centre lines and turn at crossings, people walk the
## sidewalks. Near the monster everyone flees along the streets away from
## it (evacuating cars form convoys on the outbound streets) and leaves the
## map at its edge; cars caught closer are abandoned where they stand. A
## crushed car stays a wreck and a person who is hit stays down (spec 5:
## nothing is deleted). No nodes: AmbientLife draws it.
##
## Agents move in straight legs: each sets off from `t` at `since` (the
## sim's clock) at `speed`, so the GPU moves them between events and the sim
## only wakes one at its next crossing (`next`) or when the monster nears.

enum State { MOVING, FLEEING, STOPPED, DOWN, GONE }

var cfg: AmbientConfig = null
var xs := PackedFloat32Array()  ## x of the street lines that run along z, sorted
var zs := PackedFloat32Array()  ## z of the street lines that run along x
var cars: int = 0  ## agents [0, cars) are cars, the rest people
var clock: float = 0.0
var axis := PackedByteArray()  ## 0: moving along x (on a z line), 1: along z
var line := PackedFloat32Array()  ## the street line it is on
var t := PackedFloat32Array()  ## where along it, at `since`
var dir := PackedFloat32Array()  ## +1 / -1 along it
var off := PackedFloat32Array()  ## offset across it (m)
var speed := PackedFloat32Array()
var since := PackedFloat32Array()  ## when it set off from t
var next := PackedFloat32Array()  ## when it reaches `goal`
var goal := PackedFloat32Array()  ## the next crossing ahead
var state := PackedByteArray()
var look := PackedFloat32Array()  ## cars: paint index; people: cycle phase, or yaw when down
var group := PackedInt32Array()  ## whose turns it takes (a crowd's first member; else itself)
var _rng := RandomNumberGenerator.new()
var _seed: int = 0


func setup(blocks: Array[Rect2], street: float, p_cfg: AmbientConfig, p_seed: int, n_cars: int, n_people: int) -> void:
	cfg = p_cfg
	_rng.seed = p_seed
	_seed = p_seed
	var x: Dictionary = {}
	var z: Dictionary = {}
	for b: Rect2 in blocks:
		x[snappedf(b.position.x - street * 0.5, 0.01)] = true
		x[snappedf(b.end.x + street * 0.5, 0.01)] = true
		z[snappedf(b.position.y - street * 0.5, 0.01)] = true
		z[snappedf(b.end.y + street * 0.5, 0.01)] = true
	xs = PackedFloat32Array(x.keys())
	xs.sort()
	zs = PackedFloat32Array(z.keys())
	zs.sort()
	cars = n_cars
	var n: int = n_cars + n_people
	axis.resize(n)  # each by name: a packed array read out of an Array is a copy
	state.resize(n)
	line.resize(n)
	t.resize(n)
	dir.resize(n)
	off.resize(n)
	speed.resize(n)
	since.resize(n)
	next.resize(n)
	goal.resize(n)
	look.resize(n)
	group.resize(n)
	var left: int = 0  ## members still to place behind the crowd's first
	for i: int in n:
		group[i] = i
		if i > cars and left > 0:  # walks a step behind the one before, in its crowd
			left -= 1
			group[i] = group[i - 1]
			axis[i] = axis[i - 1]
			line[i] = line[i - 1]
			dir[i] = dir[i - 1]
			t[i] = t[i - 1] - dir[i] * _rng.randf_range(0.6, 1.6)
			off[i] = signf(off[i - 1]) * (street * 0.5 + cfg.sidewalk * _rng.randf_range(0.3, 1.4))
			look[i] = _rng.randf()
			speed[i] = cfg.walk_speed
			state[i] = State.MOVING
			_set_off(i, 0.0)
			if goal[i] != goal[i - 1]:  # not behind a crossing it would turn at alone: beside the one before
				t[i] = t[i - 1]
				_set_off(i, 0.0)
			continue
		if i >= cars:
			left = _rng.randi_range(0, maxi(cfg.crowd, 1) - 1)
		axis[i] = _rng.randi() % 2
		var lines: PackedFloat32Array = zs if axis[i] == 0 else xs
		var along: PackedFloat32Array = xs if axis[i] == 0 else zs
		line[i] = lines[_rng.randi() % lines.size()]
		t[i] = _rng.randf_range(along[0], along[along.size() - 1])
		dir[i] = 1.0 if _rng.randf() < 0.5 else -1.0
		state[i] = State.MOVING
		if i < cars:
			look[i] = float(_rng.randi() % maxi(cfg.car_colors.size(), 1))
			speed[i] = cfg.car_speed
			_lane(i)
		else:
			look[i] = _rng.randf()
			speed[i] = cfg.walk_speed
			off[i] = (street * 0.5 + cfg.sidewalk) * (1.0 if _rng.randf() < 0.5 else -1.0)
		_set_off(i, 0.0)


func count() -> int:
	return state.size()


## Agent i's place on the ground now (map metres).
func position(i: int) -> Vector3:
	return _at(i, t[i] + dir[i] * speed[i] * (clock - since[i]))


## Where it set off from at `since`.
func anchor(i: int) -> Vector3:
	return _at(i, t[i])


## The way it faces (unit, flat).
func heading(i: int) -> Vector3:
	return Vector3(dir[i], 0.0, 0.0) if axis[i] == 0 else Vector3(0.0, 0.0, dir[i])


## Advances the clock by dt and wakes agents first, first + stride, ...
## (each wakes every `stride` steps; one whose crossing came between catches
## up exactly). `threat` is the monster (has_threat false when there is
## none). Returns the agents whose leg changed, to redraw.
func step(dt: float, threat: Vector3, has_threat: bool, first: int = 0, stride: int = 1) -> PackedInt32Array:
	clock += dt
	var changed := PackedInt32Array()
	for i: int in range(first, count(), stride):
		var s: int = state[i]
		if s >= State.STOPPED:
			continue
		var was: float = since[i]
		var p: Vector3 = position(i)
		var d: float = Vector2(p.x - threat.x, p.z - threat.z).length() if has_threat else INF
		if i < cars and d < cfg.abandon_radius:
			_halt(i, State.STOPPED)  # abandoned where it stands
			changed.append(i)
			continue
		if d < cfg.flee_radius and s == State.MOVING:
			state[i] = State.FLEEING
			var away: float = (p.x - threat.x) if axis[i] == 0 else (p.z - threat.z)
			t[i] = p.x if axis[i] == 0 else p.z
			if absf(away) > 1.0:
				dir[i] = signf(away)
			if i < cars:
				_lane(i)
			else:
				speed[i] = cfg.run_speed
			_set_off(i, clock)
		var guard: int = 0
		while next[i] <= clock and state[i] < State.STOPPED and guard < 8:
			_arrive(i, threat)
			guard += 1
		if since[i] != was or state[i] != s:
			changed.append(i)
	return changed


## At its goal crossing (at time `next`): turn, carry on, turn back at the
## map's edge, or leave it when fleeing.
func _arrive(i: int, threat: Vector3) -> void:
	var at: float = next[i]
	var c: float = goal[i]
	t[i] = c
	var along: PackedFloat32Array = xs if axis[i] == 0 else zs
	var edge: bool = (c <= along[0] and dir[i] < 0.0) or (c >= along[along.size() - 1] and dir[i] > 0.0)
	if edge and state[i] == State.FLEEING:
		since[i] = at
		speed[i] = 0.0
		next[i] = INF
		state[i] = State.GONE  # out of the map
		return
	var turn: float = _turn_at(i, c, threat)
	if turn != 0.0:  # onto the crossing street
		var was: float = line[i]
		axis[i] = 1 - axis[i]
		line[i] = c
		t[i] = was
		dir[i] = turn
		if i < cars:
			_lane(i)
	elif edge:
		dir[i] = -dir[i]
		if i < cars:
			_lane(i)
	_set_off(i, at)


## The direction to take on the street crossing at c, or 0 to go straight.
func _turn_at(i: int, c: float, threat: Vector3) -> float:
	if state[i] == State.FLEEING:
		var p: Vector3 = Vector3(c, 0.0, line[i]) if axis[i] == 0 else Vector3(line[i], 0.0, c)
		var away := Vector2(p.x - threat.x, p.z - threat.z).normalized()
		var straight: float = away.x * dir[i] if axis[i] == 0 else away.y * dir[i]
		var across: float = away.y if axis[i] == 0 else away.x  # along the crossing street's + direction
		if absf(across) > straight:
			return signf(across) if absf(across) > 0.01 else (1.0 if _roll(i, c, 1) < 0.5 else -1.0)
		return 0.0
	if _roll(i, c, 0) < cfg.turn_chance:
		return 1.0 if _roll(i, c, 1) < 0.5 else -1.0
	return 0.0


## A draw in [0, 1) fixed by the agent, where it is and what for, so a path
## does not depend on when the agent is woken.
func _roll(i: int, c: float, what: int) -> float:
	return float(hash([group[i], roundi(c * 10.0), roundi(line[i] * 10.0), what, _seed]) % 10007) / 10007.0


## Sets off from t at time `at` towards the next crossing ahead.
func _set_off(i: int, at: float) -> void:
	since[i] = at
	var along: PackedFloat32Array = xs if axis[i] == 0 else zs
	var k: int = along.bsearch(t[i] + 0.01, false) if dir[i] > 0.0 else along.bsearch(t[i] - 0.01, true) - 1
	k = clampi(k, 0, along.size() - 1)
	goal[i] = along[k]
	next[i] = at + absf(along[k] - t[i]) / maxf(speed[i], 0.01)


## Stops it for good where it is now.
func _halt(i: int, s: State) -> void:
	var p: Vector3 = position(i)
	t[i] = p.x if axis[i] == 0 else p.z
	since[i] = clock
	speed[i] = 0.0
	next[i] = INF
	state[i] = s


## A car's lane: right of the centre line for the way it drives.
func _lane(i: int) -> void:
	off[i] = cfg.car_lane * dir[i] * (1.0 if axis[i] == 0 else -1.0)


func _at(i: int, along: float) -> Vector3:
	if axis[i] == 0:
		return Vector3(along, 0.0, line[i] + off[i])
	return Vector3(line[i] + off[i], 0.0, along)


## Wrecks the cars and knocks down the people within `radius` of `at`;
## returns them. They stay where they are.
func crush(at: Vector3, radius: float) -> PackedInt32Array:
	var hit := PackedInt32Array()
	for i: int in count():
		var r: float = radius + (2.0 if i < cars else 0.3)
		if state[i] >= State.DOWN or absf(line[i] + off[i] - (at.z if axis[i] == 0 else at.x)) > r:
			continue  # dead, or on a street line too far across
		var p: Vector3 = position(i)
		if Vector2(p.x - at.x, p.z - at.z).length_squared() < r * r:
			_halt(i, State.DOWN)
			if i >= cars:
				look[i] = _rng.randf() * TAU
			hit.append(i)
	return hit
