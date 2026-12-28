class_name BuildingGrid
extends RefCounted
## One building's structural cells (spec 9.2) without scene nodes: a grid of
## floors x columns x rows in packed arrays, cell damage in cell space, the
## support (connectivity) pass, and merged collision boxes. Local space has
## its origin at the footprint's centre on the ground.
##
## Support: the ground floor rests on the ground. Above it, a column is
## grounded when an unbroken stack of live columns runs from it down to the
## ground, and each floor carries load sideways through its live cells (a
## wall cell includes its strip of floor) up to max_span cells from a
## grounded column. Only column stacks hold floors up: walls and slabs are
## not load-bearing.

enum Cell { EMPTY, COLUMN, WALL, SLAB }

const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var nx: int = 0
var ny: int = 0
var nz: int = 0
## Cell size: width, floor height, depth.
var cell: Vector3 = Vector3.ONE
var max_span: int = 3
var type: PackedByteArray = PackedByteArray()
var hp: PackedFloat32Array = PackedFloat32Array()
var max_hp: PackedFloat32Array = PackedFloat32Array()
## Cells the last damage() call hurt without destroying.
var hurt: PackedInt32Array = PackedInt32Array()
## Cells the last damage() call broke beyond its `core`: still there, for the
## caller to drop.
var torn: PackedInt32Array = PackedInt32Array()
var alive: PackedByteArray = PackedByteArray()
var alive_count: int = 0


func size() -> int:
	return nx * ny * nz


## The damage to keep while the building's chunk is unloaded (spec v2
## 12.4); restore() puts it back on a fresh grid of the same building.
func record() -> Dictionary:
	return {"hp": hp.duplicate(), "alive": alive.duplicate()}


func restore(r: Dictionary) -> void:
	hp = (r["hp"] as PackedFloat32Array).duplicate()
	alive = (r["alive"] as PackedByteArray).duplicate()
	alive_count = alive.size() - alive.count(0)


func idx(x: int, y: int, z: int) -> int:
	return x + nx * (z + nz * y)


func inside(x: int, y: int, z: int) -> bool:
	return x >= 0 and x < nx and y >= 0 and y < ny and z >= 0 and z < nz


func coords(i: int) -> Vector3i:
	@warning_ignore("integer_division")
	return Vector3i(i % nx, i / (nx * nz), (i / nx) % nz)


## Cell type at (x, y, z); EMPTY outside the grid.
func type_at(x: int, y: int, z: int) -> int:
	return type[idx(x, y, z)] if inside(x, y, z) else Cell.EMPTY


func is_alive(i: int) -> bool:
	return alive[i] != 0


func center(i: int) -> Vector3:
	var c: Vector3i = coords(i)
	return Vector3((float(c.x) + 0.5 - float(nx) * 0.5) * cell.x, (float(c.y) + 0.5) * cell.y, (float(c.z) + 0.5 - float(nz) * 0.5) * cell.z)


## Cell coordinates containing local point `p` (may be outside the grid).
func cell_of(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / cell.x + float(nx) * 0.5), floori(p.y / cell.y), floori(p.z / cell.z + float(nz) * 0.5))


func height() -> float:
	return float(ny) * cell.y


# --- generation -----------------------------------------------------------------

func _alloc(p_nx: int, p_ny: int, p_nz: int, p_cell: Vector3, span: int) -> void:
	nx = p_nx
	ny = p_ny
	nz = p_nz
	cell = p_cell
	max_span = span
	type.resize(size())
	type.fill(Cell.EMPTY)
	hp.resize(size())
	hp.fill(0.0)
	max_hp.resize(size())
	max_hp.fill(0.0)
	alive.resize(size())
	alive.fill(0)


