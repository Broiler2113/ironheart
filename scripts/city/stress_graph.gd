class_name StressGraph
extends RefCounted
## Load paths (spec v2.3 6.2) over a BuildingGrid. Each live cell's weight,
## plus what the grounded column above it carries, flows sideways down the
## distance field to the nearest grounded columns on its floor (split evenly
## between equally near ones, up to max_span cells: the same reach as the
## grid's support pass), and every grounded column hands its load to the
## column below. Ground-floor cells that are not columns rest on the ground.
##
## Capacity: the intact building's design load on each column times the
## structure's safety factor, lowered in proportion to the column's damage
## and by fire (`heat`). `failures()` takes the worst overloaded column, kills
## it, re-solves and repeats: one failure moves its load to the neighbours,
## which may fail in turn (progressive collapse, in order). A ductile
## material (steel) buckles while the overload stays within its ductility and
## fails after buckle_time; past it, at once. Deterministic: ties go to the
## lowest index.

var grid: BuildingGrid = null
var structure: MaterialDef = null
var mass := PackedFloat32Array()  ## kg per cell
var capacity := PackedFloat32Array()  ## kg a column holds intact
var carried := PackedFloat32Array()  ## kg each live cell carries (last solve)
var grounded := PackedByteArray()  ## columns on an unbroken column stack (last solve)
var heat := PackedFloat32Array()  ## strength lost to fire, 0 .. fire_loss_max
var buckling := PackedFloat32Array()  ## seconds a column has buckled
## Share of its capacity a column keeps as its HP runs out (CityLayout
## .damaged_strength): 0 scales capacity with HP alone.
var residual: float = 0.0
var supported := PackedByteArray()  ## live cells with a load path (last solve): BuildingGrid.supported's rule
var _cols := PackedInt32Array()  ## column cells, lowest floor first
## A solve in progress (begin / step): the next floor down, -1 when none
## runs; it fills the _next arrays, which replace the last solve's when done.
var _y: int = -1
var _next_carried := PackedFloat32Array()
var _next_grounded := PackedByteArray()
var _next_supported := PackedByteArray()


static func build(g: BuildingGrid, p_structure: MaterialDef, facade: MaterialDef) -> StressGraph:
	var s := StressGraph.new()
	s.grid = g
	s.structure = p_structure
	var n: int = g.size()
	for a: PackedFloat32Array in [s.mass, s.capacity, s.carried, s.heat, s.buckling]:
		a.resize(n)
		a.fill(0.0)
	var vol: float = g.cell.x * g.cell.y * g.cell.z
	for i: int in n:
		if g.type[i] == BuildingGrid.Cell.COLUMN:
			s._cols.append(i)
		if g.type[i] != BuildingGrid.Cell.EMPTY:
			var m: MaterialDef = facade if g.type[i] == BuildingGrid.Cell.WALL else p_structure
			s.mass[i] = vol * m.fill * m.density
	s.solve()
	for i: int in n:
		if s.grounded[i] != 0:
			s.capacity[i] = s.carried[i] * p_structure.safety_factor
	return s


## Loads of the grid as it stands now, in one go.
func solve() -> void:
	begin()
	step(grid.size())


func solving() -> bool:
	return _y >= 0


## Starts a solve that step() carries on, a few floors at a time (spec v2.3
## 2.6: a tall building's solve is spread over frames). Until it ends,
## carried, grounded and supported keep the last solve's values.
func begin() -> void:
	var n: int = grid.size()
	var layer: int = grid.nx * grid.nz
	_next_carried.resize(n)
	_next_carried.fill(0.0)
	_next_grounded.resize(n)
	_next_grounded.fill(0)
	_next_supported.resize(n)
	_next_supported.fill(0)
	var alive: PackedByteArray = grid.alive
	for i: int in _cols:
		if alive[i] != 0 and (i < layer or _next_grounded[i - layer] != 0):
			_next_grounded[i] = 1
	_y = grid.ny - 1


## Solves floors from the top down until at least `cells` cells are done;
## true when the solve is finished (its results are then current).
func step(cells: int) -> bool:
	var layer: int = grid.nx * grid.nz
	var done: int = 0
	while _y >= 0 and done < cells:
		_floor(_y)
		_y -= 1
		done += layer
	if _y >= 0:
		return false
	var t: PackedFloat32Array = carried
	carried = _next_carried
	_next_carried = t
	var g: PackedByteArray = grounded
	grounded = _next_grounded
	_next_grounded = g
	var u: PackedByteArray = supported
	supported = _next_supported
	_next_supported = u
	return true


