extends GutTest
## BuildingGrid: generation, support (connectivity), damage and collision
## boxes. The test tower is 7 x 7 cells with columns every 3 cells (corners,
## edge midpoints, centre) and floors that span 2 cells.


func _arch(spacing: int = 3, span: int = 2) -> BuildingArchetype:
	var a := BuildingArchetype.new()
	a.floor_height = 4.0
	a.column_spacing = spacing
	a.max_span = span
	a.column_hp = 500.0
	a.wall_hp = 100.0
	a.slab_hp = 200.0
	return a


func _tower(ny: int = 3) -> BuildingGrid:
	return BuildingGrid.tower(_arch(), 5.0, 7, ny, 7, 1)


func _sorted(a: PackedInt32Array) -> Array:
	var out: Array = Array(a)
	out.sort()
	return out


func test_intact_tower_is_supported() -> void:
	var g: BuildingGrid = _tower()
	assert_eq(g.type_at(3, 0, 3), BuildingGrid.Cell.COLUMN)
	assert_eq(g.type_at(1, 0, 0), BuildingGrid.Cell.WALL)
	assert_eq(g.type_at(2, 0, 2), BuildingGrid.Cell.SLAB)
	assert_eq(g.unsupported().size(), 0)


func test_wall_removal_collapses_nothing() -> void:
	var g: BuildingGrid = _tower()
	for y: int in g.ny:
		g.kill(g.idx(1, y, 0))
	assert_eq(g.unsupported().size(), 0, "walls hold nothing up")


func test_column_removal_drops_cells_out_of_span() -> void:
	var g: BuildingGrid = _tower()
	g.kill(g.idx(3, 0, 3))
	var expected: Array = []
	for y: int in range(1, g.ny):
		for c: Vector2i in [Vector2i(3, 3), Vector2i(2, 2), Vector2i(4, 2), Vector2i(2, 4), Vector2i(4, 4)]:
			expected.append(g.idx(c.x, y, c.y))
	expected.sort()
	assert_eq(_sorted(g.unsupported()), expected, "the centre stack and the cells only it reached")


func test_ground_floor_removal_drops_everything_above() -> void:
	var g: BuildingGrid = _tower(6)
	for z: int in g.nz:
		for x: int in g.nx:
			g.kill(g.idx(x, 0, z))
	assert_eq(g.unsupported().size(), g.alive_count)


func test_setback_floors_stand_on_grounded_columns() -> void:
	var arch: BuildingArchetype = _arch(3, 3)
	arch.setbacks = [0.5, 0.8, 0.9]
	var g := BuildingGrid.tower(arch, 5.0, 7, 10, 7, 1)
	assert_eq(Array(BuildingGrid.steps(arch, 7, 10, 7)), [5, 8], "the third would leave no floor to stand on")
	assert_eq(g.type_at(0, 4, 0), BuildingGrid.Cell.COLUMN)
	assert_eq(g.type_at(0, 5, 0), BuildingGrid.Cell.EMPTY, "upper floors step in")
	assert_eq(g.type_at(1, 7, 3), BuildingGrid.Cell.WALL, "a wall round the smaller floors")
	assert_eq(g.type_at(1, 8, 3), BuildingGrid.Cell.EMPTY, "and in again")
	for y: int in 5:
		assert_eq(g.type_at(1, y, 1), BuildingGrid.Cell.COLUMN, "the first step's corner runs to the ground")
	for y: int in 8:
		assert_eq(g.type_at(2, y, 4), BuildingGrid.Cell.COLUMN, "the second's too")
	assert_eq(g.unsupported().size(), 0)


func test_generation_is_deterministic() -> void:
	var a := BuildingGrid.tower(_arch(), 5.0, 6, 8, 5, 42)
	var b := BuildingGrid.tower(_arch(), 5.0, 6, 8, 5, 42)
	var c := BuildingGrid.tower(_arch(), 5.0, 6, 8, 5, 43)
	assert_eq(a.type, b.type)
	assert_eq(a.hp, b.hp)
	assert_ne(a.hp, c.hp, "the seed jitters cell HP")


func test_elevated_deck_rests_on_pillars() -> void:
	var g := BuildingGrid.elevated(_arch(5, 3), 5.0, 21, 4, 2, 1)
	assert_eq(g.unsupported().size(), 0)
	g.kill(g.idx(10, 0, 1))
	var lost: PackedInt32Array = g.unsupported()
	assert_gt(lost.size(), 0, "a lost pillar drops the deck between its neighbours")
	for i: int in lost:
		var c: Vector3i = g.coords(i)
		assert_true(c.x > 5 and c.x < 15, "only near the lost pillar: %s" % c)


