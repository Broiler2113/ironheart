class_name CityGenerator
extends RefCounted
## What stands on StreetPlan's blocks (spec 9.1, spec v2 12.1). Pure: the
## same generator gives the same city.
##
## fill() builds a block up in rows, one along each of its streets, longest
## first: buildings of its zone's archetypes in odd widths and depths, odd
## gaps between them and odd distances back, all facing the street they
## stand on.
##
## plan() is the fight core's: a biome's features (BiomeGen), then the
## landmark, the gas station and the substation on the blocks nearest their
## positions and the elevated highway over its street; cars park along the
## kerbs and trees stand in the parks. It
## returns {"blocks" (StreetPlan.Block, settled but not built up), "streets",
## "features" (with "dam": its index in the buildings or -1), "buildings"
## (the special ones; the blocks' own are streamed in by WorldGen), "props"}:
## a building is {archetype, pos, nx, ny, nz, seed, rot, block}, a prop {kind
## (PropStats.Kind), pos, rot, seed, block}.

## Smallest footprint side (cells) a building may shrink to.
const MIN_CELLS: int = 3
## Parked cars stand this far out from the kerb.
const CAR_OFFSET: float = 1.9
## Gas station and substation parts around their block's centre: kind, x, y,
## z; and the room they take (x, z).
const GAS_STATION: Array = [Vector2(20.0, 28.0),
	[PropStats.Kind.CANOPY, 0.0, 6.5, -2.0], [PropStats.Kind.SHOP, 0.0, 0.0, -13.0],
	[PropStats.Kind.PUMP, -5.0, 0.0, -4.5], [PropStats.Kind.PUMP, 5.0, 0.0, -4.5],
	[PropStats.Kind.PUMP, -5.0, 0.0, 0.5], [PropStats.Kind.PUMP, 5.0, 0.0, 0.5],
	[PropStats.Kind.FUEL_TANK, -7.0, 0.0, 11.0], [PropStats.Kind.FUEL_TANK, 0.0, 0.0, 11.0],
	[PropStats.Kind.FUEL_TANK, 7.0, 0.0, 11.0]]
const SUBSTATION: Array = [Vector2(24.0, 8.0),
	[PropStats.Kind.TRANSFORMER, -9.0, 0.0, 0.0], [PropStats.Kind.TRANSFORMER, 0.0, 0.0, 0.0],
	[PropStats.Kind.TRANSFORMER, 9.0, 0.0, 0.0]]


static func plan(gen: WorldGen, biome: BiomeDef = null) -> Dictionary:
	var layout: CityLayout = gen.city
	var rng := RandomNumberGenerator.new()
	rng.seed = gen.map_seed
	gen.clear.append_array(layout.clear_zones)
	var out: Dictionary = gen.within(Rect2(-Vector2.ONE * layout.half_size, Vector2.ONE * layout.half_size * 2.0))
	var blocks: Array[StreetPlan.Block] = out["blocks"]
	var features: Dictionary = BiomeGen.plan(biome, gen, blocks) if biome else {}
	var buildings: Array[Dictionary] = []
	var props: Array[Dictionary] = []
	if layout.landmark:
		var n: int = layout.landmark.footprint_max
		var site: Array = _site(blocks, gen, layout.landmark_pos, Vector2.ONE * n * layout.cell_size)
		if not site.is_empty():
			buildings.append(_spec(layout.landmark, site[0] as StreetPlan.Block, (site[0] as StreetPlan.Block).centre, site[1], Vector2i(n, n), rng))
	if layout.highway:
		buildings.append({
			"archetype": layout.highway,
			"pos": Vector3(layout.highway_x, 0.0, (layout.highway_z.x + layout.highway_z.y) * 0.5),
			"nx": maxi(floori((layout.highway_z.y - layout.highway_z.x) / layout.cell_size), 1),
			"ny": rng.randi_range(layout.highway.floors_min, layout.highway.floors_max),
			"nz": layout.highway.footprint_min,
			"seed": rng.randi(),
			"rot": PI * 0.5,
			"block": 0,
		})
	for s: Array in [[layout.gas_station_pos, GAS_STATION], [layout.substation_pos, SUBSTATION]]:
		var parts: Array = s[1]
		var site: Array = _site(blocks, gen, s[0], parts[0])
		if site.is_empty():
			continue
		var b: StreetPlan.Block = site[0]
		var turn := Basis(Vector3.UP, float(site[1]))
		for part: Array in parts.slice(1):
			props.append({"kind": part[0], "pos": Vector3(b.centre.x, 0.0, b.centre.y) + turn * Vector3(float(part[1]), float(part[2]), float(part[3])),
				"rot": site[1], "seed": rng.randi(), "block": b.id})
	for b: StreetPlan.Block in blocks:
		gen.settle(b, false)
	_street_props(blocks, gen, rng, props)
	if biome:
		props.append_array(features["props"] as Array[Dictionary])
		features["dam"] = -1 if (features["buildings"] as Array).is_empty() else buildings.size()
		buildings.append_array(features["buildings"] as Array[Dictionary])
	out.merge({"features": features, "buildings": buildings, "props": props})
	return out


