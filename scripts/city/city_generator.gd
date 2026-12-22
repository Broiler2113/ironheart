class_name CityGenerator
extends RefCounted
## Lays out the district (spec 9.1). Pure: the same layout and seed give the
## same plan. Blocks sit on a grid between streets; clear zones clip blocks
## or drop them; the landmark takes the block nearest landmark_pos; the rest
## become parks or one, two or four lots, and a seeded pick of lots gets buildings
## of weighted archetypes. The elevated highway runs along one street.
##
## The gas station and substation take the blocks nearest their positions;
## cars park along the streets, lamp posts stand at block corners and trees
## in the parks.
##
## plan() returns {"buildings", "blocks", "parks", "props"}: a building is
## {archetype, pos, nx, ny, nz, seed, rot}, a prop {kind (PropStats.Kind),
## pos, rot, seed}. Rects are x/z.

## Blocks clipped below this (m) are dropped.
const MIN_BLOCK: float = 20.0
## Smallest footprint (cells) a lot may shrink a building to.
const MIN_CELLS: int = 3
## Parked cars stand this far out from the block edge; lamps this far.
const CAR_OFFSET: float = 5.0
const LAMP_OFFSET: float = 2.0
## Gas station and substation parts around their block's centre: kind, x, y, z.
const GAS_STATION: Array = [
	[PropStats.Kind.CANOPY, 0.0, 6.5, -2.0], [PropStats.Kind.SHOP, 0.0, 0.0, -13.0],
	[PropStats.Kind.PUMP, -5.0, 0.0, -4.5], [PropStats.Kind.PUMP, 5.0, 0.0, -4.5],
	[PropStats.Kind.PUMP, -5.0, 0.0, 0.5], [PropStats.Kind.PUMP, 5.0, 0.0, 0.5],
	[PropStats.Kind.FUEL_TANK, -7.0, 0.0, 11.0], [PropStats.Kind.FUEL_TANK, 0.0, 0.0, 11.0],
	[PropStats.Kind.FUEL_TANK, 7.0, 0.0, 11.0]]
const SUBSTATION: Array = [
	[PropStats.Kind.TRANSFORMER, -9.0, 0.0, 0.0], [PropStats.Kind.TRANSFORMER, 0.0, 0.0, 0.0],
	[PropStats.Kind.TRANSFORMER, 9.0, 0.0, 0.0]]