func test_point_damage_hits_the_cell_then_its_nearest_live_neighbour() -> void:
	var g: BuildingGrid = _tower()
	var i: int = g.idx(2, 0, 0)
	assert_eq(Array(g.damage(g.center(i), 0.0, 1.0e5)), [i])
	var again: PackedInt32Array = g.damage(g.center(i), 0.0, 1.0e5)
	assert_eq(again.size(), 1)
	assert_ne(again[0], i)


func test_a_big_blast_tears_its_rim_loose() -> void:
	var whole: BuildingGrid = _tower()
	var g: BuildingGrid = _tower()
	var at: Vector3 = g.center(g.idx(3, 1, 3))
	var gone: PackedInt32Array = whole.damage(at, 14.0, 1.0e5)
	var killed: PackedInt32Array = g.damage(at, 14.0, 1.0e5, 5.0)
	assert_gt(killed.size(), 0)
	assert_eq(killed.size() + g.torn.size(), gone.size(), "the same cells give way")
	for i: int in g.torn:
		assert_true(g.is_alive(i), "still there for the caller to drop")


func test_area_damage_falls_off() -> void:
	var g: BuildingGrid = _tower()
	var c: int = g.idx(3, 1, 3)
	var e: int = g.idx(3, 1, 1)
	var far: int = g.idx(0, 1, 0)
	var hp_c: float = g.hp[c]
	var hp_e: float = g.hp[e]
	var hp_far: float = g.hp[far]
	g.damage(g.center(c), 9.0, 50.0)
	assert_almost_eq(hp_c - g.hp[c], 50.0, 0.01, "full damage at the centre")
	assert_almost_eq(hp_e - g.hp[e], 50.0 * (1.0 - 0.75 * 7.5 / 9.0), 0.01, "less two cells out")
	assert_eq(g.hp[far], hp_far, "untouched outside the radius")


func test_boxes_cover_exactly_the_live_cells() -> void:
	var g: BuildingGrid = _tower()
	assert_eq(g.boxes().size(), 1, "an intact box-shaped tower is one box")
	g.kill(g.idx(2, 1, 0))
	g.kill(g.idx(3, 2, 3))
	g.kill(g.idx(0, 0, 6))
	var vol: float = 0.0
	var list: Array[AABB] = g.boxes()
	for b: AABB in list:
		vol += b.get_volume()
	assert_almost_eq(vol, float(g.alive_count) * g.cell.x * g.cell.y * g.cell.z, 0.01)
	for i: int in g.size():
		if g.is_alive(i):
			assert_true(list.any(func(b: AABB) -> bool: return b.has_point(g.center(i))), "cell %d covered" % i)


## Spec v2 13.1 damage stages: intact, cracked, exposed rebar, then gone.
func test_damage_stages() -> void:
	var g: BuildingGrid = _tower()
	var i: int = g.idx(3, 2, 3)
	var p: Vector3 = g.center(i)
	assert_eq(g.stage(i, 0.66, 0.33), 0)
	g.damage(p, 0.0, g.max_hp[i] * 0.4)
	assert_true(g.hurt.has(i))
	assert_eq(g.stage(i, 0.66, 0.33), 1, "cracked")
	g.damage(p, 0.0, g.max_hp[i] * 0.4)
	assert_eq(g.stage(i, 0.66, 0.33), 2, "exposed rebar")
	var killed: PackedInt32Array = g.damage(p, 0.0, g.max_hp[i])
	assert_true(killed.has(i))
	assert_false(g.hurt.has(i), "a destroyed cell is not listed as hurt")


## Spec v2 13.2: the baked fracture patterns are what the baker makes, and
## every shard lies inside the unit box.
func test_fracture_patterns_are_baked_and_in_the_box() -> void:
	var baked: FracturePatterns = (load("res://data/city/city_layout.tres") as CityLayout).fracture
	var fresh: FracturePatterns = FracturePatterns.generate(baked.patterns.size(), 9, 1)
	assert_eq(fresh.patterns, baked.patterns, "re-run tools/gen_fracture.gd after changing the baker")
	assert_gte(baked.patterns.size(), 4)
	for p: int in baked.patterns.size():
		assert_gte(baked.shard_count(p), 4)
		for s: int in baked.shard_count(p):
			var lo: Vector3 = baked.center(p, s) - baked.half_size(p, s)
			var hi: Vector3 = baked.center(p, s) + baked.half_size(p, s)
			assert_true(lo.x >= -0.5001 and lo.y >= -0.5001 and lo.z >= -0.5001 and hi.x <= 0.5001 and hi.y <= 0.5001 and hi.z <= 0.5001,
				"pattern %d shard %d inside the box" % [p, s])
