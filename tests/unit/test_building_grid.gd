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
	arch.setback_at = 0.5
	var g := BuildingGrid.tower(arch, 5.0, 7, 10, 7, 1)
	assert_eq(g.type_at(0, 4, 0), BuildingGrid.Cell.COLUMN)
	assert_eq(g.type_at(0, 5, 0), BuildingGrid.Cell.EMPTY, "upper floors step in")
	assert_eq(g.type_at(1, 2, 1), BuildingGrid.Cell.COLUMN, "the setback corner runs to the ground")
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
