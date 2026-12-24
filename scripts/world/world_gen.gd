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
## Half the map's side (m); the WorldLayout's unless a mission map sets it.
var map_half: float = 0.0
## No blocks inside this half-side (m): a mission map's fight core.
var core_half: float = 0.0
## Block centres sit at (whole + offset) pitches, to line up with the core's.
var offset: float = 0.0
## Every block in this zone (a biome's outskirts) instead of by distance.
var zone_override: ZoneDef = null


func _init(p_world: WorldLayout, p_city: CityLayout, p_seed: int) -> void:
	world = p_world
	city = p_city
	map_seed = p_seed
	map_half = world.map_half


func pitch() -> float:
	return city.block_size + city.street_width


func chunk_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / world.chunk_size), floori(p.y / world.chunk_size))


func chunk_rect(c: Vector2i) -> Rect2:
	return Rect2(Vector2(c) * world.chunk_size, Vector2.ONE * world.chunk_size)


## Every chunk of the map.
func all_chunks() -> Array[Vector2i]:
	var lo: Vector2i = chunk_of(-Vector2.ONE * map_half)
	var hi: Vector2i = chunk_of(Vector2.ONE * (map_half - 0.01))
	var out: Array[Vector2i] = []
	for z: int in range(lo.y, hi.y + 1):
		for x: int in range(lo.x, hi.x + 1):
			out.append(Vector2i(x, z))
	return out


func zone_at(p: Vector2) -> ZoneDef:
	if zone_override:
		return zone_override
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
	var limit: float = map_half - world.edge_margin
	var core := Rect2(-Vector2.ONE * core_half, Vector2.ONE * core_half * 2.0)
	var blocks: Array = []
	var parks: Array[Rect2] = []
	var buildings: Array[Dictionary] = []
	for bz: int in range(ceili(rect.position.y / pt - offset), ceili(rect.end.y / pt - offset)):
		for bx: int in range(ceili(rect.position.x / pt - offset), ceili(rect.end.x / pt - offset)):
			var centre := (Vector2(float(bx), float(bz)) + Vector2.ONE * offset) * pt
			if bx == 0 or bz == 0 or absf(centre.x) + half_block > limit or absf(centre.y) + half_block > limit:
				continue
			var r := Rect2(centre - Vector2.ONE * half_block, Vector2.ONE * city.block_size)
			if core_half > 0.0 and r.intersects(core):
				continue
			var zone: ZoneDef = zone_at(centre)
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


## Mesh arrays for a chunk, made on the worker: "pads" (the blocks' slabs,
## shown at any distance; none in the wild) and "hlod" (one box
## per building, shown while the chunk is too far for real buildings: its
## sides wear the kit's rendered facade a cell and a floor per tile, UV2.x
## the kit, `hlod_facade.gdshader`).
## `tops` (building index -> height) shortens damaged buildings.
func arrays(d: Dictionary, tops: Dictionary = {}) -> Dictionary:
	var pads := Boxes.new()
	for b: Array in d["blocks"]:
		var r: Rect2 = b[0]
		var fill: int = _zone(b[1]).pad
		if fill >= 0:
			pads.pad(r, Ground.Layer.GRASS if (d["parks"] as Array).has(r) else fill)
	var hlod := Boxes.new()
	var list: Array = d["buildings"]
	var paint := RandomNumberGenerator.new()
	for i: int in list.size():
		var s: Dictionary = list[i]
		var arch: BuildingArchetype = s["archetype"]
		var h: float = float(tops.get(i, float(s["ny"]) * arch.floor_height))
		if h <= 0.0:
			continue
		var p: Vector3 = s["pos"]
		paint.seed = int(s["seed"])
		hlod.add(Vector3(p.x, h * 0.5, p.z), Vector3(float(s["nx"]) * city.cell_size, h, float(s["nz"]) * city.cell_size), Building.tint(arch, paint) * 0.25,
			Vector2(city.cell_size, arch.floor_height), BuildingArchetype.KIT_ALBEDO.keys().find(arch.kit))
	return {"pads": pads.arrays(), "hlod": hlod.arrays()}


func _zone(id: StringName) -> ZoneDef:
	if zone_override:
		return zone_override
	return world.downtown if id == world.downtown.id else (world.industrial if id == world.industrial.id else world.suburbs)


## The chunk's dressing, made on the worker: def -> ScatterField.prepare()
## (ScatterGen per block, by its zone).
func scatter(d: Dictionary) -> Dictionary:
	var density: FastNoiseLite = ScatterGen.density_map(map_seed)
	var placed: Dictionary = {}
	var parks: Array = d["parks"]
	for b: Array in d["blocks"]:
		var zone: ZoneDef = _zone(b[1])
		if zone.scatter.is_empty():
			continue
		var r: Rect2 = b[0]
		var on: Array = []
		for s: Dictionary in d["buildings"]:
			var p: Vector3 = s["pos"]
			if r.has_point(Vector2(p.x, p.z)):
				on.append(s)
		ScatterGen.block(placed, zone.scatter, r, parks.has(r), on, city.cell_size, hash([map_seed, r.position]), density)
	var out: Dictionary = {}
	for def: ScatterDef in placed:
		out[def] = ScatterField.prepare(def, placed[def])
	return out


## Box geometry with vertex colours, five faces (no bottom).
class Boxes:
	const PAD: float = 0.15  ## how high a block's slab stands (m)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()

	## `tile` (m): a UV unit across and up the sides; `kit` goes in UV2.x
	## (-1: no UVs, the pads). `hlod_facade` takes `col` times four.
	func add(c: Vector3, size: Vector3, col: Color, tile := Vector2.ONE, kit: int = -1) -> void:
		var h: Vector3 = size * 0.5
		var own: float = float(absi(hash(c.snappedf(0.1))) % 97)  # whole cells: other windows lit per building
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
				if kit >= 0:
					# Sides: along the face from its corner, up from the ground (the facade's top is v = 0).
					var along: float = (p - (o - du - dv)).dot(v.normalized())
					uvs.append(Vector2(along / tile.x + own, (c.y + h.y - p.y) / tile.y) if n != Vector3.UP else Vector2(0.05, 0.5))
					uv2s.append(Vector2(float(kit), 0.0))

	## A block's slab, filled with `layer` (Ground.Layer) inside its kerb and
	## sidewalk (`pad` shader).
	func pad(r: Rect2, layer: int) -> void:
		var from: int = verts.size()
		add(Vector3(r.get_center().x, PAD * 0.5, r.get_center().y), Vector3(r.size.x, PAD, r.size.y), Color8(layer, 0, 0))
		for i: int in range(from, verts.size()):
			uvs.append(Vector2(verts[i].x, verts[i].z) - r.position)
			uv2s.append(r.size)

	func arrays() -> Array:
		if verts.is_empty():
			return []
		var a: Array = []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		if not uvs.is_empty():
			a[Mesh.ARRAY_TEX_UV] = uvs
			a[Mesh.ARRAY_TEX_UV2] = uv2s
		return a
