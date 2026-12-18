class_name SmokeGrid
extends RefCounted
## Smoke and dust (spec v2 13.7) as a low-resolution 2D density grid over
## the map: fires, collapses and blasts add to it, the wind carries it
## (semi-Lagrangian advection) and it thins out. Lock-on reads the smoke
## between the mech and its target (`along`). This is the CPU path; it is
## drawn with the particle smoke the effects already spawn.
##
## Only the touched region is advected. On the 1.28 km arena the full grid is
## ~13k cells, but a few fires occupy a few hundred, which keeps the 0.25 s
## tick out of the frame-time spike budget.

const ACTIVE_EPSILON: float = 0.0005

var origin := Vector2.ZERO
var cell: float = 8.0
var w: int = 0
var h: int = 0
var density := PackedFloat32Array()
var wind := Vector2.ZERO
## Share of the smoke left after one second.
var keep_per_second: float = 1.0

var _next := PackedFloat32Array()
var _lo := Vector2i.ZERO
var _hi := Vector2i(-1, -1)
var _active_cells: int = 0
## Diagnostics: cells visited by the last step (perf_budget reads this).
var last_step_cells: int = 0


func setup(p_origin: Vector2, size: Vector2, p_cell: float, p_keep: float) -> void:
	origin = p_origin
	cell = p_cell
	w = maxi(ceili(size.x / cell), 1)
	h = maxi(ceili(size.y / cell), 1)
	density.resize(w * h)
	density.fill(0.0)
	_next.resize(w * h)
	_next.fill(0.0)
	keep_per_second = p_keep
	_lo = Vector2i.ZERO
	_hi = Vector2i(-1, -1)
	_active_cells = 0
	last_step_cells = 0


## Adds smoke at `p` (density units, up to 1 per cell).
func add(p: Vector2, amount: float) -> void:
	if amount <= 0.0 or w <= 0 or h <= 0:
		return
	var c: Vector2 = (p - origin) / cell
	var x: int = floori(c.x)
	var y: int = floori(c.y)
	if x < 0 or y < 0 or x >= w or y >= h:
		return
	var i: int = x + y * w
	var before: float = density[i]
	density[i] = minf(before + amount, 1.0)
	if density[i] > ACTIVE_EPSILON:
		if before <= ACTIVE_EPSILON:
			_active_cells += 1
		_expand(x, y)


func _expand(x: int, y: int) -> void:
	if _hi.x < _lo.x:
		_lo = Vector2i(x, y)
		_hi = Vector2i(x, y)
		return
	_lo.x = mini(_lo.x, x)
	_lo.y = mini(_lo.y, y)
	_hi.x = maxi(_hi.x, x)
	_hi.y = maxi(_hi.y, y)


## Number of cells currently holding smoke (0 means the map is clear).
func active_count() -> int:
	return _active_cells


## Density at a map point (bilinear; 0 off the grid).
func sample(p: Vector2) -> float:
	var c: Vector2 = (p - origin) / cell - Vector2(0.5, 0.5)
	var x0: int = floori(c.x)
	var y0: int = floori(c.y)
	var f: Vector2 = c - Vector2(x0, y0)
	return lerpf(lerpf(_at(x0, y0), _at(x0 + 1, y0), f.x), lerpf(_at(x0, y0 + 1), _at(x0 + 1, y0 + 1), f.x), f.y)


func _at(x: int, y: int) -> float:
	return density[x + y * w] if x >= 0 and y >= 0 and x < w and y < h else 0.0


func step(dt: float) -> void:
	last_step_cells = 0
	if w <= 0 or h <= 0:
		return
	_next.fill(0.0)
	var swap: PackedFloat32Array = density
	if _active_cells <= 0:
		density = _next
		_next = swap
		_lo = Vector2i.ZERO
		_hi = Vector2i(-1, -1)
		return
	var fade: float = pow(keep_per_second, dt)
	var back: Vector2 = wind * dt
	# Advection can pull smoke in from just outside the region that was hot on
	# the previous tick; leave one cell plus the wind displacement as margin.
	var margin := Vector2i(ceili(absf(back.x) / cell) + 2, ceili(absf(back.y) / cell) + 2)
	var x0: int = maxi(_lo.x - margin.x, 0)
	var y0: int = maxi(_lo.y - margin.y, 0)
	var x1: int = mini(_hi.x + margin.x, w - 1)
	var y1: int = mini(_hi.y + margin.y, h - 1)
	var next_lo := Vector2i(w, h)
	var next_hi := Vector2i(-1, -1)
	var count: int = 0
	for y: int in range(y0, y1 + 1):
		for x: int in range(x0, x1 + 1):
			last_step_cells += 1
			var p: Vector2 = origin + (Vector2(x, y) + Vector2(0.5, 0.5)) * cell
			var v: float = sample(p - back) * fade
			if v <= ACTIVE_EPSILON:
				continue
			var i: int = x + y * w
			_next[i] = v
			count += 1
			if next_hi.x < next_lo.x:
				next_lo = Vector2i(x, y)
				next_hi = Vector2i(x, y)
			else:
				next_lo.x = mini(next_lo.x, x)
				next_lo.y = mini(next_lo.y, y)
				next_hi.x = maxi(next_hi.x, x)
				next_hi.y = maxi(next_hi.y, y)
	density = _next
	_next = swap
	_lo = next_lo
	_hi = next_hi
	_active_cells = count


## Smoke between two map points: density integrated over the distance (m).
func along(a: Vector2, b: Vector2) -> float:
	if _active_cells <= 0:
		return 0.0
	var d: float = a.distance_to(b)
	var n: int = maxi(ceili(d / (cell * 0.5)), 1)
	var total: float = 0.0
	for k: int in n:
		total += sample(a.lerp(b, (float(k) + 0.5) / float(n)))
	return total * d / float(n)
