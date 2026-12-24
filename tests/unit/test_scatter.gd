extends GutTest
## S6b (spec v2.3 4.1, 4.2): dressing keeps its spacing, is deterministic by
## seed, and meets the density targets counted per chunk; the field
## crushes T0 flat, tips T1 over and drops roof pieces, keeping them all.

var world: WorldLayout = load(StreamWorld.WORLD_PATH) as WorldLayout
var city_layout: CityLayout = load(City.LAYOUT_PATH) as CityLayout


func _gen(zone: ZoneDef, p_seed: int = 3) -> WorldGen:
	var gen := WorldGen.new(world, city_layout, p_seed)
	gen.zone_override = zone
	return gen


## Chunks well inside the map (a 3 x 3 patch off the avenues).
func _keys() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for z: int in range(2, 5):
		for x: int in range(2, 5):
			out.append(Vector2i(x, z))
	return out


func test_pieces_keep_their_distance_and_off_the_buildings() -> void:
	var gen: WorldGen = _gen(world.suburbs)
	var density: FastNoiseLite = ScatterGen.density_map(3)
	var n: int = 0
	var close: int = 0
	var inside: int = 0
	for b: StreetPlan.Block in gen.generate(Vector2i(2, 3))["blocks"]:
		var out: Dictionary = {}
		ScatterGen.block(out, b, [], city_layout.cell_size, 5, density)
		var at: Array[Vector3] = []  # x, z, spacing
		for d: ScatterDef in out:
			if d.rule == ScatterDef.Rule.ROOF:
				continue
			for i: int in ScatterField.pieces(out[d]):
				at.append(Vector3(out[d][i * ScatterGen.STRIDE], out[d][i * ScatterGen.STRIDE + 2], d.spacing))
		n += at.size()
		for i: int in at.size():
			var p := Vector2(at[i].x, at[i].y)
			inside += 1 if b.buildings.any(func(s: Dictionary) -> bool: return Geometry2D.is_point_in_polygon(p, CityGenerator.footprint(s, city_layout.cell_size))) else 0
			for j: int in i:
				close += 1 if p.distance_to(Vector2(at[j].x, at[j].y)) < minf((at[i].z + at[j].z) * 0.5, 8.0) - 0.001 else 0  # it looks 8 m round
	assert_gt(n, 100, "it dresses the blocks (%d)" % n)
	assert_eq(close, 0, "nothing closer than the spacing")
	assert_eq(inside, 0, "nothing inside a house")


func test_placement_is_deterministic() -> void:
	var a: Dictionary = _gen(world.downtown).scatter(_gen(world.downtown).generate(Vector2i(2, 3)))
	var b: Dictionary = _gen(world.downtown).scatter(_gen(world.downtown).generate(Vector2i(2, 3)))
	var c: Dictionary = _gen(world.downtown, 4).scatter(_gen(world.downtown, 4).generate(Vector2i(2, 3)))
	assert_eq(_hash(a), _hash(b), "same seed, same dressing")
	assert_ne(_hash(a), _hash(c), "another seed, other dressing")


func test_downtown_density() -> void:
	var gen: WorldGen = _gen(world.downtown)
	var kerb: float = 0.0
	var street: int = 0
	var buildings: int = 0
	var roofs: int = 0
	var roofed: Dictionary = {}
	var foot: float = 0.0
	var lot_area: float = 0.0
	for k: Vector2i in _keys():
		var d: Dictionary = gen.generate(k)
		var placed: Dictionary = gen.scatter(d)
		for b: StreetPlan.Block in d["blocks"]:
			for i: int in b.poly.size():
				kerb += b.poly[i].distance_to(b.poly[(i + 1) % b.poly.size()])
			if not b.park:
				lot_area += b.area
		for s: Dictionary in d["buildings"]:
			buildings += 1
			foot += StreetPlan.area_of(CityGenerator.footprint(s, city_layout.cell_size))
		for def: ScatterDef in placed:
			var data: PackedFloat32Array = (placed[def] as Array)[0]
			if def.rule == ScatterDef.Rule.SIDEWALK:
				street += ScatterField.pieces(data)
			elif def.rule == ScatterDef.Rule.ROOF:
				for i: int in range(0, data.size(), ScatterGen.STRIDE):
					roofed[Vector2i(floori(data[i] / 4.0), floori(data[i + 2] / 4.0))] = true
				roofs += ScatterField.pieces(data)
	var km2: float = float(_keys().size()) * pow(world.chunk_size / 1000.0, 2.0)
	var per_100m: float = float(street) / (kerb * 0.5) * 100.0  # a street has two kerbs
	assert_gte(per_100m, 40.0, "street pieces per 100 m of street (%.1f)" % per_100m)
	assert_gte(float(buildings) / km2, 120.0, "buildings per km² (%.0f)" % (float(buildings) / km2))
	var cover: float = foot / lot_area
	assert_true(cover >= 0.6 and cover <= 0.75, "footprints cover 60-75%% of the built blocks (%.0f%%)" % (cover * 100.0))
	assert_gte(float(roofs) / float(buildings), 1.0, "a roof piece or more on every roof (%.1f)" % (float(roofs) / float(buildings)))


