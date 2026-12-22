class_name ScatterGen
extends RefCounted
## Where a block's dressing goes (spec v2.3 4.1): for each ScatterDef by its
## rule (kerbs, yards, parks, roofs) a Poisson-disc point set at its
## spacing, thinned to its density by a low-frequency density map so
## dressing clumps rather than spreading evenly, and kept clear of what was
## placed before it. Deterministic per seed; thread safe (chunk workers
## call it).

## The sidewalk band outside a block's edge (m); parked cars stand at 5.
const KERB := Vector2(0.3, 1.1)  ## in from the kerb, on the sidewalk (the block's edge; lots start lot_margin in)
const TRIES: int = 12
const STRIDE: int = 5  ## x, y, z, yaw, scale per instance
const FILL: float = 0.65  ## Bridson's points per spacing² of area


## The density map: one per map seed, shared by every block of the map.
static func density_map(p_seed: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = p_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 1.0 / 160.0
	return n


## A building spec's footprint (x/z).
static func footprint(s: Dictionary, cell: float) -> Rect2:
	var size := Vector2(float(s["nx"]), float(s["nz"])) * cell
	if absf(sin(float(s.get("rot", 0.0)))) > 0.7:
		size = Vector2(size.y, size.x)
	var p: Vector3 = s["pos"]
	return Rect2(Vector2(p.x, p.z) - size * 0.5, size)


## Appends block `r`'s instances to out[def] (PackedFloat32Array, STRIDE a
## piece). `buildings` are the specs standing on it.
static func block(out: Dictionary, defs: Array[ScatterDef], r: Rect2, park: bool, buildings: Array, cell: float, p_seed: int, density: FastNoiseLite) -> void:
	var feet: Array[Rect2] = []
	for s: Dictionary in buildings:
		feet.append(footprint(s, cell).grow(1.0))
	var taken: Dictionary = {}  ## Vector2i (8 m) -> Array[Vector3] (x, z, spacing)
	for d: ScatterDef in defs:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([p_seed, d.id])
		var pts: PackedFloat32Array = []
		match d.rule:
			ScatterDef.Rule.SIDEWALK:
				pts = _kerb(d, r, rng, density, taken)
			ScatterDef.Rule.LOT:
				if not park and not buildings.is_empty():
					pts = _area(d, r.grow(-1.0), d.density * buildings.size(), feet, rng, density, taken)
			ScatterDef.Rule.PARK:
				if park:
					var a: Rect2 = r.grow(-3.0)
					pts = _area(d, a, d.density * a.get_area() / 1000.0, feet, rng, density, taken)
			ScatterDef.Rule.ROOF:
				for s: Dictionary in buildings:
					pts.append_array(_roof(d, s, cell, rng))
		if pts.is_empty():
			continue
		out[d] = (out.get(d, PackedFloat32Array()) as PackedFloat32Array) + pts  # a packed array read out of a Dictionary is a copy


## A 1D Poisson process along each side of the block, then thinned.
static func _kerb(d: ScatterDef, r: Rect2, rng: RandomNumberGenerator, density: FastNoiseLite, taken: Dictionary) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	var mean_gap: float = d.spacing * 1.5
	var keep: float = d.density / 100.0 * mean_gap
	var sides: Array = [
		[r.position, Vector2.RIGHT, r.size.x, Vector2.UP], [Vector2(r.end.x, r.position.y), Vector2.DOWN, r.size.y, Vector2.RIGHT],
		[r.end, Vector2.LEFT, r.size.x, Vector2.DOWN], [Vector2(r.position.x, r.end.y), Vector2.UP, r.size.y, Vector2.LEFT]]
	for side: Array in sides:
		var from: Vector2 = side[0]
		var along: Vector2 = side[1]
		var length: float = side[2]
		var out_dir: Vector2 = side[3]
		var t: float = rng.randf() * d.spacing
		while t < length:
			var p: Vector2 = from + along * t - out_dir * rng.randf_range(KERB.x, KERB.y)
			t += d.spacing * (1.0 + rng.randf())
			if rng.randf() < keep * _clump(d, p, density) and _free(p, d.spacing, taken):
				_take(p, d.spacing, taken)
				var yaw: float = atan2(-out_dir.x, -out_dir.y) + (PI if rng.randf() < 0.5 else 0.0)
				out.append_array([p.x, 0.0, p.y, yaw + rng.randf_range(-0.15, 0.15), rng.randf_range(d.scale.x, d.scale.y)])
	return out


## Bridson's Poisson disc in `a` outside `holes`, thinned to `want` pieces.
## The disc grows past the kind's spacing to about twice `want` points, so
## sparse kinds cost what they place, not what the block could hold.
static func _area(d: ScatterDef, a: Rect2, want: float, holes: Array[Rect2], rng: RandomNumberGenerator, density: FastNoiseLite, taken: Dictionary) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	if a.size.x <= 0.0 or a.size.y <= 0.0 or want <= 0.0:
		return out
	var open: float = a.get_area()
	for h: Rect2 in holes:
		open -= h.intersection(a).get_area()
	var spacing: float = maxf(d.spacing, sqrt(FILL * a.get_area() * maxf(open, 1.0) / (2.0 * want * a.get_area())))
	var pts: PackedVector2Array = poisson(a, spacing, rng)
	var free: PackedVector2Array = []
	for p: Vector2 in pts:
		var inside: bool = false
		for h: Rect2 in holes:
			if h.has_point(p):
				inside = true
				break
		if not inside:
			free.append(p)
	if free.is_empty():
		return out
	var keep: float = want / float(free.size())
	for p: Vector2 in free:
		if rng.randf() < keep * _clump(d, p, density) and _free(p, d.spacing, taken):
			_take(p, d.spacing, taken)
			out.append_array([p.x, 0.0, p.y, rng.randf() * TAU, rng.randf_range(d.scale.x, d.scale.y)])
	return out


static func _roof(d: ScatterDef, s: Dictionary, cell: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	var arch: BuildingArchetype = s["archetype"]
	var roof: Rect2 = footprint(s, cell).grow(-1.5)
	if roof.size.x <= 0.0 or roof.size.y <= 0.0:
		return out
	var y: float = float(s["ny"]) * arch.floor_height
	var n: int = floori(d.density) + (1 if rng.randf() < d.density - floorf(d.density) else 0)
	for k: int in n:
		out.append_array([rng.randf_range(roof.position.x, roof.end.x), y, rng.randf_range(roof.position.y, roof.end.y),
			rng.randf() * TAU, rng.randf_range(d.scale.x, d.scale.y)])
	return out


## Poisson-disc points at least `spacing` apart filling `a` (Bridson 2007).
static func poisson(a: Rect2, spacing: float, rng: RandomNumberGenerator) -> PackedVector2Array:
	var cell: float = spacing / sqrt(2.0)
	var gw: int = ceili(a.size.x / cell)
	var gh: int = ceili(a.size.y / cell)
	var grid := PackedInt32Array()
	grid.resize(gw * gh)
	grid.fill(-1)
	var pts := PackedVector2Array()
	var active := PackedInt32Array()
	var first := Vector2(rng.randf_range(a.position.x, a.end.x), rng.randf_range(a.position.y, a.end.y))
	pts.append(first)
	active.append(0)
	grid[_gi(first, a, cell, gw)] = 0
	var s2: float = spacing * spacing
	while not active.is_empty():
		var ai: int = rng.randi() % active.size()
		var base: Vector2 = pts[active[ai]]
		var found: bool = false
		for t: int in TRIES:
			var ang: float = rng.randf() * TAU
			var p: Vector2 = base + Vector2(cos(ang), sin(ang)) * spacing * (1.0 + rng.randf())
			if not a.has_point(p):
				continue
			var gx: int = floori((p.x - a.position.x) / cell)
			var gy: int = floori((p.y - a.position.y) / cell)
			var ok: bool = true
			for y: int in range(maxi(gy - 2, 0), mini(gy + 3, gh)):
				for x: int in range(maxi(gx - 2, 0), mini(gx + 3, gw)):
					var j: int = grid[y * gw + x]
					if j >= 0 and pts[j].distance_squared_to(p) < s2:
						ok = false
						break
				if not ok:
					break
			if ok:
				grid[gy * gw + gx] = pts.size()
				active.append(pts.size())
				pts.append(p)
				found = true
				break
		if not found:
			active.remove_at(ai)
	return pts


static func _gi(p: Vector2, a: Rect2, cell: float, gw: int) -> int:
	return floori((p.y - a.position.y) / cell) * gw + floori((p.x - a.position.x) / cell)


## The density map's say at `p`: about 1 on average, 0 to 2 at full clump.
static func _clump(d: ScatterDef, p: Vector2, density: FastNoiseLite) -> float:
	var n: float = clampf(density.get_noise_2d(p.x, p.y) * 1.4 + 0.5, 0.0, 1.0)
	return lerpf(1.0, n * 2.0, d.clump)


static func _free(p: Vector2, spacing: float, taken: Dictionary) -> bool:
	var k := Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))
	for y: int in range(k.y - 1, k.y + 2):
		for x: int in range(k.x - 1, k.x + 2):
			for q: Vector3 in taken.get(Vector2i(x, y), []):
				var r: float = (spacing + q.z) * 0.5
				if Vector2(q.x, q.y).distance_squared_to(p) < r * r:
					return false
	return true


static func _take(p: Vector2, spacing: float, taken: Dictionary) -> void:
	var k := Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))
	if not taken.has(k):
		taken[k] = []
	(taken[k] as Array).append(Vector3(p.x, p.y, spacing))
