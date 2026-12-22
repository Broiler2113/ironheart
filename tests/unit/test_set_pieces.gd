extends GutTest
## Spec v2.3 6.3 / 6.5 set pieces: runtime Voronoi cells fill their box, a
## span torn from its deck hinges at the tear, big ground blasts leave
## craters.

const LAYOUT: String = "res://data/city/city_layout.tres"


func test_voronoi_cells_fill_the_box() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var half := Vector3(10.0, 6.0, 8.0)
	var seeds := PackedVector3Array()
	for k: int in 60:
		seeds.append(Vector3(rng.randf_range(-half.x, half.x), rng.randf_range(-half.y, half.y), rng.randf_range(-half.z, half.z)))
	var vol: float = 0.0
	var n: int = 0
	for k: int in seeds.size():
		var cut: Array = VoronoiShatter.cell(half, seeds, k)
		if cut.is_empty():
			continue
		n += 1
		var pts: PackedVector3Array = cut[0]
		for p: Vector3 in pts:
			assert_true(absf(p.x) <= half.x + 0.01 and absf(p.y) <= half.y + 0.01 and absf(p.z) <= half.z + 0.01, "inside the box")
		vol += VoronoiShatter.volume(pts, cut[1] as Array)
	var box: float = 8.0 * half.x * half.y * half.z
	assert_gt(n, 55, "nearly every seed makes a cell")
	assert_almost_eq(vol, box, box * 0.01, "the cells fill the box, no overlap (within 1%)")


func test_a_cell_mesh_is_closed_and_faces_out() -> void:
	var seeds := PackedVector3Array([Vector3(-1.0, 0.0, 0.0), Vector3(1.0, 0.0, 0.0)])
	var cut: Array = VoronoiShatter.cell(Vector3(2.0, 1.0, 1.0), seeds, 0)
	var m: ArrayMesh = VoronoiShatter.mesh(cut[0] as PackedVector3Array, cut[1] as Array)
	assert_eq((cut[1] as Array).size(), 6, "half the box: six faces")
	var c: Vector3 = m.get_meta(&"centroid")
	assert_true(c.is_equal_approx(Vector3(-1.0, 0.0, 0.0)), "centred on its centroid")
	var a: Array = m.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	assert_eq(v.size(), 36, "two triangles a face")
	for t: int in range(0, v.size(), 3):
		var n: Vector3 = (v[t + 2] - v[t]).cross(v[t + 1] - v[t])  # clockwise front faces
		var mid: Vector3 = (v[t] + v[t + 1] + v[t + 2]) / 3.0
		assert_gt(n.dot(mid), 0.0, "the triangle at %d faces out" % t)


func test_a_span_torn_from_the_deck_hinges_at_the_tear() -> void:
	var g := BuildingGrid.new()
	g._alloc(6, 2, 1, Vector3(4.0, 3.5, 4.0), 3)
	for x: int in 6:
		var i: int = g.idx(x, 1, 0)
		g.type[i] = BuildingGrid.Cell.SLAB
		g.hp[i] = 100.0
		g.max_hp[i] = 100.0
		g.alive[i] = 1
	g.type[g.idx(0, 0, 0)] = BuildingGrid.Cell.COLUMN
	g.alive[g.idx(0, 0, 0)] = 1
	g.alive_count = 7
	var span := PackedInt32Array([g.idx(4, 1, 0), g.idx(5, 1, 0)])
	for i: int in span:
		g.kill(i)
	var t: Dictionary = StressGraph.topple(g, span)
	assert_false(t.is_empty(), "held at the tear")
	assert_almost_eq((t["hinge"] as Vector3).x, 4.0, 0.001, "the hinge is the tear")
	assert_almost_eq((t["hinge"] as Vector3).y, 3.5, 0.001, "at deck level")
	assert_true((t["dir"] as Vector3).is_equal_approx(Vector3.RIGHT), "the free end drops")


func test_a_big_ground_blast_leaves_a_crater() -> void:
	var pool := DebrisPool.new()
	add_child_autofree(pool)
	pool.setup(8, load(LAYOUT) as CityLayout)
	await get_tree().physics_frame
	var reg: DebrisRegistry = pool.registry
	Events.explosion.emit(Vector3(0.0, 1.0, 0.0), 6.0, pool.cfg.crater_damage * 0.5)
	assert_eq(pool.craters, 0, "a small blast: no crater")
	Events.explosion.emit(Vector3(0.0, 1.0, 0.0), 10.0, pool.cfg.crater_damage)
	assert_eq(pool.craters, 1)
	assert_eq(reg.created, pool.cfg.crater_pieces, "a rim of rubble records")
	assert_eq(reg.created, reg.active + reg.frozen + reg.baked)
	Events.explosion.emit(Vector3(0.0, 40.0, 0.0), 10.0, pool.cfg.crater_damage * 4.0)
	assert_eq(pool.craters, 1, "an airburst leaves none")
