extends GutTest
## City layout (CityGenerator) and the debris pool.

const LAYOUT: String = "res://data/city/city_layout.tres"


func _signature(plan: Dictionary) -> Array:
	var out: Array = []
	for s: Dictionary in plan["buildings"]:
		out.append([(s["archetype"] as BuildingArchetype).display_name, s["pos"], s["nx"], s["ny"], s["nz"], s["seed"]])
	return out


func _footprint(s: Dictionary, cell: float) -> Rect2:
	var half: Vector2 = Vector2(float(s["nx"]), float(s["nz"])) * cell * 0.5
	var p: Vector3 = s["pos"]
	return Rect2(Vector2(p.x, p.z) - half, half * 2.0)


func test_plan_is_deterministic() -> void:
	var layout: CityLayout = load(LAYOUT) as CityLayout
	assert_eq(_signature(CityGenerator.plan(layout, 7)), _signature(CityGenerator.plan(layout, 7)))
	assert_ne(_signature(CityGenerator.plan(layout, 7)), _signature(CityGenerator.plan(layout, 8)))


func test_default_plan_fits_the_spec() -> void:
	var layout: CityLayout = load(LAYOUT) as CityLayout
	var plan: Dictionary = CityGenerator.plan(layout, layout.layout_seed)
	var regular: int = 0
	var landmark: int = 0
	var highway: int = 0
	var rects: Array[Rect2] = []
	for s: Dictionary in plan["buildings"]:
		var a: BuildingArchetype = s["archetype"]
		if a == layout.highway:
			highway += 1
			continue
		if a == layout.landmark:
			landmark += 1
		else:
			regular += 1
		var r: Rect2 = _footprint(s, layout.cell_size)
		for zone: Rect2 in layout.clear_zones:
			assert_false(r.intersects(zone), "%s at %s is in a clear zone" % [a.display_name, s["pos"]])
		for other: Rect2 in rects:
			assert_false(r.intersects(other), "buildings overlap at %s" % s["pos"])
		rects.append(r)
	assert_between(regular, layout.buildings_min, layout.buildings_max, "regular buildings")
	assert_eq(landmark, 1)
	assert_eq(highway, 1)
	assert_gt((plan["parks"] as Array).size(), 0, "some parks")


func test_plan_places_the_hazard_sites_and_street_props() -> void:
	var layout: CityLayout = load(LAYOUT) as CityLayout
	for seed_i: int in [layout.layout_seed, 1, 2]:
		var plan: Dictionary = CityGenerator.plan(layout, seed_i)
		var count: Dictionary = {}
		var rects: Array[Rect2] = []
		for s: Dictionary in plan["buildings"]:
			if s["archetype"] != layout.highway:
				rects.append(_footprint(s, layout.cell_size))
		for p: Dictionary in plan["props"]:
			count[p["kind"]] = int(count.get(p["kind"], 0)) + 1
			var at: Vector3 = p["pos"]
			for r: Rect2 in rects:
				assert_false(r.has_point(Vector2(at.x, at.z)), "%s inside a building at %s" % [PropStats.Kind.keys()[p["kind"]], at])
		var expect: Dictionary = {PropStats.Kind.FUEL_TANK: 3, PropStats.Kind.PUMP: 4, PropStats.Kind.CANOPY: 1,
			PropStats.Kind.SHOP: 1, PropStats.Kind.TRANSFORMER: 3, PropStats.Kind.CAR: layout.cars}
		for k: int in expect:
			assert_eq(int(count.get(k, 0)), int(expect[k]), "%s (seed %d)" % [PropStats.Kind.keys()[k], seed_i])
		assert_gt(int(count.get(PropStats.Kind.LAMP, 0)), 0, "lamp posts")
		assert_gt(int(count.get(PropStats.Kind.TREE, 0)), 0, "trees")


func test_every_generated_building_starts_supported() -> void:
	var layout: CityLayout = load(LAYOUT) as CityLayout
	for seed_i: int in [layout.layout_seed, 1, 2, 3]:
		for s: Dictionary in CityGenerator.plan(layout, seed_i)["buildings"]:
			var a: BuildingArchetype = s["archetype"]
			var g: BuildingGrid
			if a.kind == BuildingArchetype.Kind.ELEVATED:
				g = BuildingGrid.elevated(a, layout.cell_size, s["nx"], s["ny"], s["nz"], s["seed"])
			else:
				g = BuildingGrid.tower(a, layout.cell_size, s["nx"], s["ny"], s["nz"], s["seed"])
			assert_eq(g.unsupported().size(), 0, "%s %dx%dx%d (seed %d) stands" % [a.display_name, s["nx"], s["ny"], s["nz"], seed_i])


func test_debris_pool_recycles_the_oldest_at_the_cap() -> void:
	var ground := StaticBody3D.new()
	ground.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 2.0, 400.0)
	cs.shape = box
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	add_child_autofree(ground)
	await get_tree().physics_frame
	var pool := DebrisPool.new()
	add_child_autofree(pool)
	pool.setup(10, load(LAYOUT) as CityLayout)
	for i: int in 25:
		pool.spawn(Vector3(float(i) * 4.0, 50.0, 0.0), Vector3.ONE * 2.0, Vector3.ZERO)
		assert_true(pool.active_count() <= 10)
	assert_eq(pool.active_count(), 10)
	var shown: int = 0
	for b: Node in pool.get_children():
		var body := b as RigidBody3D
		if body and body.visible:
			shown += 1
			assert_true(body.global_position.x >= 60.0, "only the newest 10 are still bodies")
	assert_eq(shown, 10)
	assert_eq(pool.settled_count, 15, "the 15 recycled chunks stay on the map")
	assert_eq((pool.get_node("Settled0") as MultiMeshInstance3D).multimesh.visible_instance_count, 15)
	var k: int = pool._order[0]
	var at: Vector3 = pool._bodies[k].global_position
	var xf: Transform3D = pool._settle(k)  # still in the air: laid on the ground below
	assert_almost_eq(xf.origin.x, at.x, 0.01, "baked where it was")
	var half_up: float = 0.5 * (absf(xf.basis.x.y) + absf(xf.basis.y.y) + absf(xf.basis.z.y))
	assert_gt(half_up, 0.9, "keeps its size")
	assert_almost_eq(xf.origin.y, half_up, 0.05, "resting on the ground, not left in the air")