## Floor y's loads: its cells' own weight plus what the grounded columns
## above hand down, routed to its grounded columns.
func _floor(y: int) -> void:
	var g: BuildingGrid = grid
	var nx: int = g.nx
	var span: int = g.max_span
	var layer: int = g.nx * g.nz
	# Read-only locals: a member lookup per cell doubles the cost.
	var alive: PackedByteArray = g.alive
	var own: PackedFloat32Array = mass
	var carried_n: PackedFloat32Array = _next_carried
	var grounded_n: PackedByteArray = _next_grounded
	var supported_n: PackedByteArray = _next_supported
	var acc := PackedFloat32Array()
	acc.resize(layer)
	var base: int = y * layer
	var top: bool = y == g.ny - 1
	for k: int in layer:
		var i: int = base + k
		if alive[i] != 0:
			acc[k] = own[i] + (carried_n[i + layer] if not top and grounded_n[i + layer] != 0 else 0.0)
	if y == 0:
		for k: int in layer:
			carried_n[k] = acc[k]
			supported_n[k] = alive[k]
		_next_carried = carried_n
		_next_supported = supported_n
		return
	# Distance field from the floor's grounded columns through live cells.
	var dist := PackedInt32Array()
	dist.resize(layer)
	dist.fill(-1)
	var queue := PackedInt32Array()
	queue.resize(layer)
	var tail: int = 0
	for k: int in layer:
		if grounded_n[base + k] != 0:
			dist[k] = 0
			queue[tail] = k
			tail += 1
	var head: int = 0
	while head < tail:
		var k: int = queue[head]
		head += 1
		var d: int = dist[k] + 1
		if d > span:
			continue
		var x: int = k % nx
		var j: int = k - nx
		if j >= 0 and dist[j] < 0 and alive[base + j] != 0:
			dist[j] = d
			queue[tail] = j
			tail += 1
		j = k + nx
		if j < layer and dist[j] < 0 and alive[base + j] != 0:
			dist[j] = d
			queue[tail] = j
			tail += 1
		j = k - 1
		if x > 0 and dist[j] < 0 and alive[base + j] != 0:
			dist[j] = d
			queue[tail] = j
			tail += 1
		j = k + 1
		if x < nx - 1 and dist[j] < 0 and alive[base + j] != 0:
			dist[j] = d
			queue[tail] = j
			tail += 1
	# Farthest first, each cell's load down the field to its nearer
	# neighbours (hot path: no calls or allocations).
	for q: int in range(tail - 1, -1, -1):
		var k: int = queue[q]
		supported_n[base + k] = 1
		var want: int = dist[k] - 1
		if want < 0:
			carried_n[base + k] = acc[k]
			continue
		var x: int = k % nx
		var up: bool = k >= nx and dist[k - nx] == want
		var down: bool = k + nx < layer and dist[k + nx] == want
		var left: bool = x > 0 and dist[k - 1] == want
		var right: bool = x < nx - 1 and dist[k + 1] == want
		var share: float = acc[k] / float(int(up) + int(down) + int(left) + int(right))
		if up:
			acc[k - nx] += share
		if down:
			acc[k + nx] += share
		if left:
			acc[k - 1] += share
		if right:
			acc[k + 1] += share
		carried_n[base + k] = acc[k]
	# Packed arrays copy on write: put the filled ones back.
	_next_carried = carried_n
	_next_supported = supported_n


## Load over what column i holds now (damage and fire taken off).
func ratio(i: int) -> float:
	var hp: float = lerpf(residual, 1.0, clampf(grid.hp[i] / grid.max_hp[i], 0.05, 1.0)) if grid.max_hp[i] > 0.0 else 1.0
	return carried[i] / maxf(capacity[i] * hp * (1.0 - heat[i]), 0.001)


