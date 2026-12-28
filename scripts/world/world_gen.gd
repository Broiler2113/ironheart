class_name WorldGen
extends RefCounted
## The large city as data (spec v2 12.1, 12.4), one chunk at a time:
## StreetPlan's blocks, built up by CityGenerator.fill in the zone each lies
## in, and its streets. A chunk holds the blocks whose middles fall in it
## and what of the streets lies in it; every block draws from its own
## generator seeded by (map seed, block), so a chunk comes out the same
## whatever order or thread makes it. Thread safe: generate(), arrays() and
## scatter() only read.

const LAMP_INSET: float = 0.25  ## m lamps stand in from the kerb
const LAMP_CLEAR: float = 2.0  ## ... and off another street

var world: WorldLayout
var city: CityLayout
var streets: StreetPlan
var map_seed: int = 0
## Half the map's side (m): the WorldLayout's unless a mission map sets it.
var map_half: float = 0.0
## Every block in this zone (a biome's) instead of by distance.
var zone_override: ZoneDef = null
## Blocks (by id) something else stands on: no buildings of their own.
var taken: Dictionary[int, bool] = {}
## Nothing is built in these: the fight's boulevard and plaza, a biome's
## features ...
var clear: Array[Rect2] = []
## ... and nothing is strewn in these.
var keep_out: Array[Rect2] = []


func _init(p_world: WorldLayout, p_city: CityLayout, p_seed: int, p_half: float = 0.0, biome: BiomeDef = null) -> void:
	world = p_world
	city = p_city
	map_seed = p_seed
	map_half = p_half if p_half > 0.0 else world.map_half
	streets = StreetPlan.new(city, map_seed, map_half - world.edge_margin)
	if biome and not biome.archetypes.is_empty():
		zone_override = world.wild.duplicate() as ZoneDef
		zone_override.archetypes = biome.archetypes
		zone_override.park_chance = biome.park_chance
		zone_override.fill_chance = biome.fill_chance
		zone_override.scatter = biome.density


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
	if p.length() < world.centre_radius:
		return world.centre
	if p.length() < world.downtown_radius:
		return world.downtown
	if p.x > world.industrial_from:
		return world.industrial
	return world.suburbs


## StreetPlan.within(): what is kept clear of a paved block is a green of
## its own, and the rest of it a block or more.
func within(area: Rect2) -> Dictionary:
	var d: Dictionary = streets.within(area)
	var blocks: Array[StreetPlan.Block] = []
	for b: StreetPlan.Block in d["blocks"]:
		var greens: Array[PackedVector2Array] = []
		var rest: Array[PackedVector2Array] = [b.poly]
		for r: Rect2 in clear if zone_at(b.centre).pad >= 0 else []:
			var left: Array[PackedVector2Array] = []
			for p: PackedVector2Array in rest:
				var green: PackedVector2Array = StreetPlan.cut_to(p, r)
				if StreetPlan.area_of(green) > 1.0:
					greens.append(green)
				left.append_array(StreetPlan.without(p, r))
			rest = left
		if greens.is_empty():
			blocks.append(b)
			continue
		for k: int in rest.size() + greens.size():
			var piece := StreetPlan.Block.new(b.id if k == 0 else -(b.id * 32 + k), rest[k] if k < rest.size() else greens[k - rest.size()])
			piece.green = k >= rest.size()
			blocks.append(piece)
	d["blocks"] = blocks
	return d


func is_clear(p: Vector2) -> bool:
	return clear.any(func(r: Rect2) -> bool: return r.has_point(p))


## Decides what block `b` is and, if `built`, what stands on it.
func settle(b: StreetPlan.Block, built: bool = true) -> void:
	b.zone = zone_at(b.centre)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([map_seed, b.id])
	b.park = rng.randf() < b.zone.park_chance or b.area < b.zone.park_under or b.green
	if taken.has(b.id):
		b.park = b.zone.pad < 0  # in the wild things grow round what took it
	elif built and not b.park:
		b.buildings = CityGenerator.fill(b, city, clear, rng)


