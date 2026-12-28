extends GutTest
## Spec v2.3 5.10: nothing is deleted (counts and a lint), bake
## conservation, wake order and limits, packing round trips, stain maps,
## memory per record.

const LAYOUT: String = "res://data/city/city_layout.tres"


func _fill(reg: DebrisRegistry, n: int, seed_i: int) -> float:
	var r := RandomNumberGenerator.new()
	r.seed = seed_i
	var volume: float = 0.0
	for i: int in n:
		var size := Vector3(r.randf_range(0.4, 3.0), r.randf_range(0.4, 2.0), r.randf_range(0.4, 3.0))
		var rot := Basis.from_euler(Vector3(r.randf() * TAU, r.randf() * TAU, r.randf() * TAU))
		reg.put_new(Transform3D(rot * Basis.from_scale(size), Vector3(r.randf_range(-90.0, 90.0), size.y * 0.5, r.randf_range(-90.0, 90.0))), Color(r.randf(), r.randf(), r.randf()))
		volume += size.x * size.y * size.z
	return volume


func _volume(reg: DebrisRegistry) -> float:
	var v: float = 0.0
	for c: DebrisRegistry.Cell in reg.cells.values():
		for a: PackedFloat32Array in c.arrays():
			for i: int in DebrisRegistry.count(a):
				v += absf(DebrisRegistry.record_xf(a, i).basis.determinant())
	return v


func test_records_conserve_count_and_volume() -> void:
	var reg := DebrisRegistry.new()
	var volume: float = _fill(reg, 500, 3)
	assert_eq(reg.created, 500)
	assert_eq(reg.created, reg.active + reg.frozen + reg.baked, "every piece is accounted for")
	assert_gt(reg.frozen, 0)
	assert_gt(reg.baked, 0)
	assert_almost_eq(_volume(reg), volume, volume * 0.01, "baking keeps the volume within 1%")


func test_take_wakes_the_largest_first_within_the_radius() -> void:
	var reg := DebrisRegistry.new()
	for i: int in 5:
		var s: float = 0.5 + float(i) * 0.5
		reg.put_new(Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3(float(i), s * 0.5, 0.0)), Color.WHITE)
	reg.put_new(Transform3D(Basis.from_scale(Vector3.ONE * 4.0), Vector3(60.0, 2.0, 0.0)), Color.WHITE)
	var got: Array[Dictionary] = reg.take(Vector3.ZERO, 10.0, 3)
	assert_eq(got.size(), 3)
	var sizes: Array[float] = []
	for g: Dictionary in got:
		sizes.append(DebrisRegistry.size_of((g["xf"] as Transform3D).basis))
	assert_eq(sizes, [2.5, 2.0, 1.5] as Array[float], "largest first, the far one left")
	assert_eq(reg.active, 3)
	assert_eq(reg.created, reg.active + reg.frozen + reg.baked)
	var small: Array[Dictionary] = reg.take(Vector3.ZERO, 10.0, 10, true)
	assert_eq(small.size(), 2, "only pieces under `big` when small_only")


func test_heightfield_raises_under_pieces_and_ramps() -> void:
	var reg := DebrisRegistry.new()
	reg.put_new(Transform3D(Basis.from_scale(Vector3(1.0, 1.2, 1.0)), Vector3(16.0, 0.6, 16.0)), Color.WHITE)
	var c: DebrisRegistry.Cell = reg.cells[Vector2i(0, 0)]
	var h: PackedFloat32Array = reg.heights(c)
	assert_eq(h.size(), DebrisRegistry.HF * DebrisRegistry.HF)
	assert_almost_eq(h[16 * DebrisRegistry.HF + 16], 1.2, 0.01, "the piece's top")
	assert_almost_eq(reg.depth_at(Vector3(16.0, 0.0, 16.0)), 1.2, 0.01)
	assert_almost_eq(h[16 * DebrisRegistry.HF + 17], 0.2, 0.01, "a 45 degree ramp beside it")
	assert_eq(h[0], 0.0, "flat away from it")


func test_packing_round_trips_byte_for_byte() -> void:
	var reg := DebrisRegistry.new()
	_fill(reg, 300, 9)
	var area := Rect2(-100.0, -100.0, 200.0, 200.0)
	var before: int = reg.hash_area(area)
	var counts := Vector2i(reg.frozen, reg.baked)
	var raw: int = reg.bytes()
	for k: Vector2i in reg.cells.keys():
		reg.pack(k)
	assert_lte(reg.bytes(), int(raw * 1.02), "packed through PackedByteArray.compress (random poses barely shrink)")
	assert_eq(reg.hash_area(area), before, "packed hash matches")
	for k: Vector2i in reg.cells.keys():
		reg.unpack(k)
	assert_eq(reg.hash_area(area), before, "unpacked exactly as left")
	assert_eq(Vector2i(reg.frozen, reg.baked), counts)