## The block nearest `to` with `room` (m) on its middle, square to its
## longest street, taken from WorldGen: [Block, yaw], or [] when none has.
static func _site(blocks: Array[StreetPlan.Block], gen: WorldGen, to: Vector2, room: Vector2) -> Array:
	var near: Array[StreetPlan.Block] = blocks.duplicate()
	near.sort_custom(func(a: StreetPlan.Block, b: StreetPlan.Block) -> bool:
		return a.centre.distance_squared_to(to) < b.centre.distance_squared_to(to))
	for b: StreetPlan.Block in near:
		if gen.taken.has(b.id):
			continue
		var along := Vector2.ZERO
		for i: int in b.poly.size():
			var e: Vector2 = b.poly[(i + 1) % b.poly.size()] - b.poly[i]
			if e.length_squared() > along.length_squared():
				along = e
		var yaw: float = atan2(-along.y, along.x)
		var lot: PackedVector2Array = StreetPlan.inset(b.poly, gen.city.lot_margin)
		if Array(_corners(b.centre, yaw, room)).all(func(c: Vector2) -> bool: return Geometry2D.is_point_in_polygon(c, lot) and not gen.is_clear(c)):
			gen.taken[b.id] = true
			return [b, yaw]
	return []


## Cars parked along random kerbs, trees in the parks.
static func _street_props(blocks: Array[StreetPlan.Block], gen: WorldGen, rng: RandomNumberGenerator, props: Array[Dictionary]) -> void:
	var layout: CityLayout = gen.city
	for n: int in layout.cars:
		var b: StreetPlan.Block = blocks[rng.randi() % blocks.size()]
		var i: int = rng.randi() % b.poly.size()
		var e: Vector2 = b.poly[(i + 1) % b.poly.size()] - b.poly[i]
		var p: Vector2 = b.poly[i] + e * rng.randf_range(0.15, 0.85) + e.normalized().orthogonal() * CAR_OFFSET
		if blocks.any(func(o: StreetPlan.Block) -> bool: return (o.green or b.green) and Geometry2D.is_point_in_polygon(p, o.poly)):
			continue  # no street on this side: a green's edge
		if gen.keep_out.any(func(r: Rect2) -> bool: return r.has_point(p)):
			continue  # a biome's feature lies over the street
		props.append({"kind": PropStats.Kind.CAR, "pos": Vector3(p.x, 0.0, p.y), "rot": atan2(e.x, e.y) + (PI if rng.randf() < 0.5 else 0.0),
			"seed": rng.randi(), "block": b.id})
	for b: StreetPlan.Block in blocks:
		var lawn: PackedVector2Array = StreetPlan.inset(b.poly, 6.0) if b.park else PackedVector2Array()
		if lawn.is_empty():
			continue
		var box: Rect2 = StreetPlan.bounds(lawn)
		for t: int in rng.randi_range(layout.trees_min, layout.trees_max):
			var p := Vector2(rng.randf_range(box.position.x, box.end.x), rng.randf_range(box.position.y, box.end.y))
			if Geometry2D.is_point_in_polygon(p, lawn) and not gen.is_clear(p):
				props.append({"kind": PropStats.Kind.TREE, "pos": Vector3(p.x, 0.0, p.y), "rot": rng.randf() * TAU, "seed": rng.randi(), "block": b.id})


