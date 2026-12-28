extends GutTest
## Spec v2.3 6.8: load paths with known results, progressive collapse in
## order, buckling and fire, toppling, fracture levels that keep their
## volume, rebar, glass cascades, determinism.


## A one-deep frame nx wide and ny tall: columns at `cols`, slabs elsewhere.
func _frame(nx: int, ny: int, cols: Array[int], span: int = 3) -> BuildingGrid:
	var g := BuildingGrid.new()
	g._alloc(nx, ny, 1, Vector3(4.0, 3.5, 4.0), span)
	for y: int in ny:
		for x: int in nx:
			var i: int = g.idx(x, y, 0)
			g.type[i] = BuildingGrid.Cell.COLUMN if x in cols else BuildingGrid.Cell.SLAB
			g.hp[i] = 100.0
			g.max_hp[i] = 100.0
			g.alive[i] = 1
	g.alive_count = nx * ny
	return g


func _mat(safety: float, ductility: float = 0.0, buckle: float = 0.0) -> MaterialDef:
	var m := MaterialDef.new()
	m.density = 2400.0
	m.fill = 0.2
	m.safety_factor = safety
	m.ductility = ductility
	m.buckle_time = buckle
	return m


func test_loads_follow_the_columns_and_split_evenly() -> void:
	var g: BuildingGrid = _frame(5, 2, [0, 2, 4])
	var s: StressGraph = StressGraph.build(g, _mat(1.5), _mat(1.5))
	var m: float = s.mass[0]
	# Upper floor: each slab splits between its two columns.
	assert_almost_eq(s.carried[g.idx(0, 1, 0)], 1.5 * m, 0.01)
	assert_almost_eq(s.carried[g.idx(2, 1, 0)], 2.0 * m, 0.01)
	# Ground columns add their own weight; ground slabs rest on the ground.
	assert_almost_eq(s.carried[g.idx(0, 0, 0)], 2.5 * m, 0.01)
	assert_almost_eq(s.carried[g.idx(2, 0, 0)], 3.0 * m, 0.01)
	assert_almost_eq(s.carried[g.idx(4, 0, 0)], 2.5 * m, 0.01)
	var total: float = 0.0
	for x: int in 5:
		total += s.carried[g.idx(x, 0, 0)]
	assert_almost_eq(total, 10.0 * m, 0.01, "every kilogram reaches the ground")


func test_losing_a_column_moves_its_load_to_the_neighbours() -> void:
	var g: BuildingGrid = _frame(5, 2, [0, 2, 4])
	var s: StressGraph = StressGraph.build(g, _mat(1.8), _mat(1.8))
	var m: float = s.mass[0]
	g.kill(g.idx(2, 0, 0))
	s.solve()
	assert_almost_eq(s.carried[g.idx(0, 0, 0)], 3.5 * m, 0.01)
	assert_almost_eq(s.carried[g.idx(4, 0, 0)], 3.5 * m, 0.01)
	assert_eq(s.grounded[g.idx(2, 1, 0)], 0, "the column above it hangs on the floor")
	assert_almost_eq(s.carried[g.idx(0, 1, 0)], 2.5 * m, 0.01, "the floor above bridges the gap: its columns take the middle")
	assert_eq(s.failures(0.0, 10).size(), 0, "1.67 times the design load holds at a safety factor of 1.8")


func test_overload_fails_progressively_in_order() -> void:
	var runs: Array = []
	for k: int in 2:
		var g: BuildingGrid = _frame(5, 2, [0, 2, 4])
		var s: StressGraph = StressGraph.build(g, _mat(1.3), _mat(1.3))
		g.kill(g.idx(2, 0, 0))
		runs.append(Array(s.failures(0.0, 10)))
		# Bridging the gap puts 1.67 times their design load on the upper
		# columns (1.4 on the ground ones): they go first, the left one on
		# the tie (lowest index), then its load breaks the right one.
		assert_eq(runs[k], [g.idx(0, 1, 0), g.idx(4, 1, 0)], "the most overloaded column goes first, then the one its load moved to")
	assert_eq(runs[0], runs[1], "the same failures in the same order every time")


