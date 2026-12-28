extends Scenario
## Spec v2.3 5.10 streaming round trip on the streamed city: a building near
## the mech loses its top floor and its debris settles, the ground under it is
## stained; the mech goes 2 km away (the chunk unloads: rubble and stains
## pack) and comes back. The chunk's debris records, stain map and the
## building's cells are exactly as they were.

var _key := Vector2i.ZERO
var _index: int = -1


func _init() -> void:
	scene_path = "res://scenes/world/stream_world.tscn"


func run() -> void:
	timeout_sec = 400.0
	GameState.god_mode = true
	var w: StreamWorld = scene as StreamWorld
	var mech: Mech = w.mech
	while not w.streamer.idle():
		await get_tree().process_frame
	mech.set_controller(ScriptedPilot.new())
	var b: Building = _nearest(w)
	if b == null:
		var sizes: Array = w.city.buildings.map(func(o: Building) -> int: return o.grid.ny)
		check(false, "a building of 3+ floors near the start (%d buildings, floors %s)" % [w.city.buildings.size(), sizes.slice(0, 20)])
		return
	var here: Vector3 = WorldOrigin.to_map(b.global_position)
	_key = w.gen.chunk_of(Vector2(here.x, here.z))
	_index = (w.streamer.chunks[_key] as ChunkStreamer.Chunk).buildings.find(b)
	check(_index >= 0, "the building belongs to chunk %s" % _key)
	var g: BuildingGrid = b.grid
	for y: int in [g.ny - 1]:  # the top floor goes; the rest stands
		for z: int in g.nz:
			for x: int in g.nx:
				var i: int = g.idx(x, y, z)
				if g.is_alive(i):
					Combat.hit(b, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, b.to_global(g.center(i)), Vector3.FORWARD, null))
	var pool: DebrisPool = w.city.debris
	var t: float = 0.0
	while t < 60.0 and (t < 8.0 or pool.active_count() > 0 or pool.queued_count() > 0):
		await get_tree().physics_frame
		t += 1.0 / 60.0
	pool.flush()
	VfxManager.stains.paint(b.global_position + Vector3(6.0, -b.global_position.y, 4.0), Vector2(12.0, 9.0), VfxManager._decal_texture(&"scorch"), Color(0.2, 0.05, 0.03, 0.9))
	var area: Rect2 = w.gen.chunk_rect(_key)
	var records: int = pool.registry.records()
	var debris_hash: int = pool.registry.hash_area(area)
	var stain_hash: int = VfxManager.stains.hash_tile(_key)
	var cells_hash: int = hash(var_to_str((_building(w) as Building).grid.record()))
	print("chunk %s: %d records, debris %d, stains %d" % [_key, records, debris_hash, stain_hash])
	check(records > 0, "the collapse left debris (%d records)" % records)
	check(stain_hash != 0, "the ground is stained")
	# 2 km east: the chunk streams out.
	mech.global_position += Vector3(2000.0, 0.0, 0.0)
	t = 0.0
	while t < 120.0 and (w.streamer.shown(_key) == ChunkStreamer.Ring.NEAR or not w.streamer.idle()):
		await get_tree().physics_frame
		t += 1.0 / 60.0
	check(w.streamer.shown(_key) != ChunkStreamer.Ring.NEAR, "the chunk left the near ring")
	var packed: bool = true
	for k: Vector2i in pool.registry.cells:
		var c: DebrisRegistry.Cell = pool.registry.cells[k]
		if area.has_point(Vector2(k) * DebrisRegistry.CELL) and not c.arrays().all(func(a: PackedFloat32Array) -> bool: return a.is_empty()):
			packed = false
	check(packed, "its rubble is packed while away")
	check(pool.registry.hash_area(area) == debris_hash, "packed records hash the same")
	# Back.
	mech.global_position -= Vector3(2000.0, 0.0, 0.0)
	t = 0.0
	while t < 120.0 and (w.streamer.shown(_key) != ChunkStreamer.Ring.NEAR or not w.streamer.idle()):
		await get_tree().physics_frame
		t += 1.0 / 60.0
	pool.flush()
	check(w.streamer.shown(_key) == ChunkStreamer.Ring.NEAR, "the chunk is back")
	check(pool.registry.records() == records, "debris record count identical (%d / %d)" % [pool.registry.records(), records])
	check(pool.registry.hash_area(area) == debris_hash, "debris records identical")
	check(VfxManager.stains.hash_tile(_key) == stain_hash, "stain map identical")
	var again: Building = _building(w)
	check(again != null and again != b, "the building was rebuilt from its record")
	check(again != null and hash(var_to_str(again.grid.record())) == cells_hash, "building cells identical")
	var reg: DebrisRegistry = pool.registry
	check(reg.created == reg.active + reg.frozen + reg.baked, "nothing deleted")


func _building(w: StreamWorld) -> Building:
	var c: ChunkStreamer.Chunk = w.streamer.chunks.get(_key) as ChunkStreamer.Chunk
	if c == null or _index >= c.buildings.size():
		return null
	return c.buildings[_index] as Building


func _nearest(w: StreamWorld) -> Building:
	var best: Building = null
	for b: Building in w.city.buildings:
		if b.grid.ny < 3:  # tall enough to keep standing without its top floor
			continue
		if best == null or b.global_position.distance_to(w.mech.global_position) < best.global_position.distance_to(w.mech.global_position):
			best = b
	return best