## The floors from which a tower stands one more cell back on every side.
static func steps(arch: BuildingArchetype, p_nx: int, p_ny: int, p_nz: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for share: float in arch.setbacks.slice(0, maxi(floori((mini(p_nx, p_nz) - 3) * 0.5), 0)):  # 3 cells are left
		out.append(maxi(roundi(float(p_ny) * share), 1))
	return out


## A tower: columns on a grid (every column_spacing cells, the far edges and
## the corners), window walls around the rest of the perimeter, slabs inside;
## its floors step in as steps() says.
static func tower(arch: BuildingArchetype, width: float, p_nx: int, p_ny: int, p_nz: int, p_seed: int) -> BuildingGrid:
	var g := BuildingGrid.new()
	g._alloc(p_nx, p_ny, p_nz, Vector3(width, arch.floor_height, width), arch.max_span)
	var sp: int = maxi(arch.column_spacing, 1)
	var step_at: PackedInt32Array = steps(arch, p_nx, p_ny, p_nz)
	var s: int = 0
	for y: int in p_ny:
		s += step_at.count(y)
		for z: int in range(s, p_nz - s):
			var in_z: int = mini(z, p_nz - 1 - z)
			for x: int in range(s, p_nx - s):
				var in_x: int = mini(x, p_nx - 1 - x)
				var on_grid: bool = (x % sp == 0 or x == p_nx - 1) and (z % sp == 0 or z == p_nz - 1)
				var t: int = Cell.SLAB
				if on_grid or (in_x == in_z and in_x <= step_at.size()):  # each step's corner columns run down to the ground
					t = Cell.COLUMN
				elif in_x == s or in_z == s:
					t = Cell.WALL
				g.type[g.idx(x, y, z)] = t
	g._fill_hp(arch, p_seed)
	return g


## An elevated road: pillars every column_spacing cells along x on the
## middle row, and a deck on the top level.
static func elevated(arch: BuildingArchetype, width: float, p_nx: int, p_ny: int, p_nz: int, p_seed: int) -> BuildingGrid:
	var g := BuildingGrid.new()
	g._alloc(p_nx, p_ny, p_nz, Vector3(width, arch.floor_height, width), arch.max_span)
	var sp: int = maxi(arch.column_spacing, 1)
	@warning_ignore("integer_division")
	var mid: int = p_nz / 2
	for x: int in p_nx:
		var pillar: bool = x % sp == 0 or x == p_nx - 1
		for z: int in p_nz:
			for y: int in p_ny:
				if pillar and z == mid:
					g.type[g.idx(x, y, z)] = Cell.COLUMN
				elif y == p_ny - 1:
					g.type[g.idx(x, y, z)] = Cell.SLAB
	g._fill_hp(arch, p_seed)
	return g


func _fill_hp(arch: BuildingArchetype, p_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	alive_count = 0
	for i: int in size():
		var t: int = type[i]
		if t == Cell.EMPTY:
			continue
		var base: float = arch.column_hp if t == Cell.COLUMN else (arch.wall_hp if t == Cell.WALL else arch.slab_hp)
		hp[i] = base * rng.randf_range(0.85, 1.15)
		max_hp[i] = hp[i]
		alive[i] = 1
		alive_count += 1


# --- damage ---------------------------------------------------------------------

## Damages cells around local point `p`. With radius r > 0 every live cell the
## sphere touches takes `amount` with linear falloff to 25% at the edge; with
## r = 0 the cell at `p` takes it all (or the nearest live neighbour when that
## one is already gone). Returns the cells destroyed.
func damage(p: Vector3, r: float, amount: float, core: float = INF, from_row: int = 0) -> PackedInt32Array:
	var killed := PackedInt32Array()
	hurt.clear()
	torn.clear()
	if amount <= 0.0:
		return killed
	if r <= 0.0:
		var i: int = _cell_near(p)
		if i >= 0:
			_hurt(i, amount, killed)
		return killed
	var lo: Vector3i = cell_of(p - Vector3.ONE * r)
	var hi: Vector3i = cell_of(p + Vector3.ONE * r)
	for y: int in range(maxi(lo.y, from_row), mini(hi.y, ny - 1) + 1):
		for z: int in range(maxi(lo.z, 0), mini(hi.z, nz - 1) + 1):
			for x: int in range(maxi(lo.x, 0), mini(hi.x, nx - 1) + 1):
				var i: int = idx(x, y, z)
				if alive[i] == 0:
					continue
				var d: float = _box_distance(i, p)
				if d > r:
					continue
				var dealt: float = amount * (1.0 - 0.75 * d / r)
				if d > core and hp[i] <= dealt:
					torn.append(i)
				else:
					_hurt(i, dealt, killed)
	return killed


func _hurt(i: int, amount: float, killed: PackedInt32Array) -> void:
	hp[i] -= amount
	if hp[i] <= 0.0:
		kill(i)
		killed.append(i)
	else:
		hurt.append(i)


## Damage stage of a live cell (spec v2 13.1): 0 intact, 1 cracked, 2
## exposed rebar. A building down to its columns and slabs is the skeletal
## frame.
func stage(i: int, cracked_below: float, rebar_below: float) -> int:
	var f: float = hp[i] / max_hp[i] if max_hp[i] > 0.0 else 1.0
	return 2 if f < rebar_below else (1 if f < cracked_below else 0)


func kill(i: int) -> void:
	if alive[i] == 0:
		return
	alive[i] = 0
	hp[i] = 0.0
	alive_count -= 1


## Distance from `p` to cell i's box (0 inside).
func _box_distance(i: int, p: Vector3) -> float:
	var c: Vector3 = center(i)
	var d: Vector3 = ((p - c).abs() - cell * 0.5).max(Vector3.ZERO)
	return d.length()


## The live cell at `p`, else the closest live cell touching it, else -1.
func _cell_near(p: Vector3) -> int:
	var c: Vector3i = cell_of(p)
	if inside(c.x, c.y, c.z) and alive[idx(c.x, c.y, c.z)] != 0:
		return idx(c.x, c.y, c.z)
	var best: int = -1
	var best_d: float = INF
	for dy: int in range(-1, 2):
		for dz: int in range(-1, 2):
			for dx: int in range(-1, 2):
				var q := Vector3i(c.x + dx, c.y + dy, c.z + dz)
				if not inside(q.x, q.y, q.z):
					continue
				var j: int = idx(q.x, q.y, q.z)
				if alive[j] == 0:
					continue
				var d: float = _box_distance(j, p)
				if d < best_d:
					best_d = d
					best = j
	return best


# --- support ------------------------------------------------------------------------

## 1 for every live cell that is supported (see the class notes). Hot
## path (one call per damaged building per pass): no calls or allocations
## inside the loops.
func supported() -> PackedByteArray:
	var n: int = size()
	var layer: int = nx * nz
	var sup := PackedByteArray()
	sup.resize(n)
	sup.fill(0)
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(-1)
	var queue := PackedInt32Array()
	queue.resize(n)
	var tail: int = 0
	for i: int in layer:
		if alive[i] != 0:
			sup[i] = 1
			if type[i] == Cell.COLUMN:
				dist[i] = 0
	for i: int in range(layer, n):
		if alive[i] != 0 and type[i] == Cell.COLUMN and dist[i - layer] == 0:
			dist[i] = 0
			sup[i] = 1
			queue[tail] = i
			tail += 1
	var head: int = 0
	while head < tail:
		var i: int = queue[head]
		head += 1
		var d: int = dist[i] + 1
		if d > max_span:
			continue
		var x: int = i % nx
		@warning_ignore("integer_division")
		var z: int = (i / nx) % nz
		var j: int = i - nx
		if z > 0 and alive[j] != 0 and dist[j] < 0:
			dist[j] = d
			sup[j] = 1
			queue[tail] = j
			tail += 1
		j = i + nx
		if z < nz - 1 and alive[j] != 0 and dist[j] < 0:
			dist[j] = d
			sup[j] = 1
			queue[tail] = j
			tail += 1
		j = i - 1
		if x > 0 and alive[j] != 0 and dist[j] < 0:
			dist[j] = d
			sup[j] = 1
			queue[tail] = j
			tail += 1
		j = i + 1
		if x < nx - 1 and alive[j] != 0 and dist[j] < 0:
			dist[j] = d
			sup[j] = 1
			queue[tail] = j
			tail += 1
	return sup


## Live cells that lost their support, lowest first.
func unsupported() -> PackedInt32Array:
	var sup: PackedByteArray = supported()
	var out := PackedInt32Array()
	for i: int in size():
		if alive[i] != 0 and sup[i] == 0:
			out.append(i)
	return out


# --- collision ----------------------------------------------------------------------

## Live cells merged into boxes (local AABBs): runs along x grown along z on
## each floor, then stacked through identical floors. An intact box-shaped
## building is one box.
func boxes() -> Array[AABB]:
	var out: Array[AABB] = []
	var open: Dictionary = {}  ## Vector4i(x0, z0, x1, z1) -> index in rects
	var rects: Array[Vector2i] = []  ## per box: (y0, y1)
	var keys: Array[Vector4i] = []
	var used := PackedByteArray()
	used.resize(nx * nz)
	var below := PackedByteArray()
	for y: int in ny:
		var cells: PackedByteArray = alive.slice(nx * nz * y, nx * nz * (y + 1))
		if cells == below:  # the same floor again, as most are: every box grows by one
			for b: int in open.values():
				rects[b] = Vector2i(rects[b].x, y)
			continue
		below = cells
		used.fill(0)
		var now: Dictionary = {}
		for z: int in nz:
			for x: int in nx:
				if used[x + nx * z] != 0 or alive[idx(x, y, z)] == 0:
					continue
				var x1: int = x
				while x1 + 1 < nx and used[x1 + 1 + nx * z] == 0 and alive[idx(x1 + 1, y, z)] != 0:
					x1 += 1
				var z1: int = z
				while z1 + 1 < nz and _run_free(x, x1, y, z1 + 1, used):
					z1 += 1
				for zz: int in range(z, z1 + 1):
					for xx: int in range(x, x1 + 1):
						used[xx + nx * zz] = 1
				var key := Vector4i(x, z, x1, z1)
				if open.has(key):
					var b: int = open[key]
					rects[b] = Vector2i(rects[b].x, y)
					now[key] = b
				else:
					rects.append(Vector2i(y, y))
					keys.append(key)
					now[key] = rects.size() - 1
		open = now
	for b: int in rects.size():
		var k: Vector4i = keys[b]
		var lo := Vector3((float(k.x) - float(nx) * 0.5) * cell.x, float(rects[b].x) * cell.y, (float(k.y) - float(nz) * 0.5) * cell.z)
		var sz := Vector3(float(k.z - k.x + 1) * cell.x, float(rects[b].y - rects[b].x + 1) * cell.y, float(k.w - k.y + 1) * cell.z)
		out.append(AABB(lo, sz))
	return out


func _run_free(x0: int, x1: int, y: int, z: int, used: PackedByteArray) -> bool:
	for x: int in range(x0, x1 + 1):
		if used[x + nx * z] != 0 or alive[idx(x, y, z)] == 0:
			return false
	return true