## {key, blocks: [StreetPlan.Block], streets: [StreetPlan.Street],
## buildings: [spec], lamps}; building specs are CityGenerator's, positions
## in absolute map metres.
func generate(c: Vector2i) -> Dictionary:
	var d: Dictionary = within(chunk_rect(c))
	var buildings: Array[Dictionary] = []
	for b: StreetPlan.Block in d["blocks"]:
		settle(b)
		buildings.append_array(b.buildings)
	d["key"] = c
	d["buildings"] = buildings
	d["lamps"] = lamps(d)
	return d


## The street lamps in a chunk (x, z and yaw: their z axis is over the
## street): one every lamp_spacing m of a paved street, on its two sides in
## turn, none where another street comes in.
func lamps(d: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	var r: Rect2 = chunk_rect(d["key"])
	for s: StreetPlan.Street in d["streets"]:
		var span: Vector2 = StreetPlan.span_of(StreetPlan.cut_to(s.poly, r), s.dir)
		for n: int in range(ceili(span.x / city.lamp_spacing), floori(span.y / city.lamp_spacing) + 1):
			var hand: float = 1.0 if n % 2 == 0 else -1.0
			var p: Vector2 = s.point(float(n) * city.lamp_spacing, hand * (s.width * 0.5 + LAMP_INSET))
			if r.has_point(p) and zone_at(p).pad >= 0 and minf(s.left(p, 0), s.left(p, 1)) > LAMP_CLEAR \
					and not d["streets"].any(func(o: StreetPlan.Street) -> bool: return o != s and _on(o, p)):
				out.append(Vector3(p.x, p.y, atan2(-hand * s.side.x, -hand * s.side.y)))
	return out


## `p` is on street `o`, or so close that a lamp there would stand in its mouth.
static func _on(o: StreetPlan.Street, p: Vector2) -> bool:
	return absf(o.side.dot(p) - o.at) < o.width * 0.5 + LAMP_CLEAR and minf(o.left(p, 0), o.left(p, 1)) > -LAMP_CLEAR


## A number that changes with anything generate() decided (determinism
## tests compare it).
static func chunk_hash(d: Dictionary) -> int:
	var flat: Array = [d["key"]]
	for b: StreetPlan.Block in d["blocks"]:
		flat.append_array([b.id, b.poly, b.zone.id, b.park])
	for s: StreetPlan.Street in d["streets"]:
		flat.append_array([s.id, s.poly])
	for s: Dictionary in d["buildings"]:
		flat.append_array([s["pos"], s["rot"], s["nx"], s["ny"], s["nz"], s["seed"], (s["archetype"] as Resource).resource_path])
	flat.append(d["lamps"])
	return hash(var_to_str(flat))


## Mesh arrays for a chunk, made on the worker: "pads" (the blocks' slabs)
## and "streets" (what of them lies in the chunk), both shown at any
## distance, and `hlod`.
func arrays(d: Dictionary) -> Dictionary:
	var pads := Pieces.new()
	for b: StreetPlan.Block in d["blocks"]:
		if b.zone.pad >= 0:
			pads.pad(b.poly, Ground.Layer.GRASS if b.park else b.zone.pad)
	var roads := Pieces.new()
	for s: StreetPlan.Street in d["streets"]:
		roads.street(s, chunk_rect(d["key"]))
	return {"pads": pads.arrays(), "streets": roads.arrays(), "hlod": hlod(d)}


## A box per building and one more per step of a tower, shown while the chunk
## is too far for real buildings, and in the mirror: the sides wear the kit's
## rendered facade a cell and a floor per tile, UV2.x the kit
## (`hlod_facade.gdshader`). `tops` (building index -> height) shortens
## damaged ones.
func hlod(d: Dictionary, tops: Dictionary = {}) -> Array:
	var out := Pieces.new()
	var list: Array = d["buildings"]
	var paint := RandomNumberGenerator.new()
	for i: int in list.size():
		var s: Dictionary = list[i]
		var arch: BuildingArchetype = s["archetype"]
		var h: float = float(tops.get(i, float(s["ny"]) * arch.floor_height))
		if h <= 0.0:
			continue
		paint.seed = int(s["seed"])
		var col: Color = Building.tint(arch, paint) * 0.25
		var floors: PackedInt32Array = BuildingGrid.steps(arch, s["nx"], s["ny"], s["nz"])
		floors.append(s["ny"])
		for k: int in floors.size():
			var size := Vector3(float(int(s["nx"]) - 2 * k) * city.cell_size, minf(h, float(floors[k]) * arch.floor_height), float(int(s["nz"]) - 2 * k) * city.cell_size)
			out.box(s["pos"], float(s["rot"]), size, col, Vector2(city.cell_size, arch.floor_height), BuildingArchetype.KIT_ALBEDO.keys().find(arch.kit))
			if size.y >= h:
				break
		if arch.roof == BuildingArchetype.Roof.PITCHED and h >= float(s["ny"]) * arch.floor_height:
			out.gable(s["pos"], float(s["rot"]), Vector3(float(s["nx"]) * city.cell_size, h, float(s["nz"]) * city.cell_size), col,
				Vector2(city.cell_size, arch.floor_height), Building.look(s["seed"]), arch.kit)
	return out.arrays()


## The chunk's dressing, made on the worker: def -> ScatterField.prepare()
## (ScatterGen per block, by its zone).
func scatter(d: Dictionary) -> Dictionary:
	var density: FastNoiseLite = ScatterGen.density_map(map_seed)
	var placed: Dictionary = {}
	for b: StreetPlan.Block in d["blocks"]:
		ScatterGen.block(placed, b, keep_out, city.cell_size, hash([map_seed, b.id, &"scatter"]), density)
	var out: Dictionary = {}
	for def: ScatterDef in placed:
		out[def] = ScatterField.prepare(def, placed[def])
	return out


## Triangles for one mesh.
class Pieces:
	const PAD: float = 0.15  ## how high a block's slab stands (m)
	const STREET: float = 0.01  ## ... and a street's surface
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()

	func _add(p: Vector3, n: Vector3, col: Color, uv: Vector2, uv2: Vector2) -> void:
		verts.append(p)
		normals.append(n)
		colors.append(col)
		uvs.append(uv)
		uv2s.append(uv2)

	## A building's stand-in on the ground at `foot`, five faces (no bottom).
	## `tile` (m): a UV unit across and up the sides; `kit` goes in UV2.x.
	## `hlod_facade` takes `col` times four.
	func box(foot: Vector3, yaw: float, size: Vector3, col: Color, tile: Vector2, kit: int) -> void:
		var turn := Basis(Vector3.UP, yaw)
		var c := Vector3(0.0, size.y * 0.5, 0.0)
		var own: float = float(absi(hash(foot.snappedf(0.1))) % 97)  # whole cells: other windows lit per building
		for n: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var u: Vector3 = Vector3.FORWARD if n == Vector3.UP else Vector3.UP
			var v: Vector3 = n.cross(u)
			var o: Vector3 = c + n * absf(n.dot(size)) * 0.5
			var du: Vector3 = u * absf(u.dot(size)) * 0.5
			var dv: Vector3 = v * absf(v.dot(size)) * 0.5
			for p: Vector3 in [o - du - dv, o + du + dv, o + du - dv, o - du - dv, o - du + dv, o + du + dv]:  # clockwise = front
				# Sides: along the face from its corner, up from the ground (the facade's top is v = 0).
				var along: float = (p - (o - du - dv)).dot(v)
				_add(foot + turn * p, turn * n, col if n == Vector3.UP else col.darkened(0.12),
					Vector2(along / tile.x + own, (size.y - p.y) / tile.y) if n != Vector3.UP else Vector2(0.05, 0.5), Vector2(float(kit), 0.0))

	## The pitched roof (Building.look's `y`) and the gables on the box of a
	## house: as steep as `tile`, a storey up per cell, out over the walls.
	func gable(foot: Vector3, yaw: float, size: Vector3, col: Color, tile: Vector2, look: Vector2, kit: String) -> void:
		var turn := Basis(Vector3.UP, yaw)
		var ridge: Vector3 = Vector3.RIGHT if size.x >= size.z else Vector3.BACK
		var side: Vector3 = ridge.cross(Vector3.UP)
		var wide: float = absf(size.dot(side)) * 0.5
		var long: Vector3 = ridge * absf(size.dot(ridge)) * 0.5
		var steep: float = tile.y / tile.x
		var top := Vector3(0.0, size.y + wide * steep, 0.0)
		var roof := Vector2(float(BuildingArchetype.KIT_ALBEDO.size() + floori(look.y * BuildingArchetype.ROOFS)), 0.0)
		var wall := Vector2(float(BuildingArchetype.KIT_ALBEDO.keys().find(kit)), 0.0)
		for s: float in [-1.0, 1.0]:
			var n: Vector3 = (side * s * steep + Vector3.UP).normalized()
			var low: Vector3 = side * s * (wide + 0.7) + Vector3(0.0, size.y - 0.7 * steep, 0.0)
			var end: Vector3 = long + ridge * 0.5
			var up: float = top.y / tile.y
			for q: Array in [[low - end * s, 0.0], [top + end * s, up], [low + end * s, 0.0], [low - end * s, 0.0], [top - end * s, up], [top + end * s, up]]:
				var p: Vector3 = q[0]
				_add(foot + turn * p, turn * n, Color(0.25, 0.25, 0.25, 0.25), Vector2(p.dot(ridge) / tile.x, -float(q[1])), roof)
			for p: Vector3 in [side * wide * s + Vector3(0.0, size.y, 0.0), top, side * wide * -s + Vector3(0.0, size.y, 0.0)]:
				_add(foot + turn * (p + long * s), turn * ridge * s, col.darkened(0.12), Vector2(0.05, 0.5), wall)

	## A block's slab, filled with `layer` (Ground.Layer) inside its kerb and
	## sidewalk (`pad` shader): each edge has the part of the top nearest to
	## it. UV: m in from that edge and along it.
	func pad(poly: PackedVector2Array, layer: int) -> void:
		var col := Color8(layer, 0, 0)
		var n: int = poly.size()
		var away := PackedVector2Array()
		for i: int in n:
			away.append(poly[i].direction_to(poly[(i + 1) % n]).orthogonal())
		for i: int in n:
			var a: Vector2 = poly[i]
			var b: Vector2 = poly[(i + 1) % n]
			var top: PackedVector2Array = poly
			for j: int in n:
				if j != i:
					top = StreetPlan.clip(top, away[j] - away[i], away[j].dot(poly[j]) - away[i].dot(a))
			var along: Vector2 = a.direction_to(b)
			for k: int in range(1, top.size() - 1):
				for p: Vector2 in [top[0], top[k], top[k + 1]]:
					_add(Vector3(p.x, PAD, p.y), Vector3.UP, col, Vector2((a - p).dot(away[i]), (p - a).dot(along)), Vector2.ZERO)
			for q: Array in [[a, 0.0], [b, PAD], [a, PAD], [a, 0.0], [b, 0.0], [b, PAD]]:
				var p: Vector2 = q[0]
				_add(Vector3(p.x, q[1], p.y), Vector3(away[i].x, 0.0, away[i].y), col, Vector2(0.0, (p - a).dot(along)), Vector2.ZERO)

	## What of a street's surface lies in `r` (`street` shader). UV: m right
	## of its middle and along it, UV2: m to its two ends, COLOR: its width
	## (m / 100), a number of its own, its direction (0 to 1 each).
	func street(s: StreetPlan.Street, r: Rect2) -> void:
		var top: PackedVector2Array = StreetPlan.cut_to(s.poly, r)
		var col := Color(s.width / 100.0, float(absi(hash(s.id)) % 256) / 255.0, s.dir.x * 0.5 + 0.5, s.dir.y * 0.5 + 0.5)
		for k: int in range(1, top.size() - 1):
			for p: Vector2 in [top[0], top[k], top[k + 1]]:
				_add(Vector3(p.x, STREET, p.y), Vector3.UP, col, Vector2(p.dot(s.side) - s.at, p.dot(s.dir)), Vector2(s.left(p, 0), s.left(p, 1)))

	func arrays() -> Array:
		if verts.is_empty():
			return []
		var a: Array = []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		a[Mesh.ARRAY_TEX_UV] = uvs
		a[Mesh.ARRAY_TEX_UV2] = uv2s
		return a
