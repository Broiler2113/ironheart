class_name CityGenerator
extends RefCounted
## Lays out the district (spec 9.1). Pure: the same layout and seed give the
## same plan. Blocks sit on a grid between streets; clear zones clip blocks
## or drop them; the landmark takes the block nearest landmark_pos; the rest
## become parks or one or two lots, and a seeded pick of lots gets buildings
## of weighted archetypes. The elevated highway runs along one street.
##
## plan() returns {"buildings": Array[Dictionary], "blocks": Array[Rect2],
## "parks": Array[Rect2]}; a building is {archetype, pos, nx, ny, nz, seed,
## rot}. Rects are x/z.

## Blocks clipped below this (m) are dropped.
const MIN_BLOCK: float = 20.0
## Smallest footprint (cells) a lot may shrink a building to.
const MIN_CELLS: int = 3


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
	var free: Array[Rect2] = blocks.duplicate()
	if layout.landmark and not free.is_empty():
		var best: int = 0
		for i: int in free.size():
			if free[i].get_center().distance_to(layout.landmark_pos) < free[best].get_center().distance_to(layout.landmark_pos):
				best = i
		var spec: Dictionary = _building(layout.landmark, free[best], layout, rng)
		if not spec.is_empty():
			buildings.append(spec)
		free.remove_at(best)
	var lots: Array[Rect2] = []
	var lot_block: Array[int] = []
	for i: int in free.size():
		if rng.randf() < layout.park_chance:
			parks.append(free[i])
			continue
		for lot: Rect2 in _split(free[i], rng.randf() < layout.two_lot_chance):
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
		var spec: Dictionary = _building(_pick(layout.archetypes, rng), lots[k], layout, rng)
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
	return {"buildings": buildings, "blocks": blocks, "parks": parks}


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


## One lot, or two halves across the longer side.
static func _split(r: Rect2, two: bool) -> Array[Rect2]:
	if not two:
		return [r]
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
static func _building(arch: BuildingArchetype, lot: Rect2, layout: CityLayout, rng: RandomNumberGenerator) -> Dictionary:
	var fit := Vector2i(floori((lot.size.x - layout.lot_margin * 2.0) / layout.cell_size), floori((lot.size.y - layout.lot_margin * 2.0) / layout.cell_size))
	var nx: int = mini(rng.randi_range(arch.footprint_min, arch.footprint_max), fit.x)
	var nz: int = mini(rng.randi_range(arch.footprint_min, arch.footprint_max), fit.y)
	var ny: int = rng.randi_range(arch.floors_min, arch.floors_max)
	var s: int = rng.randi()
	if nx < MIN_CELLS or nz < MIN_CELLS:
		return {}
	var c: Vector2 = lot.get_center()
	return {"archetype": arch, "pos": Vector3(c.x, 0.0, c.y), "nx": nx, "ny": ny, "nz": nz, "seed": s, "rot": 0.0}
