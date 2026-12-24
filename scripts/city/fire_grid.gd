class_name FireGrid
extends RefCounted
## Fire spread (spec v2 13.6): a 2D cellular automaton over the map in
## square cells. Each cell has fuel (0..1: buildings and parks burn, streets
## barely) and moisture (weather); burning cells use up their fuel and light
## their neighbours with a chance that grows with the neighbour's fuel,
## falls with its moisture and leans with the wind; embers jump a few cells
## downwind in a strong wind. Pure logic: City steps it a few times a second
## and turns newly burning cells into Fire nodes.

enum State { UNBURNT, BURNING, BURNT }

const NEIGHBOURS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

var origin := Vector2.ZERO
var cell: float = 4.0
var w: int = 0
var h: int = 0
var fuel := PackedFloat32Array()
var moisture := PackedFloat32Array()
var state := PackedByteArray()
var burning: Array[int] = []
## Wind (m/s, x/z on the map).
var wind := Vector2.ZERO

## Ignition chance per second for a dry, fuelled neighbour in still air.
var spread_rate: float = 0.0
## Fuel used per second while burning (a full cell burns 1 / burn_rate s).
var burn_rate: float = 0.0
## Spread multiplier per m/s of wind along the direction (negative against).
var wind_factor: float = 0.0
## Ember chance per second per m/s of wind, and how far (cells) they fly.
var ember_chance: float = 0.0
var ember_range: int = 0
var rng := RandomNumberGenerator.new()


func setup(p_origin: Vector2, size: Vector2, p_cell: float, layout: CityLayout, p_seed: int) -> void:
	origin = p_origin
	cell = p_cell
	w = maxi(ceili(size.x / cell), 1)
	h = maxi(ceili(size.y / cell), 1)
	fuel.resize(w * h)
	fuel.fill(0.0)
	moisture.resize(w * h)
	moisture.fill(0.0)
	state.resize(w * h)
	state.fill(State.UNBURNT)
	spread_rate = layout.fire_spread_rate
	burn_rate = layout.fire_burn_rate
	wind_factor = layout.fire_wind_factor
	ember_chance = layout.fire_ember_chance
	ember_range = layout.fire_ember_range
	rng.seed = p_seed


func index(p: Vector2) -> int:
	var c: Vector2i = Vector2i(floori((p.x - origin.x) / cell), floori((p.y - origin.y) / cell))
	return c.x + c.y * w if c.x >= 0 and c.y >= 0 and c.x < w and c.y < h else -1


func center(i: int) -> Vector2:
	return origin + (Vector2(i % w, floori(float(i) / float(w))) + Vector2(0.5, 0.5)) * cell


## Fuel for the cells of a convex outline that have not burnt yet.
func set_fuel(area: PackedVector2Array, amount: float) -> void:
	_each(area, func(i: int) -> void:
		if state[i] == State.UNBURNT:
			fuel[i] = amount)


func set_moisture(area: PackedVector2Array, amount: float) -> void:
	_each(area, func(i: int) -> void: moisture[i] = clampf(amount, 0.0, 1.0))


## Calls `f` with every cell whose middle lies in a convex outline.
func _each(area: PackedVector2Array, f: Callable) -> void:
	var box: Rect2 = StreetPlan.bounds(area)
	for y: int in range(maxi(floori((box.position.y - origin.y) / cell), 0), mini(ceili((box.end.y - origin.y) / cell), h)):
		var z: float = origin.y + (float(y) + 0.5) * cell
		var from: float = INF
		var to: float = -INF
		for i: int in area.size():
			var a: Vector2 = area[i]
			var b: Vector2 = area[(i + 1) % area.size()]
			if (a.y <= z) != (b.y <= z):
				var x: float = lerpf(a.x, b.x, (z - a.y) / (b.y - a.y))
				from = minf(from, x)
				to = maxf(to, x)
		if from < to:
			for x: int in range(maxi(ceili((from - origin.x) / cell - 0.5), 0), mini(floori((to - origin.x) / cell + 0.5), w)):
				f.call(x + y * w)


## Sets a cell burning if it has fuel. Returns true if it caught.
func ignite(p: Vector2) -> bool:
	return _ignite(index(p), burning)


func _ignite(i: int, into: Array[int]) -> bool:
	if i < 0 or state[i] != State.UNBURNT or fuel[i] <= 0.0:
		return false
	state[i] = State.BURNING
	into.append(i)
	return true


func is_burning(p: Vector2) -> bool:
	var i: int = index(p)
	return i >= 0 and state[i] == State.BURNING


## Advances `dt` seconds. Returns the cells that caught fire.
func step(dt: float) -> Array[int]:
	var lit: Array[int] = []
	var still: Array[int] = []
	var gust: float = wind.length()
	for i: int in burning:
		fuel[i] -= burn_rate * dt
		if fuel[i] <= 0.0:
			fuel[i] = 0.0
			state[i] = State.BURNT
			continue
		still.append(i)
		var c := Vector2i(i % w, floori(float(i) / float(w)))
		for d: Vector2i in NEIGHBOURS:
			var n := c + d
			if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h:
				continue
			var j: int = n.x + n.y * w
			if state[j] != State.UNBURNT or fuel[j] <= 0.0:
				continue
			var dir: Vector2 = Vector2(d).normalized()
			var lean: float = maxf(1.0 + wind_factor * dir.dot(wind), 0.05)
			var chance: float = spread_rate * dt * fuel[j] * (1.0 - moisture[j]) * lean / Vector2(d).length()
			if rng.randf() < chance:
				_ignite(j, lit)
		if gust > 0.0 and rng.randf() < ember_chance * gust * dt:
			var to: Vector2 = Vector2(c) + wind / gust * float(rng.randi_range(2, maxi(ember_range, 2)))
			var j: int = roundi(to.x) + roundi(to.y) * w
			if to.x >= 0.0 and to.y >= 0.0 and to.x < float(w) and to.y < float(h) and moisture[j] < 0.8:
				_ignite(j, lit)
	burning = still
	burning.append_array(lit)
	return lit