func test_beam_loss_cuts_the_load_path() -> void:
	var g: BuildingGrid = _frame(7, 2, [0, 6])
	var s: StressGraph = StressGraph.build(g, _mat(1.5), _mat(1.5))
	var m: float = s.mass[0]
	assert_almost_eq(s.carried[g.idx(6, 1, 0)], 3.5 * m, 0.01, "the middle slab splits")
	g.kill(g.idx(1, 1, 0))
	s.solve()
	assert_true(Array(g.unsupported()).has(g.idx(2, 1, 0)), "past the gap the slab is out of the far column's reach")
	assert_eq(Array(s.unsupported()), Array(g.unsupported()), "the solve finds the same unsupported cells as the grid's pass")
	assert_almost_eq(s.carried[g.idx(6, 1, 0)], 4.0 * m, 0.01, "the far column takes all it still reaches (x 3 to 6)")
	assert_almost_eq(s.carried[g.idx(0, 1, 0)], m, 0.01, "the near column carries itself")


func test_steel_buckles_before_it_fails() -> void:
	var g: BuildingGrid = _frame(5, 2, [0, 2, 4])
	var s: StressGraph = StressGraph.build(g, _mat(1.3, 0.5, 2.0), _mat(1.3))
	g.kill(g.idx(2, 0, 0))
	assert_eq(s.failures(1.0, 10).size(), 0, "1.08 to 1.28 times capacity: within the ductility")
	assert_eq(Array(s.buckled()), [g.idx(0, 0, 0), g.idx(4, 0, 0), g.idx(0, 1, 0), g.idx(4, 1, 0)], "the columns round the gap bend")
	var gone: PackedInt32Array = s.failures(1.5, 10)
	assert_true(gone.size() >= 1 and gone[0] == g.idx(0, 1, 0), "after buckle_time the worst one fails")


func test_fire_weakens_steel_into_a_late_collapse() -> void:
	var g: BuildingGrid = _frame(5, 2, [0, 2, 4])
	var steel: MaterialDef = _mat(1.5)
	steel.fire = MaterialDef.Burn.WEAKENS
	steel.fire_weaken_rate = 0.1
	steel.fire_loss_max = 0.6
	var s: StressGraph = StressGraph.build(g, steel, steel)
	var col: int = g.idx(2, 0, 0)
	for t: int in 3:
		s.warm(col, 1.0)
	assert_eq(s.failures(0.0, 10).size(), 0, "30% weaker still holds (0.67 / 0.7)")
	s.warm(col, 1.0)
	assert_eq(Array(s.failures(0.0, 1)), [col], "40% weaker fails")
	for t: int in 20:
		s.warm(g.idx(0, 0, 0), 1.0)
	assert_almost_eq(s.heat[g.idx(0, 0, 0)], 0.6, 0.001, "never past fire_loss_max")


func test_asymmetric_support_topples_about_the_far_edge() -> void:
	var g: BuildingGrid = _frame(4, 3, [0, 3])
	var band := PackedInt32Array()
	for x: int in 4:
		band.append(g.idx(x, 2, 0))
		g.kill(g.idx(x, 2, 0))
	g.kill(g.idx(2, 1, 0))
	g.kill(g.idx(3, 1, 0))
	var t: Dictionary = StressGraph.topple(g, band)
	assert_false(t.is_empty(), "held on one side")
	assert_almost_eq((t["hinge"] as Vector3).x, 0.0, 0.001, "the hinge is the support's far edge")
	assert_almost_eq((t["hinge"] as Vector3).y, 7.0, 0.001, "on the band's base")
	assert_true((t["axis"] as Vector3).is_equal_approx(Vector3(0.0, 0.0, -1.0)), "the top tips towards +x")
	g.alive[g.idx(2, 1, 0)] = 1
	g.alive[g.idx(3, 1, 0)] = 1
	assert_true(StressGraph.topple(g, band).is_empty(), "fully seated: it drops straight")
	for x: int in 4:
		g.kill(g.idx(x, 1, 0))
	assert_true(StressGraph.topple(g, band).is_empty(), "nothing under it: it drops straight")


func test_fracture_levels_keep_their_volume() -> void:
	var f: FracturePatterns = load("res://data/city/fracture_patterns.tres")
	var box := Vector3(6.0, 3.0, 5.0)
	for pat: int in f.patterns.size():
		var vol: float = 0.0
		var l2: float = 0.0
		for a: AABB in f.split(pat, box):
			vol += a.size.x * a.size.y * a.size.z
			for b: AABB in f.split((pat + 1) % f.patterns.size(), a.size):
				l2 += b.size.x * b.size.y * b.size.z
		assert_almost_eq(vol, 90.0, 0.9, "L0 to L1 keeps the volume (pattern %d)" % pat)
		assert_almost_eq(l2, 90.0, 0.9, "L1 to L2 too")


