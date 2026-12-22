extends GutTest
## The streamed city (spec v2 M12): WorldGen is deterministic per chunk
## whatever the order or thread, zones sit where the layout puts them and
## the avenues stay open; ChunkStreamer moves a chunk through its rings and
## puts a damaged building back as it was; origin shifts move everything
## kept as data.

const WORLD := "res://data/world/world_layout.tres"
const CITY := "res://data/city/city_layout.tres"

var world: WorldLayout
var city_layout: CityLayout


func before_each() -> void:
	world = load(WORLD) as WorldLayout
	city_layout = load(CITY) as CityLayout


func after_each() -> void:
	WorldOrigin.reset()


func _hashes(gen: WorldGen, keys: Array[Vector2i]) -> Dictionary:
	var out: Dictionary = {}
	for k: Vector2i in keys:
		out[k] = WorldGen.chunk_hash(gen.generate(k))
	return out


func test_chunks_are_the_same_whatever_the_order_or_thread() -> void:
	var gen := WorldGen.new(world, city_layout, 77)
	var keys: Array[Vector2i] = []
	for k: Vector2i in gen.all_chunks():
		if absi(k.x) <= 2 and absi(k.y) <= 2:
			keys.append(k)
	var forward: Dictionary = _hashes(gen, keys)
	var reversed: Array[Vector2i] = keys.duplicate()
	reversed.reverse()
	assert_eq(_hashes(gen, reversed), forward, "reverse order gives the same chunks")
	var threaded: Array = []
	threaded.resize(keys.size())
	var task: int = WorkerThreadPool.add_group_task(func(i: int) -> void:
		threaded[i] = WorldGen.chunk_hash(gen.generate(keys[i])), keys.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for i: int in keys.size():
		assert_eq(threaded[i], forward[keys[i]], "chunk %s on worker threads" % keys[i])
	var other: Dictionary = _hashes(WorldGen.new(world, city_layout, 78), keys)
	assert_ne(other, forward, "another seed makes another city")


func test_zones_avenues_and_edges() -> void:
	var gen := WorldGen.new(world, city_layout, 5)
	assert_eq(gen.zone_at(Vector2.ZERO).id, world.downtown.id)
	assert_eq(gen.zone_at(Vector2(world.map_half - 100.0, 0.0)).id, world.industrial.id)
	assert_eq(gen.zone_at(Vector2(-world.map_half + 100.0, 0.0)).id, world.suburbs.id)
	var count: int = 0
	var zones: Dictionary = {}
	for k: Vector2i in gen.all_chunks():
		var d: Dictionary = gen.generate(k)
		for b: Array in d["blocks"]:
			zones[b[1]] = true
		for s: Dictionary in d["buildings"]:
			count += 1
			var p: Vector3 = s["pos"]
			assert_true(absf(p.x) > city_layout.block_size * 0.5 and absf(p.z) > city_layout.block_size * 0.5,
				"no building on an avenue (%s)" % p)
			assert_true(maxf(absf(p.x), absf(p.z)) < world.map_half - world.edge_margin, "no building past the edge (%s)" % p)
	assert_gt(count, 1500, "a large city (%d buildings)" % count)
	assert_eq(zones.size(), 3, "downtown, suburbs and industry all appear")


## S6a: a mission map's outskirts leave the fight core empty and carry on
## its block grid out to the map's own edge.
func test_mission_outskirts_skip_the_core_and_line_up() -> void:
	var gen := WorldGen.new(world, city_layout, 5)
	gen.map_half = 1500.0
	gen.core_half = CityGenerator.blocks_half(city_layout)
	gen.offset = CityGenerator.grid_offset(city_layout)
	var pitch: float = city_layout.block_size + city_layout.street_width
	var n: int = 0
	for k: Vector2i in gen.all_chunks():
		for b: Array in gen.generate(k)["blocks"]:
			var r: Rect2 = b[0]
			n += 1
			assert_false(r.intersects(Rect2(-Vector2.ONE * gen.core_half, Vector2.ONE * gen.core_half * 2.0)), "no block in the core (%s)" % r)
			assert_lt(maxf(absf(r.end.x), absf(r.position.x)), 1500.0, "inside the map (%s)" % r)
			var f: float = r.get_center().x / pitch - gen.offset
			assert_almost_eq(f, roundf(f), 0.001, "on the core's grid (%s)" % r)
	assert_gt(n, 500, "the outskirts fill the map (%d blocks)" % n)


func test_map_size_by_node() -> void:
	var cfg: RunMapConfig = RunMapConfig.get_config()
	var node := RunMap.MapNode.new()
	for region: int in 3:
		node.region = region
		node.type = RunMap.Type.HUNT
		assert_eq(cfg.map_half_for(node), cfg.map_half[region], "region %d Hunt" % region)
	node.region = 0
	node.type = RunMap.Type.ELITE
	assert_eq(cfg.map_half_for(node), cfg.map_half[cfg.elite_map_step], "an Elite goes a size up")
	node.type = RunMap.Type.APEX
	assert_eq(cfg.map_half_for(node), cfg.map_half[2], "the Apex is Large")
	assert_eq(cfg.map_half, PackedFloat32Array([1500, 2500, 4000]), "spec v2: 3, 5 and 8 km")


func _wait_idle(s: ChunkStreamer) -> void:
	for i: int in 2000:
		await get_tree().process_frame
		if s.idle():
			return
	fail_test("the streamer never went idle")


func test_a_chunk_goes_near_far_away_and_back_with_its_damage() -> void:
	var w := world.duplicate() as WorldLayout
	w.near_radius = 40.0
	w.far_radius = 500.0
	w.prefetch_time = 0.0
	w.commit_budget_ms = 50.0
	var gen := WorldGen.new(w, city_layout, 9)
	var key := Vector2i(-1, -1)
	for k: Vector2i in [Vector2i(-1, -1), Vector2i(1, 1), Vector2i(-2, 1), Vector2i(1, -2)]:
		if (gen.generate(k)["buildings"] as Array).size() >= 3:
			key = k
			break
	var centre: Vector2 = gen.chunk_rect(key).get_center()
	var city := City.new()
	add_child_autofree(city)
	city.build_streamed(null, 9)
	var s := ChunkStreamer.new()
	add_child_autofree(s)
	s.setup(gen, city)

	s.set_focus(centre)
	await _wait_idle(s)
	var c: ChunkStreamer.Chunk = s.chunks[key]
	assert_eq(s.shown(key), ChunkStreamer.Ring.NEAR)
	var n: int = (c.data["buildings"] as Array).size()
	assert_eq(c.buildings.filter(func(x: Variant) -> bool: return x != null).size(), n, "every building is real up close")
	var b: Building = c.buildings[0]
	b.grid.damage(Vector3(0.0, b.grid.cell.y * 0.5, 0.0), b.grid.cell.x * 1.5, 1e9)
	var alive: int = b.grid.alive_count
	assert_lt(alive, b.grid.size(), "the test building lost cells")

	s.set_focus(centre + Vector2(w.near_radius + w.chunk_size + 50.0, 0.0))
	await _wait_idle(s)
	assert_eq(s.shown(key), ChunkStreamer.Ring.FAR)
	assert_true(c.hlod != null and c.hlod.visible, "far: the merged stand-in shows")
	assert_eq(c.buildings.filter(func(x: Variant) -> bool: return x != null).size(), 0, "far: no real buildings")
	assert_true(c.records.has(0), "the damage was recorded")

	s.set_focus(centre + Vector2(w.far_radius + w.chunk_size * 2.0, 0.0))
	await _wait_idle(s)
	assert_eq(s.shown(key), ChunkStreamer.Ring.NONE)
	assert_true(c.pads == null and c.hlod == null, "nothing of it is drawn")
	assert_false(c.data.is_empty(), "its data stays")

	s.set_focus(centre)
	await _wait_idle(s)
	assert_eq(s.shown(key), ChunkStreamer.Ring.NEAR)
	var again: Building = c.buildings[0]
	assert_not_null(again)
	assert_eq(again.grid.alive_count, alive, "the building comes back as damaged as it was")


func test_origin_shift_moves_what_is_kept_as_data() -> void:
	var node := Node3D.new()
	add_child_autofree(node)
	node.position = Vector3(2100.0, 3.0, -50.0)
	var map_before: Vector3 = WorldOrigin.to_map(node.global_position)
	var by := Vector3(2000.0, 0.0, 0.0)
	var seen: Array[Vector3] = []
	var on_shift := func(v: Vector3) -> void: seen.append(v)
	Events.origin_shifted.connect(on_shift)
	var d: Decal = VfxManager.decal(&"scorch", Vector3(2100.0, 0.0, -40.0), Vector3.UP, 6.0)
	WorldOrigin.shift([node], by)
	Events.origin_shifted.disconnect(on_shift)
	assert_eq(node.global_position, Vector3(100.0, 3.0, -50.0))
	assert_eq(WorldOrigin.to_map(node.global_position), map_before, "map position unchanged")
	assert_eq(seen, [by] as Array[Vector3], "Events.origin_shifted told the rest")
	assert_almost_eq(d.global_position.x, 100.0, 0.01, "decals move with the world")
	VfxManager.clear()
