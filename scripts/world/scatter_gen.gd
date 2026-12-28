class_name ScatterGen
extends RefCounted
## Where a block's dressing goes (spec v2.3 4.1): for each ScatterDef by its
## rule (kerbs, yards, parks, roofs) a Poisson-disc point set at its
## spacing, thinned to its density by a low-frequency density map so
## dressing clumps rather than spreading evenly, and kept clear of what was
## placed before it. Deterministic per seed; thread safe (chunk workers
## call it).

const KERB := Vector2(0.3, 1.1)  ## m in from the kerb, on the sidewalk (lots start lot_margin in)
const WILD_GAP: float = 4.0  ## m kept open round a house in the wild
const TRIES: int = 12
const STRIDE: int = 5  ## x, y, z, yaw, scale per instance


## The density map: one per map seed, shared by every block of the map.
static func density_map(p_seed: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = p_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 1.0 / 160.0
	return n


## Appends block `b`'s instances to out[def] (PackedFloat32Array, STRIDE a
## piece); nothing in `keep_out` or on its buildings. In the wild (no slab)
## things grow on every block, round its houses too, which keep their own
## things about them.
static func block(out: Dictionary, b: StreetPlan.Block, keep_out: Array[Rect2], cell: float, p_seed: int, density: FastNoiseLite) -> void:
	var holes: Array[PackedVector2Array] = []
	for r: Rect2 in keep_out:
		if r.intersects(StreetPlan.bounds(b.poly)):
			holes.append(StreetPlan.corners(r))
	var wild: bool = b.zone.pad < 0
	var yards: Array[PackedVector2Array] = []
	for s: Dictionary in b.buildings:
		holes.append(CityGenerator.footprint(s, cell, WILD_GAP if wild else 1.0))
		if wild:
			yards.append(StreetPlan.common(CityGenerator.footprint(s, cell, WILD_GAP * 3.0), b.poly))
	if not wild and not b.buildings.is_empty():
		yards.append(StreetPlan.inset(b.poly, 1.0))
	var taken: Dictionary = {}  ## Vector2i (8 m) -> Array[Vector3] (x, z, spacing)
	for d: ScatterDef in b.zone.scatter:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([p_seed, d.id])
		var pts: PackedFloat32Array = []
		match d.rule:
			ScatterDef.Rule.SIDEWALK:
				if not wild or not b.buildings.is_empty():
					pts = _kerb(d, b.poly, holes, rng, density, taken)
			ScatterDef.Rule.LOT:
				for yard: PackedVector2Array in yards:
					pts.append_array(_area(d, yard, d.density * b.buildings.size() / yards.size(), holes, rng, density, taken))
			ScatterDef.Rule.PARK:
				if b.park or wild:
					var lawn: PackedVector2Array = StreetPlan.inset(b.poly, 0.5 if wild else 3.0)
					pts = _area(d, lawn, d.density * StreetPlan.area_of(lawn) / 1000.0, holes, rng, density, taken)
			ScatterDef.Rule.ROOF:
				for s: Dictionary in b.buildings:
					pts.append_array(_roof(d, s, cell, rng))
		if pts.is_empty():
			continue
		out[d] = (out.get(d, PackedFloat32Array()) as PackedFloat32Array) + pts  # a packed array read out of a Dictionary is a copy


## A 1D Poisson process along each side of the block, then thinned.
static func _kerb(d: ScatterDef, poly: PackedVector2Array, holes: Array[PackedVector2Array], rng: RandomNumberGenerator, density: FastNoiseLite, taken: Dictionary) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	var mean_gap: float = d.spacing * 1.5
	var keep: float = d.density / 100.0 * mean_gap
	for i: int in poly.size():
		var from: Vector2 = poly[i]
		var to: Vector2 = poly[(i + 1) % poly.size()]
		var along: Vector2 = from.direction_to(to)
		var street: Vector2 = along.orthogonal()
		var t: float = rng.randf() * d.spacing
		while t < from.distance_to(to):
			var p: Vector2 = from + along * t - street * rng.randf_range(KERB.x, KERB.y)
			t += d.spacing * (1.0 + rng.randf())
			if rng.randf() < keep * _clump(d, p, density) and _free(p, d.spacing, taken) and _open(p, holes):
				_take(p, d.spacing, taken)
				var yaw: float = atan2(-street.x, -street.y) + (PI if rng.randf() < 0.5 else 0.0)
				out.append_array([p.x, 0.0, p.y, yaw + rng.randf_range(-0.15, 0.15), rng.randf_range(d.scale.x, d.scale.y)])
	return out


static func _open(p: Vector2, holes: Array[PackedVector2Array]) -> bool:
	for h: PackedVector2Array in holes:
		if Geometry2D.is_point_in_polygon(p, h):
			return false
	return true


## Poisson-disc darts into `lot` outside `holes`, `want` of them where the
## density map says 1 (every other one is thinned there): one that lands too
## near another piece wanders off until it finds room.
static func _area(d: ScatterDef, lot: PackedVector2Array, want: float, holes: Array[PackedVector2Array], rng: RandomNumberGenerator, density: FastNoiseLite, taken: Dictionary) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	var open: float = StreetPlan.area_of(lot)
	for h: PackedVector2Array in holes:
		open -= StreetPlan.area_of(StreetPlan.common(lot, h))
	if open <= 1.0 or want <= 0.0:
		return out
	var box: Rect2 = StreetPlan.bounds(lot)
	var darts: float = want * 2.0 * box.get_area() / open
	for i: int in floori(darts) + int(rng.randf() < fmod(darts, 1.0)):
		var p := Vector2(rng.randf_range(box.position.x, box.end.x), rng.randf_range(box.position.y, box.end.y))
		if rng.randf() * 2.0 > _clump(d, p, density) or not _inside(p, lot, holes):
			continue
		for t: int in TRIES:
			if _free(p, d.spacing, taken):
				_take(p, d.spacing, taken)
				out.append_array([p.x, 0.0, p.y, rng.randf() * TAU, rng.randf_range(d.scale.x, d.scale.y)])
				break
			var on: Vector2 = p + Vector2.from_angle(rng.randf() * TAU) * d.spacing
			if _inside(on, lot, holes):
				p = on
	return out


static func _inside(p: Vector2, lot: PackedVector2Array, holes: Array[PackedVector2Array]) -> bool:
	return Geometry2D.is_point_in_polygon(p, lot) and _open(p, holes)


static func _roof(d: ScatterDef, s: Dictionary, cell: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	if (s["archetype"] as BuildingArchetype).roof == BuildingArchetype.Roof.PITCHED or mini(int(s["nx"]), int(s["nz"])) <= 2:  # chimneys and tanks
		return out
	var roof: Vector2 = Vector2(float(s["nx"]), float(s["nz"])) * cell * 0.5 - Vector2.ONE * 1.5
	var turn := Transform3D(Basis(Vector3.UP, float(s["rot"])), s["pos"])
	var y: float = float(s["ny"]) * (s["archetype"] as BuildingArchetype).floor_height
	for k: int in floori(d.density) + (1 if rng.randf() < d.density - floorf(d.density) else 0):
		var p: Vector3 = turn * Vector3(rng.randf_range(-roof.x, roof.x), y, rng.randf_range(-roof.y, roof.y))
		out.append_array([p.x, p.y, p.z, rng.randf() * TAU, rng.randf_range(d.scale.x, d.scale.y)])
	return out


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