## The buildings of block `b`, none on `clear`.
static func fill(b: StreetPlan.Block, layout: CityLayout, clear: Array[Rect2], rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lot: PackedVector2Array = StreetPlan.inset(b.poly, layout.lot_margin)
	for r: Rect2 in clear:
		lot = _beside(lot, r)
	var sides: Array[Vector3] = []  # length, index
	for i: int in lot.size():
		sides.append(Vector3(lot[i].distance_to(lot[(i + 1) % lot.size()]) * rng.randf_range(0.8, 1.2), i, 0.0))
	sides.sort()
	sides.reverse()
	var rest: PackedVector2Array = lot
	for s: Vector3 in sides:
		var i: int = int(s.y)
		rest = _row(rest, lot[i], lot[(i + 1) % lot.size()], b, layout, rng, out)
	return out


## One row along the side of the lot from `from` to `to`, on what the rows
## before it left (`rest`); returns what it leaves in turn.
static func _row(rest: PackedVector2Array, from: Vector2, to: Vector2, b: StreetPlan.Block, layout: CityLayout, rng: RandomNumberGenerator, out: Array[Dictionary]) -> PackedVector2Array:
	var cell: float = layout.cell_size
	var along: Vector2 = from.direction_to(to)
	var back: Vector2 = -along.orthogonal()
	var seen := PackedVector2Array()  # `rest` from the street: x along it, y back from it
	var x: float = INF
	var end: float = -INF
	var deep: float = 0.0
	for p: Vector2 in rest:
		var q := Vector2((p - from).dot(along), (p - from).dot(back))
		seen.append(q)
		deep = maxf(deep, q.y)
		if q.y < 0.05:
			x = minf(x, q.x)
			end = maxf(end, q.x)
	var zone: ZoneDef = b.zone
	var room: int = floori((deep - zone.setback.x) / cell)
	if end - x < MIN_CELLS * cell or room < MIN_CELLS:
		return rest
	var most: int = zone.archetypes.reduce(func(m: int, a: BuildingArchetype) -> int: return maxi(m, a.footprint_max), MIN_CELLS)
	var row: int = room if room < MIN_CELLS * 2 else clampi(roundi(float(room) * rng.randf_range(0.42, 0.58)), MIN_CELLS, room - MIN_CELLS)
	row = mini(row, most)
	x += rng.randf_range(0.0, zone.gap.y * 0.5)
	var used: float = zone.setback.x + float(row) * cell  # m back from the street
	while end - x >= MIN_CELLS * cell:
		var arch: BuildingArchetype = _pick(zone.archetypes, rng)
		var left: int = floori((end - x) / cell)
		var least: int = mini(MIN_CELLS, arch.footprint_max)  # a smokestack is one cell
		var nx: int = clampi(rng.randi_range(arch.footprint_min, arch.footprint_max), least, left)
		if left - nx <= MIN_CELLS:
			nx = clampi(left, nx, arch.footprint_max)  # no room for another: it takes the rest
		var nz: int = clampi(row - int(rng.randf() < 0.3), least, arch.footprint_max)
		var turn: float = deg_to_rad(rng.randf_range(-zone.turn, zone.turn))
		var size := Vector2(nx, nz)
		var box := Vector2.ZERO  # its own, turned
		while true:
			size = Vector2(nx, nz) * cell
			box = Vector2(size.x * cos(turn) + size.y * absf(sin(turn)), size.y * cos(turn) + size.x * absf(sin(turn)))
			deep = minf(_deep_at(seen, x), _deep_at(seen, x + box.x)) - zone.setback.x
			if deep >= box.y and x + box.x <= end:
				break
			if nx > least and (nx >= nz or nz == least):
				nx -= 1
			elif nz > least:
				nz -= 1
			else:
				nx = 0
				break
		if nx == 0:
			x += 1.0  # the corner is too tight here
			continue
		if rng.randf() < zone.fill_chance:
			var set_back: float = zone.setback.x + minf(rng.randf() * (zone.setback.y - zone.setback.x), deep - box.y)
			var c: Vector2 = from + along * (x + box.x * 0.5) + back * (set_back + box.y * 0.5)
			out.append(_spec(arch, b, c, atan2(-along.y, along.x) + turn, Vector2i(nx, nz), rng))
			used = maxf(used, set_back + box.y)
		x += box.x + rng.randf_range(zone.gap.x, zone.gap.y)
	return StreetPlan.clip(rest, -back, -back.dot(from) - used - zone.gap.x)


## How far back `p` reaches at `x`.
static func _deep_at(p: PackedVector2Array, x: float) -> float:
	var out: float = 0.0
	for i: int in p.size():
		var a: Vector2 = p[i]
		var b: Vector2 = p[(i + 1) % p.size()]
		if absf(b.x - a.x) < 0.01:
			if absf(a.x - x) < 0.01:
				out = maxf(out, maxf(a.y, b.y))
		elif (a.x <= x) != (b.x < x):
			out = maxf(out, lerpf(a.y, b.y, (x - a.x) / (b.x - a.x)))
	return out


## The largest piece of `lot` on one side of `r`.
static func _beside(lot: PackedVector2Array, r: Rect2) -> PackedVector2Array:
	if StreetPlan.cut_to(lot, r).size() < 3:
		return lot
	var best := PackedVector2Array()
	for part: PackedVector2Array in [StreetPlan.clip(lot, Vector2.RIGHT, r.position.x), StreetPlan.clip(lot, Vector2.LEFT, -r.end.x),
			StreetPlan.clip(lot, Vector2.DOWN, r.position.y), StreetPlan.clip(lot, Vector2.UP, -r.end.y)]:
		if StreetPlan.area_of(part) > StreetPlan.area_of(best):
			best = part
	return best


static func _spec(arch: BuildingArchetype, b: StreetPlan.Block, c: Vector2, yaw: float, cells: Vector2i, rng: RandomNumberGenerator) -> Dictionary:
	return {"archetype": arch, "pos": Vector3(c.x, 0.0, c.y), "nx": cells.x, "ny": rng.randi_range(arch.floors_min, arch.floors_max), "nz": cells.y,
		"seed": rng.randi(), "rot": yaw, "block": b.id}


static func _pick(list: Array[BuildingArchetype], rng: RandomNumberGenerator) -> BuildingArchetype:
	var total: float = 0.0
	for a: BuildingArchetype in list:
		total += a.weight
	var roll: float = rng.randf() * total
	for a: BuildingArchetype in list:
		roll -= a.weight
		if roll <= 0.0:
			return a
	return list[-1]


## The corners of a building spec's footprint, `margin` m wider.
static func footprint(s: Dictionary, cell: float, margin: float = 0.0) -> PackedVector2Array:
	var p: Vector3 = s["pos"]
	return _corners(Vector2(p.x, p.z), float(s["rot"]), Vector2(float(s["nx"]), float(s["nz"])) * cell + Vector2.ONE * margin * 2.0)


static func _corners(c: Vector2, yaw: float, size: Vector2) -> PackedVector2Array:
	var x: Vector2 = Vector2(cos(yaw), -sin(yaw)) * size.x * 0.5
	var z: Vector2 = Vector2(sin(yaw), cos(yaw)) * size.y * 0.5
	return [c - x - z, c + x - z, c + x + z, c - x + z]