# --- debris fracture and rebar (DebrisPool) -----------------------------------

const LAYOUT: String = "res://data/city/city_layout.tres"


func _pool(cap: int) -> DebrisPool:
	var ground := StaticBody3D.new()
	ground.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 2.0, 400.0)
	cs.shape = box
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	add_child_autofree(ground)
	var pool := DebrisPool.new()
	add_child_autofree(pool)
	pool.setup(cap, load(LAYOUT) as CityLayout)
	return pool


## Every piece's volume: records, bodies in flight, queued spawns.
func _volume(pool: DebrisPool) -> float:
	var v: float = 0.0
	for c: DebrisRegistry.Cell in pool.registry.cells.values():
		for a: PackedFloat32Array in c.arrays():
			for i: int in DebrisRegistry.count(a):
				var b: Basis = DebrisRegistry.record_xf(a, i).basis
				v += b.x.length() * b.y.length() * b.z.length()
	for i: int in pool._order:
		var s: Vector3 = (pool._bodies[i].get_child(1) as MeshInstance3D).scale
		v += s.x * s.y * s.z
	for q: Dictionary in pool._queue:
		var s: Vector3 = q["size"]
		v += s.x * s.y * s.z
	return v


func _drop(pool: DebrisPool, size: Vector3, height: float) -> Dictionary:
	await get_tree().physics_frame
	pool.spawn(Vector3(0.0, height, 0.0), size, Vector3(0.0, -20.0, 0.0))
	var reg: DebrisRegistry = pool.registry
	var kept: bool = true
	var top: float = 0.0
	var frames: int = 0
	for f: int in 900:
		await get_tree().physics_frame
		frames = f
		for i: int in pool._order:
			top = maxf(top, pool._bodies[i].linear_velocity.length())
		kept = kept and reg.created == reg.active + reg.frozen + reg.baked
		if f > 30 and pool.active_count() == 0 and pool.queued_count() == 0:
			break
	gut.p("drop: top speed %.1f m/s, %d frames, fractured %d, made %d (dt %.4f)" % [top, frames, pool.fractured, reg.created, get_physics_process_delta_time()])
	return {"kept": kept, "volume": _volume(pool)}


func test_a_hard_landing_breaks_an_l0_block_into_l1_pieces() -> void:
	var pool: DebrisPool = _pool(40)
	var r: Dictionary = await _drop(pool, Vector3(5.0, 4.0, 5.0), 40.0)
	assert_gt(pool.fractured, 0, "it broke")
	assert_gt(pool.registry.created, 4, "into several pieces")
	assert_true(r["kept"] as bool, "created == active + frozen + baked every frame")
	assert_almost_eq(r["volume"] as float, 100.0, 1.0, "the pieces keep the block's volume within 1%")


func test_an_l1_piece_breaks_into_pebbles_on_the_ground() -> void:
	# The break itself (a landing's angle decides whether one impact breaks
	# it: the L0 test covers impacts).
	var pool: DebrisPool = _pool(8)
	await get_tree().physics_frame
	var i: int = pool.spawn(Vector3(0.0, 3.0, 0.0), Vector3(1.9, 1.5, 1.9), Vector3.ZERO)
	await get_tree().physics_frame
	pool.fracture(i)
	var reg: DebrisRegistry = pool.registry
	assert_eq(pool.fractured, 1)
	assert_eq(pool.active_count(), 0, "no bodies")
	assert_gt(reg.baked, 3, "pebbles: records")
	assert_eq(reg.created, reg.active + reg.frozen + reg.baked, "the piece is replaced by its pebbles")
	assert_almost_eq(_volume(pool), 1.9 * 1.5 * 1.9, 0.06, "within 1%")


func test_a_slow_landing_breaks_nothing() -> void:
	var pool: DebrisPool = _pool(8)
	await get_tree().physics_frame
	pool.spawn(Vector3(0.0, 3.0, 0.0), Vector3(5.0, 4.0, 5.0), Vector3.ZERO)
	for f: int in 120:
		await get_tree().physics_frame
	assert_eq(pool.fractured, 0, "a 3 m drop stays whole")