func test_suburb_density() -> void:
	var gen: WorldGen = _gen(world.suburbs)
	var lots: int = 0
	var trees: int = 0
	for k: Vector2i in _keys():
		var d: Dictionary = gen.generate(k)
		lots += (d["buildings"] as Array).size()
		var placed: Dictionary = gen.scatter(d)
		for def: ScatterDef in placed:
			if def.tree and def.rule == ScatterDef.Rule.LOT:
				trees += ScatterField.pieces((placed[def] as Array)[0])
	var km2: float = float(_keys().size()) * pow(world.chunk_size / 1000.0, 2.0)
	assert_gte(float(lots) / km2, 150.0, "lots with houses per km² (%.0f)" % (float(lots) / km2))
	assert_gte(float(trees) / float(lots), 3.0, "trees a lot (%.1f)" % (float(trees) / float(lots)))


func test_forest_density() -> void:
	var gen := WorldGen.new(world, BiomeGen.layout(BiomeDef.get_def(&"forest"), city_layout), 3, 0.0, BiomeDef.get_def(&"forest"))
	var land: float = 0.0
	var trees: int = 0
	for k: Vector2i in _keys():
		var d: Dictionary = gen.generate(k)
		for b: StreetPlan.Block in d["blocks"]:
			land += b.area
		var placed: Dictionary = gen.scatter(d)
		for def: ScatterDef in placed:
			if def.tree:
				trees += ScatterField.pieces((placed[def] as Array)[0])
	var per_km2: float = float(trees) / (land / 1e6)
	assert_gte(per_km2, 8000.0, "trees per km² of woods (%.0f)" % per_km2)


func test_field_crushes_tips_and_drops() -> void:
	var field := ScatterField.new()
	add_child_autofree(field)
	var flat: ScatterDef = load("res://data/world/scatter/kerb_trash_bag.tres")
	var tips: ScatterDef = load("res://data/world/scatter/kerb_bench.tres")
	var roof: ScatterDef = load("res://data/world/scatter/roof_barrel.tres")
	for d: Array in [[flat, [0, 0, 0, 0, 1, 10, 0, 0, 0, 1]], [tips, [2, 0, 0, 0, 1]], [roof, [0, 30, 0, 0, 1]]]:
		field.add_chunk(Vector2i.ZERO, d[0], ScatterField.prepare(d[0], PackedFloat32Array(d[1] as Array)))
	assert_eq(field.crush(Vector3(0, 0, 0), 4.0), 2, "the bag and the bench, not the far bag or the roof")
	assert_eq(field.count(flat), Vector2i(2, 1), "the far bag is untouched and nothing is deleted")
	var bag: Transform3D = field.piece_transform(0, 0)
	assert_lt(bag.basis.y.length(), 0.3, "T0 is crushed flat")
	var bench: Transform3D = field.piece_transform(1, 0)
	assert_lt(bench.basis.y.y, 0.3, "T1 lies over")
	assert_gt(bench.basis.y.x, 0.9, "away from the crush")
	field.drop(AABB(Vector3(-2, 26, -2), Vector3(4, 4, 4)))
	var barrel: Transform3D = field.piece_transform(2, 0)
	assert_eq(barrel.origin.y, 0.0, "a roof piece falls with its cell")
	assert_eq(field.crushed_count, 3)


func test_trees_are_drawn_whole_near_and_as_cards_far() -> void:
	var field := ScatterField.new()
	add_child_autofree(field)
	var tree: ScatterDef = load("res://data/world/scatter/park_tree.tres")
	field.add_chunk(Vector2i.ZERO, tree, ScatterField.prepare(tree, PackedFloat32Array([70, 0, 0, 0, 1, 1, 0, 0, 0, 1, 90, 0, 0, 0, 1, 2, 0, 9, 0, 1])))
	assert_eq(field.slots.size(), 1, "one tile of far cards")
	var slot: ScatterField.Slot = field.slots[0]
	assert_eq(slot.groves.size(), 2, "its near trees by 64 m grove")
	assert_eq(slot.starts, PackedInt32Array([0, 2]))
	assert_lt(slot.mm.mesh.get_faces().size(), floori(slot.groves[0].multimesh.mesh.get_faces().size() / 50.0), "the cards, not the tree")
	# (A headless MultiMesh keeps no transforms: what it was given is checked.)
	for i: int in 4:
		assert_eq(ScatterField.grove_of(slot, i), floori(i / 2.0), "tree %d's grove" % i)
		assert_eq(floori(field.piece_transform(0, i).origin.x / ScatterField.GROVE), 1 - floori(i / 2.0), "and its trees stand in it")
	assert_eq(slot.groves[1].multimesh.instance_count, 2)
	field.crush(Vector3(1.0, 0.0, 0.0), 3.0)
	assert_eq(field.crushed_count, 1)
	assert_lt(field.piece_transform(0, 2).basis.y.y, 0.3, "the felled one lies")
	assert_gt(field.piece_transform(0, 0).basis.y.y, 0.9, "the others stand")


static func _hash(placed: Dictionary) -> int:
	var flat: Array = []
	var keys: Array = placed.keys()
	keys.sort_custom(func(a: ScatterDef, b: ScatterDef) -> bool: return String(a.id) < String(b.id))
	for d: ScatterDef in keys:
		flat.append_array([d.id, (placed[d] as Array)[0]])
	return hash(var_to_str(flat))