static func plan(layout: CityLayout, p_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var pitch: float = layout.block_size + layout.street_width
	var n: int = floori(layout.half_size * 2.0 / pitch)
	var blocks: Array[Rect2] = []
	for iz: int in n:
		for ix: int in n:
			var c := Vector2(float(ix) - float(n - 1) * 0.5, float(iz) - float(n - 1) * 0.5) * pitch
			var r := Rect2(c - Vector2.ONE * layout.block_size * 0.5, Vector2.ONE * layout.block_size)
			for zone: Rect2 in layout.clear_zones:
				r = _clip(r, zone)
			if r.size.x >= MIN_BLOCK and r.size.y >= MIN_BLOCK:
				blocks.append(r)
	var buildings: Array[Dictionary] = []
	var parks: Array[Rect2] = []
	var props: Array[Dictionary] = []
	var free: Array[Rect2] = blocks.duplicate()
	if layout.landmark and not free.is_empty():
		var best: int = _nearest(free, layout.landmark_pos)
		var spec: Dictionary = building_spec(layout.landmark, free[best], layout, rng)
		if not spec.is_empty():
			buildings.append(spec)
		free.remove_at(best)
	for site: Array in [[layout.gas_station_pos, GAS_STATION], [layout.substation_pos, SUBSTATION]]:
		if free.is_empty() or layout.props.is_empty():
			break
		var best: int = _nearest(free, site[0] as Vector2)
		var c: Vector2 = free[best].get_center()
		for part: Array in site[1] as Array:
			props.append({"kind": part[0], "pos": Vector3(c.x + float(part[1]), float(part[2]), c.y + float(part[3])), "rot": 0.0, "seed": rng.randi()})
		free.remove_at(best)
	var lots: Array[Rect2] = []
	var lot_block: Array[int] = []
	for i: int in free.size():
		if rng.randf() < layout.park_chance:
			parks.append(free[i])
			continue
		var roll: float = rng.randf()
		var count: int = 4 if roll < layout.four_lot_chance else (2 if roll < layout.four_lot_chance + layout.two_lot_chance else 1)
		for lot: Rect2 in split_lots(free[i], count):
			lots.append(lot)
			lot_block.append(i)
	var order: Array[int] = []
	for i: int in lots.size():
		order.append(i)
	for i: int in range(order.size() - 1, 0, -1):  # seeded Fisher-Yates
		var j: int = rng.randi_range(0, i)
		var t: int = order[i]
		order[i] = order[j]
		order[j] = t
	var want: int = rng.randi_range(layout.buildings_min, layout.buildings_max)
	var built: Dictionary = {}  ## block index -> true
	var placed: int = 0
	for k: int in order:
		if placed >= want:
			break
		var spec: Dictionary = building_spec(_pick(layout.archetypes, rng), lots[k], layout, rng)
		if spec.is_empty():
			continue
		buildings.append(spec)
		placed += 1
		built[lot_block[k]] = true
	for i: int in free.size():
		if not built.has(i) and not parks.has(free[i]):
			parks.append(free[i])
	if layout.highway:
		var length: float = layout.highway_z.y - layout.highway_z.x
		buildings.append({
			"archetype": layout.highway,
			"pos": Vector3(layout.highway_x, 0.0, (layout.highway_z.x + layout.highway_z.y) * 0.5),
			"nx": maxi(floori(length / layout.cell_size), 1),
			"ny": rng.randi_range(layout.highway.floors_min, layout.highway.floors_max),
			"nz": layout.highway.footprint_min,
			"seed": rng.randi(),
			"rot": PI * 0.5,
		})
	if not layout.props.is_empty():
		_street_props(blocks, parks, layout, rng, props)
	return {"buildings": buildings, "blocks": blocks, "parks": parks, "props": props}


## Cars parked along random block sides, lamp posts on two corners of every
## block, trees in the parks.
static func _street_props(blocks: Array[Rect2], parks: Array[Rect2], layout: CityLayout, rng: RandomNumberGenerator, props: Array[Dictionary]) -> void:
	for n: int in layout.cars:
		var b: Rect2 = blocks[rng.randi() % blocks.size()]
		var t: float = rng.randf_range(0.15, 0.85)
		var flip: float = PI if rng.randf() < 0.5 else 0.0
		var pos: Vector3
		var rot: float = 0.0
		match rng.randi() % 4:
			0:
				pos = Vector3(lerpf(b.position.x, b.end.x, t), 0.0, b.position.y - CAR_OFFSET)
				rot = PI * 0.5
			1:
				pos = Vector3(b.end.x + CAR_OFFSET, 0.0, lerpf(b.position.y, b.end.y, t))
			2:
				pos = Vector3(lerpf(b.position.x, b.end.x, t), 0.0, b.end.y + CAR_OFFSET)
				rot = PI * 0.5
			_:
				pos = Vector3(b.position.x - CAR_OFFSET, 0.0, lerpf(b.position.y, b.end.y, t))
		props.append({"kind": PropStats.Kind.CAR, "pos": pos, "rot": rot + flip, "seed": rng.randi()})
	for b: Rect2 in blocks:
		props.append({"kind": PropStats.Kind.LAMP, "pos": Vector3(b.position.x - LAMP_OFFSET, 0.0, b.position.y - LAMP_OFFSET), "rot": PI * 0.25, "seed": rng.randi()})
		props.append({"kind": PropStats.Kind.LAMP, "pos": Vector3(b.end.x + LAMP_OFFSET, 0.0, b.end.y + LAMP_OFFSET), "rot": -PI * 0.75, "seed": rng.randi()})
	for park: Rect2 in parks:
		var area: Rect2 = park.grow(-6.0)
		if area.size.x <= 0.0 or area.size.y <= 0.0:
			continue
		for n: int in rng.randi_range(layout.trees_min, layout.trees_max):
			var p := Vector3(rng.randf_range(area.position.x, area.end.x), 0.0, rng.randf_range(area.position.y, area.end.y))
			props.append({"kind": PropStats.Kind.TREE, "pos": p, "rot": rng.randf() * TAU, "seed": rng.randi()})


## Half the side of the square the district's blocks fill (m).
static func blocks_half(layout: CityLayout) -> float:
	var pitch: float = layout.block_size + layout.street_width
	var n: int = floori(layout.half_size * 2.0 / pitch)
	return float(n - 1) * 0.5 * pitch + layout.block_size * 0.5


## Where the district's block grid sits on WorldGen's (whose blocks centre
## on whole pitches): half a pitch over when the district has an even count.
static func grid_offset(layout: CityLayout) -> float:
	var n: int = floori(layout.half_size * 2.0 / (layout.block_size + layout.street_width))
	return 0.5 if n % 2 == 0 else 0.0


static func _nearest(rects: Array[Rect2], to: Vector2) -> int:
	var best: int = 0
	for i: int in rects.size():
		if rects[i].get_center().distance_to(to) < rects[best].get_center().distance_to(to):
			best = i
	return best


## What is left of `r` beside `zone`: the largest of the four side pieces.
static func _clip(r: Rect2, zone: Rect2) -> Rect2:
	if not r.intersects(zone):
		return r
	var best := Rect2()
	for c: Rect2 in [
		Rect2(r.position, Vector2(zone.position.x - r.position.x, r.size.y)),
		Rect2(Vector2(zone.end.x, r.position.y), Vector2(r.end.x - zone.end.x, r.size.y)),
		Rect2(r.position, Vector2(r.size.x, zone.position.y - r.position.y)),
		Rect2(Vector2(r.position.x, zone.end.y), Vector2(r.size.x, r.end.y - zone.end.y)),
	]:
		if c.size.x > 0.0 and c.size.y > 0.0 and c.get_area() > best.get_area():
			best = c
	return best


## One lot, two halves along the long side, or four quarters.
static func split_lots(r: Rect2, count: int) -> Array[Rect2]:
	if count == 1:
		return [r]
	if count == 4:
		var q: Vector2 = r.size * 0.5
		return [Rect2(r.position, q), Rect2(r.position + Vector2(q.x, 0.0), q),
			Rect2(r.position + Vector2(0.0, q.y), q), Rect2(r.position + q, q)]
	if r.size.x >= r.size.y:
		var h: float = r.size.x * 0.5
		return [Rect2(r.position, Vector2(h, r.size.y)), Rect2(r.position + Vector2(h, 0.0), Vector2(h, r.size.y))]
	var v: float = r.size.y * 0.5
	return [Rect2(r.position, Vector2(r.size.x, v)), Rect2(r.position + Vector2(0.0, v), Vector2(r.size.x, v))]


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


## A building of `arch` centred on `lot`, shrunk to fit; {} when it can't.
static func building_spec(arch: BuildingArchetype, lot: Rect2, layout: CityLayout, rng: RandomNumberGenerator) -> Dictionary:
	var fit := Vector2i(floori((lot.size.x - layout.lot_margin * 2.0) / layout.cell_size), floori((lot.size.y - layout.lot_margin * 2.0) / layout.cell_size))
	var nx: int = mini(rng.randi_range(arch.footprint_min, arch.footprint_max), fit.x)
	var nz: int = mini(rng.randi_range(arch.footprint_min, arch.footprint_max), fit.y)
	var ny: int = rng.randi_range(arch.floors_min, arch.floors_max)
	var s: int = rng.randi()
	if nx < MIN_CELLS or nz < MIN_CELLS:
		return {}
	var c: Vector2 = lot.get_center()
	return {"archetype": arch, "pos": Vector3(c.x, 0.0, c.y), "nx": nx, "ny": ny, "nz": nz, "seed": s, "rot": 0.0}