func test_a_million_and_a_half_records_fit_the_memory_budget() -> void:
	var per_record: int = DebrisRegistry.STRIDE * 4
	assert_eq(per_record, 64)
	var budget: PerfBudgets = PerfBudgets.get_budgets()
	assert_lt(per_record * budget.debris_records, budget.ram_mb * 1024 * 102, "1.5 M records take under a tenth of the RAM budget")


func test_wake_respects_free_bodies_and_the_frame_limit() -> void:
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
	pool.setup(8, load(LAYOUT) as CityLayout)
	await get_tree().physics_frame
	for i: int in 30:
		pool.registry.put_new(Transform3D(Basis.from_scale(Vector3.ONE), Vector3(float(i % 6), 0.5, floorf(float(i) / 6.0))), Color.GRAY)
	pool.flush()
	assert_eq(pool.wake(Vector3(3.0, 0.0, 3.0), 20.0, 10.0, 100), 8, "no more than the free bodies")
	assert_eq(pool.active_count(), 8)
	assert_eq(pool.wake(Vector3(3.0, 0.0, 3.0), 20.0, 10.0, 100), 0, "none left this frame")
	var reg: DebrisRegistry = pool.registry
	assert_eq(reg.created, reg.active + reg.frozen + reg.baked)
	for f: int in 400:
		await get_tree().physics_frame
		if pool.active_count() == 0:
			break
	assert_eq(pool.active_count(), 0, "everything re-settles")
	assert_eq(reg.records(), 30, "and is back on the map")


func test_a_piece_under_the_world_is_put_back_on_it() -> void:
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
	pool.setup(4, load(LAYOUT) as CityLayout)
	await get_tree().physics_frame
	pool.spawn(Vector3(10.0, -60.0, 5.0), Vector3.ONE, Vector3.ZERO)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_eq(pool.recovered, 1)
	for f: int in 300:
		await get_tree().physics_frame
		if pool.active_count() == 0:
			break
	assert_eq(pool.registry.records(), 1, "kept, not deleted")
	var c: DebrisRegistry.Cell = pool.registry.cells.values()[0]
	assert_almost_eq(DebrisRegistry.record_xf(c.lot(0).small, 0).origin.y, 0.5, 0.3, "on the ground")


func test_stain_maps_round_trip_and_halve_over_budget() -> void:
	var layer := StainLayer.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	layer.quad = quad
	add_child_autofree(layer)
	var tex := ImageTexture.create_from_image(Image.create_empty(16, 16, false, Image.FORMAT_RGBA8))
	layer.paint(Vector3(40.0, 0.0, 40.0), Vector2(6.0, 6.0), tex, Color(0.4, 0.0, 0.0, 0.9))
	layer.paint(Vector3(250.0, 0.0, 40.0), Vector2(20.0, 20.0), tex, Color(0.1, 0.1, 0.1, 0.8))  # crosses into the next tile
	assert_eq(layer.tile_count(), 2)
	var h: int = layer.hash_tile(Vector2i(0, 0))
	assert_ne(h, 0)
	layer.stream_out(Vector2i(0, 0))
	assert_eq(layer.hash_tile(Vector2i(0, 0)), h, "packed, same stains")
	layer.stream_in(Vector2i(0, 0))
	assert_eq(layer.hash_tile(Vector2i(0, 0)), h, "back exactly as left")
	layer.flush()
	layer.budget_bytes = 512 * 512 * 4 + 256 * 256 * 4
	layer.paint(Vector3(10.0, 0.0, 600.0), Vector2(4.0, 4.0), tex, Color.BLACK)
	assert_eq(layer.tile_count(), 3, "over budget a tile shrinks, none is dropped")
	assert_lte(layer.bytes(), layer.budget_bytes)


## Spec 5.10's lint: debris, rubble and stain code frees nodes only in the
## functions that rebuild what is drawn (the records stay), and mechs and
## monsters never free themselves (wrecks and corpses stay).
func test_no_persistent_object_is_freed_outside_its_lifecycle() -> void:
	var allowed: Dictionary = {
		"res://scripts/city/debris_pool.gd": ["_build_cell", "_build_block", "_clear_cell", "_snap"],
		"res://scripts/city/debris_registry.gd": [],
		"res://scripts/vfx/stain_layer.gd": ["stream_out", "clear"],
		"res://scripts/mech/mech.gd": ["set_controller", "debug_capture_setup"],  # the controller, not the mech
		"res://scripts/monster/monster.gd": [],
	}
	var free_re := RegEx.create_from_string("(queue_free\\(\\)|\\.free\\(\\))")
	var func_re := RegEx.create_from_string("^(static )?func (\\w+)")
	for path: String in allowed:
		var text: String = FileAccess.get_file_as_string(path)
		var current: String = ""
		var n: int = 0
		for line: String in text.split("\n"):
			n += 1
			var m: RegExMatch = func_re.search(line)
			if m:
				current = m.get_string(2)
			if free_re.search(line) and not line.strip_edges().begins_with("#"):
				assert_true((allowed[path] as Array).has(current), "%s:%d frees in %s()" % [path, n, current])