## Up to `max_n` columns that fail now, in the order they go (each is
## killed on the grid). `dt`: seconds since the last call, for buckling.
func failures(dt: float, max_n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	while out.size() < max_n:
		solve()
		var worst: int = worst_column(dt if out.is_empty() else 0.0)
		if worst < 0:
			break
		grid.kill(worst)
		out.append(worst)
	return out


## The column that fails first on the last solve, or -1; buckling columns
## count `dt` more seconds.
func worst_column(dt: float) -> int:
	var worst: int = -1
	var worst_r: float = 1.0
	for i: int in _cols:
		if grounded[i] == 0:
			continue
		var hp: float = lerpf(residual, 1.0, clampf(grid.hp[i] / grid.max_hp[i], 0.05, 1.0)) if grid.max_hp[i] > 0.0 else 1.0
		var r: float = carried[i] / maxf(capacity[i] * hp * (1.0 - heat[i]), 0.001)
		if r <= 1.0:
			continue
		if structure.ductility > 0.0 and r <= 1.0 + structure.ductility:
			buckling[i] += dt
			if buckling[i] < structure.buckle_time:
				continue
		if r > worst_r:
			worst = i
			worst_r = r
	return worst


## Live cells without a load path as of the last solve, lowest first (the
## same cells as BuildingGrid.unsupported, without a second pass).
func unsupported() -> PackedInt32Array:
	var out := PackedInt32Array()
	var alive: PackedByteArray = grid.alive
	for i: int in alive.size():
		if alive[i] != 0 and supported[i] == 0:
			out.append(i)
	return out


## Columns buckling now (bent, not yet failed).
func buckled() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i: int in _cols:
		if buckling[i] > 0.0 and grid.alive[i] != 0:
			out.append(i)
	return out


## Column cells, lowest floor first.
func columns() -> PackedInt32Array:
	return _cols


## Fire under cell i for `dt` seconds: a WEAKENS structure loses strength.
func warm(i: int, dt: float) -> void:
	if structure.fire == MaterialDef.Burn.WEAKENS:
		heat[i] = minf(heat[i] + structure.fire_weaken_rate * dt, structure.fire_loss_max)


## Spec 6.2 toppling: a band of `cells` breaking off whose lowest floor still
## rests on live cells under part of it rotates about the support's far edge
## before it falls. Returns {hinge (grid space, on the band's base), axis,
## dir, held: the cells it rests on} or {} when it drops straight (no support under it, or all of it).
static func topple(g: BuildingGrid, cells: PackedInt32Array) -> Dictionary:
	var layer: int = g.nx * g.nz
	var lowest: int = g.ny
	for i: int in cells:
		lowest = mini(lowest, g.coords(i).y)
	if lowest <= 0 or lowest >= g.ny:
		return {}
	var c := Vector2.ZERO
	var under := Vector2.ZERO
	var held: Array[int] = []
	var seen: Dictionary = {}
	var base: int = 0
	var below: int = 0
	for i: int in cells:
		var p: Vector3 = g.center(i)
		c += Vector2(p.x, p.z)
		var q: Vector3i = g.coords(i)
		if q.y != lowest:
			continue
		base += 1
		if g.alive[i - layer] != 0:
			below += 1
		# What it still rests on: the cell below, and live cells beside it on
		# its floor (a span torn from the standing deck hinges at the tear).
		for d: Vector3i in [Vector3i(0, -1, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var r: Vector3i = q + d
			if g.inside(r.x, r.y, r.z):
				var j: int = g.idx(r.x, r.y, r.z)
				if g.alive[j] != 0 and not seen.has(j):
					seen[j] = true
					held.append(j)
					under += Vector2(g.center(j).x, g.center(j).z)
	if held.is_empty() or below == base:
		return {}
	c /= float(cells.size())
	under /= float(held.size())
	var d: Vector2 = c - under
	if d.length() < g.cell.x * 0.25:
		return {}
	d = d.normalized()
	var reach: float = -INF
	for j: int in held:
		var p := Vector2(g.center(j).x, g.center(j).z)
		reach = maxf(reach, (p - under).dot(d) + absf(d.x) * g.cell.x * 0.5 + absf(d.y) * g.cell.z * 0.5)
	var over: float = (c - under).dot(d)
	if reach > over:  # its middle is not past the edge: turning over it would lift it
		if below == 0:
			return {}  # a span held at both ends drops
		reach = over
	var h: Vector2 = under + d * reach
	var d3 := Vector3(d.x, 0.0, d.y)
	return {"hinge": Vector3(h.x, float(lowest) * g.cell.y, h.y), "axis": Vector3.UP.cross(d3).normalized(), "dir": d3, "held": held}
