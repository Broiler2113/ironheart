class_name WorldGen
extends RefCounted
## The large city as data (spec v2 12.1, 12.4), one chunk at a time. Blocks
## sit on one grid over the whole map (CityLayout block and street sizes);
## a chunk holds the blocks whose centres fall in it, and every block draws
## from its own generator seeded by (map seed, block), so a chunk comes out
## the same whatever order or thread makes it. The two centre lines of
## blocks are left open as avenues. Thread safe: generate() and arrays()
## only read the layouts.

var world: WorldLayout
var city: CityLayout
var map_seed: int = 0
## Park grass (the season's; set before any chunk is generated).
var grass: Color = City.GRASS


func _init(p_world: WorldLayout, p_city: CityLayout, p_seed: int) -> void:
	world = p_world
	city = p_city
	map_seed = p_seed


func pitch() -> float:
	return city.block_size + city.street_width


func chunk_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / world.chunk_size), floori(p.y / world.chunk_size))


func chunk_rect(c: Vector2i) -> Rect2:
	return Rect2(Vector2(c) * world.chunk_size, Vector2.ONE * world.chunk_size)


## Every chunk of the map.
func all_chunks() -> Array[Vector2i]:
	var lo: Vector2i = chunk_of(-Vector2.ONE * world.map_half)
	var hi: Vector2i = chunk_of(Vector2.ONE * (world.map_half - 0.01))
	var out: Array[Vector2i] = []
	for z: int in range(lo.y, hi.y + 1):
		for x: int in range(lo.x, hi.x + 1):
			out.append(Vector2i(x, z))
	return out


func zone_at(p: Vector2) -> ZoneDef:
	if p.length() < world.downtown_radius:
		return world.downtown
	if p.x > world.industrial_from:
		return world.industrial
	return world.suburbs


## {key, blocks: [[Rect2, zone id]], parks: [Rect2], buildings: [spec]};
## building specs are CityGenerator's, positions in absolute map metres.
func generate(c: Vector2i) -> Dictionary:
	var rect: Rect2 = chunk_rect(c)
	var pt: float = pitch()
	var half_block: float = city.block_size * 0.5
	var limit: float = world.map_half - world.edge_margin
	var blocks: Array = []
	var parks: Array[Rect2] = []
	var buildings: Array[Dictionary] = []
	for bz: int in range(ceili(rect.position.y / pt), ceili(rect.end.y / pt)):
		for bx: int in range(ceili(rect.position.x / pt), ceili(rect.end.x / pt)):
			var centre := Vector2(float(bx), float(bz)) * pt
			if bx == 0 or bz == 0 or absf(centre.x) + half_block > limit or absf(centre.y) + half_block > limit:
				continue
			var zone: ZoneDef = zone_at(centre)
			var r := Rect2(centre - Vector2.ONE * half_block, Vector2.ONE * city.block_size)
			blocks.append([r, zone.id])
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([map_seed, bx, bz])
			if rng.randf() < zone.park_chance:
				parks.append(r)
				continue
			var roll: float = rng.randf()
			var count: int = 4 if roll < zone.four_lot_chance else (2 if roll < zone.four_lot_chance + zone.two_lot_chance else 1)
			for lot: Rect2 in CityGenerator.split_lots(r, count):
				if rng.randf() >= zone.fill_chance:
					continue
				var arch: BuildingArchetype = zone.archetypes[rng.randi() % zone.archetypes.size()]
				var spec: Dictionary = CityGenerator.building_spec(arch, lot, city, rng)
				if not spec.is_empty():
					buildings.append(spec)
	return {"key": c, "blocks": blocks, "parks": parks, "buildings": buildings}


## A number that changes with anything generate() decided (determinism
## tests compare it).
static func chunk_hash(d: Dictionary) -> int:
	var flat: Array = [d["key"]]
	for b: Array in d["blocks"]:
		flat.append_array([b[0], b[1]])
	flat.append_array(d["parks"])
	for s: Dictionary in d["buildings"]:
		flat.append_array([s["pos"], s["nx"], s["ny"], s["nz"], s["seed"], (s["archetype"] as Resource).resource_path])
	return hash(var_to_str(flat))


## Mesh arrays for a chunk, made on the worker: "pads" (block paving and
## parks, shown at any distance) and "hlod" (one box per building, shown
## while the chunk is too far for real buildings). Coloured by vertex.
## `tops` (building index -> height) shortens damaged buildings.
func arrays(d: Dictionary, tops: Dictionary = {}) -> Dictionary:
	var pads := _Boxes.new()
	for b: Array in d["blocks"]:
		var r: Rect2 = b[0]
		var zone: ZoneDef = world.downtown if b[1] == world.downtown.id else (world.industrial if b[1] == world.industrial.id else world.suburbs)
		pads.add(Vector3(r.get_center().x, 0.06, r.get_center().y), Vector3(r.size.x, 0.12, r.size.y), zone.pad_color)
	for r: Rect2 in d["parks"]:
		pads.add(Vector3(r.get_center().x, 0.1, r.get_center().y), Vector3(r.size.x - 4.0, 0.12, r.size.y - 4.0), grass)
	var hlod := _Boxes.new()
	var list: Array = d["buildings"]
	for i: int in list.size():
		var s: Dictionary = list[i]
		var arch: BuildingArchetype = s["archetype"]
		var h: float = float(tops.get(i, float(s["ny"]) * arch.floor_height))
		if h <= 0.0:
			continue
		var p: Vector3 = s["pos"]
		hlod.add(Vector3(p.x, h * 0.5, p.z), Vector3(float(s["nx"]) * city.cell_size, h, float(s["nz"]) * city.cell_size), arch.facade_color)
	return {"pads": pads.arrays(), "hlod": hlod.arrays()}


## Box geometry with vertex colours, five faces (no bottom).
class _Boxes:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()

	func add(c: Vector3, size: Vector3, col: Color) -> void:
		var h: Vector3 = size * 0.5
		for n: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var u: Vector3 = Vector3.FORWARD if n == Vector3.UP else Vector3.UP
			var v: Vector3 = n.cross(u)
			var o: Vector3 = c + n * absf(n.dot(h))
			var du: Vector3 = u * absf(u.dot(h))
			var dv: Vector3 = v * absf(v.dot(h))
			var shade: Color = col if n == Vector3.UP else col.darkened(0.12)
			for p: Vector3 in [o - du - dv, o + du + dv, o + du - dv, o - du - dv, o - du + dv, o + du + dv]:  # clockwise = front
				verts.append(p)
				normals.append(n)
				colors.append(shade)

	func arrays() -> Array:
		if verts.is_empty():
			return []
		var a: Array = []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		return a