func test_a_shower_of_chunks_hurts_like_one() -> void:
	var pool: DebrisPool = _pool(8)
	var unit: Node = autofree(Node.new())
	assert_true(pool.may_hurt(unit))
	assert_false(pool.may_hurt(unit), "the next chunk of the same shower")
	assert_true(pool.may_hurt(autofree(Node.new()) as Node), "someone else in it")
	for f: int in ceili(pool.layout.debris_damage_every * Engine.physics_ticks_per_second) + 1:
		await get_tree().physics_frame
	assert_true(pool.may_hurt(unit), "a while later")


func test_rubble_falls_with_the_floor_it_lay_on() -> void:
	var pool: DebrisPool = _pool(8)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = Layers.BUILDINGS
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20.0, 1.0, 20.0)
	cs.shape = box
	floor_body.add_child(cs)
	add_child(floor_body)
	floor_body.position = Vector3(0.0, 30.0, 0.0)
	await get_tree().physics_frame
	pool.spawn(Vector3(0.0, 32.0, 0.0), Vector3(1.9, 1.9, 1.9), Vector3.ZERO)
	pool.spawn(Vector3(6.0, 32.0, 0.0), Vector3.ONE, Vector3.ZERO)
	for f: int in 300:
		await get_tree().physics_frame
		if pool.active_count() == 0:
			break
	pool.flush()
	pool._lay(Transform3D(Basis.IDENTITY, Vector3(0.0, 40.0, 0.0)), Color.GRAY)  # a small one on the big one
	pool.flush()
	assert_eq(pool.registry.records(), 3)
	assert_gt(_lowest(pool), 30.0, "all of it lies on the floor")
	assert_eq(pool.depth_at(Vector3(6.0, 0.0, 0.0)), 0.0, "and makes no hill in the street below")
	floor_body.free()
	pool.undermine(Vector3.ZERO, 15.0)
	for f: int in 600:
		await get_tree().physics_frame
		if f > 60 and pool.active_count() == 0:
			break
	pool.flush()
	assert_almost_eq(_volume(pool), 1.9 * 1.9 * 1.9 + 2.0, 0.2, "nothing got lost (the block breaks when it lands)")
	assert_eq(pool.registry.created, pool.registry.frozen + pool.registry.baked)
	assert_lt(_highest(pool), 6.0, "nothing hangs in the air, not even what lay on another piece")
	var deepest: float = 0.0
	for i: int in 41 * 41:
		deepest = maxf(deepest, pool.depth_at(Vector3(float(i % 41) - 20.0, 0.0, floorf(i / 41.0) - 20.0)))
	assert_gt(deepest, 0.5, "on the ground it is rubble to climb")


func _lowest(pool: DebrisPool) -> float:
	return _heights_of(pool).min()


func _highest(pool: DebrisPool) -> float:
	return _heights_of(pool).max()


func _heights_of(pool: DebrisPool) -> Array:
	var out: Array = []
	for c: DebrisRegistry.Cell in pool.registry.cells.values():
		for a: PackedFloat32Array in c.arrays():
			for i: int in DebrisRegistry.count(a):
				out.append(DebrisRegistry.record_xf(a, i).origin.y)
	return out


func test_a_chunk_hangs_from_rebar_then_snaps() -> void:
	var pool: DebrisPool = _pool(8)
	await get_tree().physics_frame
	var anchor := Vector3(0.0, 20.0, 0.0)
	var i: int = pool.spawn(anchor + Vector3(0.0, -1.6, 0.0), Vector3(2.0, 2.0, 2.0), Vector3(3.0, 0.0, 0.0))
	pool.hang(i, anchor, 1.0)
	var b: RigidBody3D = pool._bodies[i]
	var far: float = 0.0
	for f: int in 50:
		await get_tree().physics_frame
		far = maxf(far, b.global_position.distance_to(anchor))
	assert_lt(far, 1.9, "it swings on the bars, never farther than it hung")
	assert_eq(pool.hanging_count(), 1)
	assert_eq(pool._rebar.multimesh.instance_count, 3, "three bars drawn")
	for f: int in 20:
		await get_tree().physics_frame
	assert_eq(pool.hanging_count(), 0, "snapped after its hold")
	assert_eq(pool.rebar_snaps, 1)
	var y: float = b.global_position.y
	for f: int in 20:
		await get_tree().physics_frame
	assert_lt(b.global_position.y, y - 1.0, "then it falls")
