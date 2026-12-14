class_name SmokeGrid
extends RefCounted
## Smoke and dust (spec v2 13.7) as a low-resolution 2D density grid over
## the map: fires, collapses and blasts add to it, the wind carries it
## (semi-Lagrangian advection) and it thins out. Lock-on reads the smoke
## between the mech and its target (`along`). This is the CPU path; it is
## drawn with the particle smoke the effects already spawn.

var origin := Vector2.ZERO
var cell: float = 8.0
var w: int = 0
var h: int = 0
var density := PackedFloat32Array()
var wind := Vector2.ZERO
## Share of the smoke left after one second.
var keep_per_second: float = 1.0

var _next := PackedFloat32Array()


func setup(p_origin: Vector2, size: Vector2, p_cell: float, p_keep: float) -> void:
	origin = p_origin
	cell = p_cell
	w = maxi(ceili(size.x / cell), 1)
	h = maxi(ceili(size.y / cell), 1)
	density.resize(w * h)
	density.fill(0.0)
	_next.resize(w * h)
	keep_per_second = p_keep


## Adds smoke at `p` (density units, up to 1 per cell).
func add(p: Vector2, amount: float) -> void:
	var c: Vector2 = (p - origin) / cell
	var x: int = floori(c.x)
	var y: int = floori(c.y)
	if x >= 0 and y >= 0 and x < w and y < h:
		density[x + y * w] = minf(density[x + y * w] + amount, 1.0)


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
	var fade: float = pow(keep_per_second, dt)
	var back: Vector2 = wind * dt
	for y: int in h:
		for x: int in w:
			var p: Vector2 = origin + (Vector2(x, y) + Vector2(0.5, 0.5)) * cell
			_next[x + y * w] = sample(p - back) * fade
	var t: PackedFloat32Array = density
	density = _next
	_next = t


## Smoke between two map points: density integrated over the distance (m).
func along(a: Vector2, b: Vector2) -> float:
	var d: float = a.distance_to(b)
	var n: int = maxi(ceili(d / (cell * 0.5)), 1)
	var total: float = 0.0
	for k: int in n:
		total += sample(a.lerp(b, (float(k) + 0.5) / float(n)))
	return total * d / float(n)
