extends GutTest
## User request: ponds are basins, and what gets into the water makes waves.


func _sim(id: StringName) -> BiomeSim:
	var def := BiomeDef.get_def(id)
	var l: CityLayout = BiomeGen.layout(def, load(City.LAYOUT_PATH) as CityLayout)
	var gen := WorldGen.new(load(StreamWorld.WORLD_PATH) as WorldLayout, l, 1337, 900.0, def)
	return BiomeSim.new(def, CityGenerator.plan(gen, def)["features"], 1)


func test_ponds_are_basins() -> void:
	for id: StringName in [&"city", &"forest", &"mountains"]:
		var sim: BiomeSim = _sim(id)
		assert_gt(sim.ponds().size(), 0, "%s has a pond" % id)
		for rc: Rect2 in sim.ponds():
			assert_lt(sim.bed(rc.get_center()), -1.0, "%s: it is deep in the middle" % id)
			var steep: float = 0.0
			for i: int in 400:
				var p: Vector2 = rc.position + rc.size * Vector2(float(i % 20) / 19.0, floorf(i / 20.0) / 19.0)
				assert_lte(sim.bed(p), 0.0)
				steep = maxf(steep, absf(sim.bed(p + Vector2(0.5, 0.0)) - sim.bed(p - Vector2(0.5, 0.0))))
			assert_lt(steep, 0.55, "%s: a shore to walk up" % id)
			assert_eq(sim.bed(rc.position), 0.0, "%s: level with the land around it" % id)
	assert_true(_sim(&"tundra").ponds().is_empty(), "a frozen lake is flat")


func test_the_ground_has_basins_and_no_holes() -> void:
	var sim: BiomeSim = _sim(&"forest")
	add_child_autofree(Ground.solid(4000.0, sim))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state
	var worst: float = 0.0
	for rc: Rect2 in sim.ponds():
		var area: Rect2 = rc.grow(3.0)
		for i: int in 900:
			var p: Vector2 = area.position + area.size * Vector2(float(i % 30) / 29.0, floorf(i / 30.0) / 29.0)
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 50.0, p.y), Vector3(p.x, -50.0, p.y), Layers.WORLD))
			worst = maxf(worst, absf((hit["position"] as Vector3).y - sim.bed(p)) if hit else 99.0)
	assert_lt(worst, 0.12, "it lies where the simulation says, all round the ponds too")


func test_rubble_in_a_pond_lies_on_its_bed() -> void:
	var sim: BiomeSim = _sim(&"city")
	var reg := DebrisRegistry.new()
	reg.land = sim
	var mid: Vector2 = sim.ponds()[0].get_center()
	var at := Vector3(mid.x, sim.bed(mid) + 0.5, mid.y)
	reg.put_new(Transform3D(Basis.IDENTITY, at), Color.WHITE)
	assert_almost_eq(reg.depth_at(at), 1.0, 0.15, "a metre of rubble")
	assert_almost_eq(reg.depth_at(at + Vector3(6.0, 0.0, 0.0)), 0.0, 0.1, "none beside it")
	var c: DebrisRegistry.Cell = reg.cells.values()[0]
	assert_lt(Array(reg.heights(c)).min(), -1.0, "its ground goes down with the bed")


func test_waves_run_and_lie_down_again() -> void:
	var r := Ripples.new()
	r.drop(Vector2(200.0, 40.0), 1.0)
	r.step(1.0 / 60.0, Vector2.ZERO)
	assert_almost_eq(r.middle, Vector2(200.0, 40.0), Vector2.ONE * 0.6, "the square follows what stirs the water")
	assert_true(r.stirs.is_empty(), "a tick's stirs are spent")
	r.stir(Vector2(230.0, 40.0), 3.0, 1.0)
	r.step(1.0 / 60.0, Vector2.ZERO)
	assert_almost_eq(r.middle.x, 200.0, 0.6, "but not for a small way")
	for k: int in 200:
		r.drop(Vector2.ZERO, 0.1)
	r.step(1.0 / 60.0, Vector2.ZERO)
	assert_lte(r.drops.size(), Ripples.MOST)
	for i: int in int((Ripples.CALM + 4.0) * 60.0):
		r.step(1.0 / 60.0, Vector2.ZERO)
	assert_true(r.drops.is_empty(), "what fell in has been and gone")
	assert_lte(r.awake, 0.0, "still water is not simulated")
	r.close()
