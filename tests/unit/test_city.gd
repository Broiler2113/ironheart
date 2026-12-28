extends GutTest
## How the land is divided and built up (StreetPlan, WorldGen, CityGenerator;
## user requests: no grid, tall buildings) and the debris pool.

const LAYOUT: String = "res://data/city/city_layout.tres"

var layout: CityLayout = load(LAYOUT) as CityLayout


func _gen(p_seed: int, half: float = 900.0) -> WorldGen:
	return WorldGen.new(load(StreamWorld.WORLD_PATH) as WorldLayout, layout.for_seed(p_seed), p_seed, half)


## The core's plan and all the buildings round it: [plan, specs].
func _city(p_seed: int) -> Array:
	var gen: WorldGen = _gen(p_seed)
	var plan: Dictionary = CityGenerator.plan(gen)
	var specs: Array[Dictionary] = plan["buildings"].duplicate()
	for c: Vector2i in gen.all_chunks():
		specs.append_array(gen.generate(c)["buildings"])
	return [plan, specs, gen]


func test_streets_and_blocks_share_out_the_land() -> void:
	for sd: int in [1, 7]:
		var plan := StreetPlan.new(layout, sd, 800.0)
		var d: Dictionary = plan.within(plan.land)
		var area: float = 0.0
		var sizes: Array[float] = []
		for b: StreetPlan.Block in d["blocks"]:
			area += b.area
			sizes.append(b.area)
			assert_true(Geometry2D.is_point_in_polygon(b.centre, b.poly), "convex")
		var angles: Dictionary[int, bool] = {}
		for s: StreetPlan.Street in d["streets"]:
			area += StreetPlan.area_of(s.poly)
			angles[roundi(rad_to_deg(s.dir.angle())) % 90] = true
			assert_between(s.width, layout.street_width.x, layout.street_width.y)
			for k: int in 2:  # a T-junction or the map's edge at each end
				var end: Vector2 = s.point(s.crosses(s.over[k])) if s.over[k] else Vector2.ZERO
				assert_true(s.over[k] != null or StreetPlan.bounds(s.poly).grow(1.0).intersects(plan.land) and not plan.land.grow(-1.0).encloses(StreetPlan.bounds(s.poly)), "street %d ends somewhere" % s.id)
				assert_true(s.over[k] == null or plan.land.grow(30.0).has_point(end), "on the street it meets")
		assert_almost_eq(area / plan.land.get_area(), 1.0, 0.002, "nothing left over, nothing twice")
		sizes.sort()
		assert_gt(sizes[-1] / sizes[0], 3.0, "blocks of all sizes (%.0f to %.0f m2)" % [sizes[0], sizes[-1]])
		assert_gt(angles.size(), 15, "streets run all ways (%d)" % angles.size())


func test_any_part_of_the_land_comes_out_the_same_alone() -> void:
	var plan := StreetPlan.new(layout, 7, 800.0)
	var whole: Dictionary[int, PackedVector2Array] = {}
	for b: StreetPlan.Block in plan.within(plan.land)["blocks"]:
		whole[b.id] = b.poly
	for r: Rect2 in [Rect2(-300.0, 100.0, 256.0, 256.0), Rect2(500.0, -800.0, 300.0, 300.0)]:
		var part: Array[StreetPlan.Block] = plan.within(r)["blocks"]
		assert_gt(part.size(), 3)
		for b: StreetPlan.Block in part:
			assert_eq(b.poly, whole.get(b.id), "block %d" % b.id)


func test_buildings_stand_on_their_blocks_and_not_in_each_other() -> void:
	for sd: int in [1, 7]:
		var gen: WorldGen = _gen(sd)
		CityGenerator.plan(gen)
		var n: int = 0
		var tall: int = 0
		var centre: int = 0
		var yaws: Dictionary[int, bool] = {}
		for c: Vector2i in gen.all_chunks():
			for b: StreetPlan.Block in gen.generate(c)["blocks"]:
				var feet: Array[PackedVector2Array] = []
				var ground: PackedVector2Array = StreetPlan.inset(b.poly, -0.1)
				for s: Dictionary in b.buildings:
					var foot: PackedVector2Array = CityGenerator.footprint(s, layout.cell_size)
					n += 1
					yaws[roundi(rad_to_deg(float(s["rot"])))] = true
					if b.zone.id == &"centre":
						centre += 1
						tall += 1 if float(s["ny"]) * (s["archetype"] as BuildingArchetype).floor_height > 100.0 else 0
					for p: Vector2 in foot:
						if not Geometry2D.is_point_in_polygon(p, ground):
							fail_test("a building at %s stands off its block" % s["pos"])
					for o: PackedVector2Array in feet:
						if StreetPlan.area_of(StreetPlan.common(foot, o)) > 0.5:
							fail_test("two buildings overlap at %s" % s["pos"])
					for r: Rect2 in gen.clear:
						if StreetPlan.area_of(StreetPlan.cut_to(foot, r)) > 0.5:
							fail_test("a building at %s stands on ground kept clear" % s["pos"])
					feet.append(foot)
		assert_gt(n, 1200, "packed (%d buildings on 3.2 km2)" % n)
		assert_gt(yaws.size(), 60, "they face all ways (%d)" % yaws.size())
		assert_gt(tall, 100, "the centre has towers")
		assert_gt(float(tall) / centre, 0.35, "%d of its %d buildings rise over 100 m" % [tall, centre])


func test_the_core_has_its_landmarks_hazards_and_street_props() -> void:
	for sd: int in [layout.layout_seed, 1, 2]:
		var made: Array = _city(sd)
		var plan: Dictionary = made[0]
		var special: Array = plan["buildings"].map(func(s: Dictionary) -> BuildingArchetype: return s["archetype"])
		assert_eq(special, [layout.landmark, layout.highway], "seed %d" % sd)
		assert_eq(signf(plan["buildings"][0]["pos"].x), -signf(plan["buildings"][1]["pos"].x), "seed %d: the landmark across the avenue from the highway" % sd)
		var feet: Dictionary[Vector2i, Array] = {}  # 50 m squares -> footprints
		for s: Dictionary in made[1]:
			if s["archetype"] != layout.highway:
				var foot: PackedVector2Array = CityGenerator.footprint(s, layout.cell_size)
				for p: Vector2 in foot:
					var k := Vector2i((p / 50.0).floor())
					if not feet.has(k):
						feet[k] = []
					if not feet[k].has(foot):
						feet[k].append(foot)
		var count: Dictionary = {}
		for p: Dictionary in plan["props"]:
			count[p["kind"]] = int(count.get(p["kind"], 0)) + 1
			var at := Vector2(p["pos"].x, p["pos"].z)
			for foot: PackedVector2Array in feet.get(Vector2i((at / 50.0).floor()), []):
				assert_false(Geometry2D.is_point_in_polygon(at, foot), "%s inside a building at %s" % [PropStats.Kind.keys()[p["kind"]], at])
		var expect: Dictionary = {PropStats.Kind.FUEL_TANK: 3, PropStats.Kind.PUMP: 4, PropStats.Kind.CANOPY: 1,
			PropStats.Kind.SHOP: 1, PropStats.Kind.TRANSFORMER: 3}
		for k: int in expect:
			assert_eq(int(count.get(k, 0)), int(expect[k]), "%s (seed %d)" % [PropStats.Kind.keys()[k], sd])
		assert_between(int(count.get(PropStats.Kind.CAR, 0)), roundi(layout.cars * 0.7), layout.cars, "parked cars")
		assert_gt(int(count.get(PropStats.Kind.TREE, 0)), 0, "trees")
		var parks: Array = (plan["blocks"] as Array).filter(func(b: StreetPlan.Block) -> bool: return b.park)
		assert_gt(parks.size(), 0, "some parks")


func test_street_lamps_line_the_streets() -> void:
	var gen: WorldGen = _gen(layout.layout_seed)
	var seen: int = 0
	for c: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		var d: Dictionary = gen.generate(c)
		for s: Vector3 in d["lamps"] as PackedVector3Array:
			seen += 1
			var p := Vector2(s.x, s.y)
			var over := Vector2(sin(s.z), cos(s.z)) * 3.0
			var beside: Array = (d["streets"] as Array).filter(func(st: StreetPlan.Street) -> bool:
				return absf(st.side.dot(p) - st.at) < st.width * 0.5 + 1.0 and minf(st.left(p, 0), st.left(p, 1)) > 0.0)
			assert_eq(beside.size(), 1, "a lamp at %s stands beside one street" % p)
			for st: StreetPlan.Street in beside:
				var off: float = absf(st.side.dot(p) - st.at)
				assert_gt(off, st.width * 0.5, "on its sidewalk")
				assert_lt(absf(st.side.dot(p + over) - st.at), off, "and hangs over the road")
	assert_between(seen, 100, 260, "lamps in the middle 512 m")


func test_lamps_burn_at_night_until_they_fall_or_lose_their_power() -> void:
	var spots := PackedVector3Array([Vector3(0.0, 0.0, 0.0), Vector3(30.0, 0.0, 1.0), Vector3(900.0, 0.0, 2.0)])
	for time: StringName in [&"night", &"day"]:
		WeatherManager.set_plan(&"clear", &"summer", time)
		var city := City.new()
		add_child_autofree(city)
		city.build_streamed(null, 9)
		while city.lamps.step(Vector2i.ZERO, spots, true):
			pass
		assert_eq(city.props.size(), 3)
		for p: Prop in city.props:
			assert_eq(p.light.is_valid(), time == &"night", "a light in each post after dark only (%s)" % time)
			assert_true(p.lit)
		city.props[0].take_hit(DamageInfo.make(9999.0, DamageInfo.Type.KINETIC, Vector3.ZERO, Vector3.FORWARD, null), null)
		assert_false(city.props[0].lit, "a shot post goes dark")
		assert_true(city.props[1].lit)
		city.lamps.black_out(Vector2(100.0, 0.0))
		assert_false(city.props[1].lit, "so does one whose substation is cut")
		assert_true(city.props[2].lit, "not one that another feeds")
		city.lamps.step(Vector2i.ONE, PackedVector3Array([Vector3(60.0, 0.0, 0.0)]), true)
		while city.lamps.step(Vector2i.ONE, PackedVector3Array([Vector3(60.0, 0.0, 0.0)]), true):
			pass
		assert_false(city.props[3].lit, "nor does a post put up there later burn")
	WeatherManager.set_plan(&"clear")


func test_the_same_seed_gives_the_same_city() -> void:
	var hashes: Array = [7, 7, 8].map(func(sd: int) -> int:
		return hash(var_to_str((_city(sd)[1] as Array).map(func(s: Dictionary) -> Array: return [s["pos"], s["rot"], s["nx"], s["ny"], s["nz"], s["seed"]]))))
	assert_eq(hashes[0], hashes[1])
	assert_ne(hashes[0], hashes[2])


func test_every_generated_building_starts_supported() -> void:
	var seen: Dictionary[String, bool] = {}
	for sd: int in [layout.layout_seed, 1]:
		for s: Dictionary in _city(sd)[1]:
			var a: BuildingArchetype = s["archetype"]
			var g: BuildingGrid
			var what: String = "%s %dx%dx%d" % [a.display_name, s["nx"], s["ny"], s["nz"]]
			if seen.has(what):
				continue
			seen[what] = true
			if a.kind == BuildingArchetype.Kind.ELEVATED:
				g = BuildingGrid.elevated(a, layout.cell_size, s["nx"], s["ny"], s["nz"], s["seed"])
			else:
				g = BuildingGrid.tower(a, layout.cell_size, s["nx"], s["ny"], s["nz"], s["seed"])
			if not g.unsupported().is_empty():
				fail_test("%s (seed %d) does not stand" % [what, sd])
	assert_gt(seen.size(), 100, "many shapes of building (%d)" % seen.size())


## Every top cell of a house wears its part of one gable roof, without a gap.
func test_a_pitched_roof_closes_over_its_house() -> void:
	var arch := load("res://data/city/building_archetype_house.tres") as BuildingArchetype
	for n: Vector2i in [Vector2i(3, 3), Vector2i(4, 3), Vector2i(3, 4), Vector2i(4, 4)]:
		var b: Building = autofree(Building.new())
		b.prepare({"archetype": arch, "seed": 5, "nx": n.x, "ny": 2, "nz": n.y}, layout.cell_size)
		var g: BuildingGrid = b.grid
		var tris := PackedVector3Array()
		for i: int in g.size():
			assert_eq(b._roof[i] >= 0, g.coords(i).y == 1, "a roof on the top cells only")
			if g.coords(i).y == 1:
				var on: Vector2i = b._roof_on(i)
				tris.append_array(b._roof_transform(i, on) * Building._mesh(on.x, g.cell, arch.kit, true).get_faces())
		var half: Vector2 = b.footprint_size() * 0.5
		var worst: float = 0.0
		for xi: int in int(half.x * 2.0):
			for zi: int in int(half.y * 2.0):
				var x: float = 0.5 + float(xi) - half.x
				var z: float = 0.5 + float(zi) - half.y
				var top: float = -INF
				for t: int in range(0, tris.size(), 3):
					var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(x, 60.0, z), Vector3.DOWN, tris[t], tris[t + 1], tris[t + 2])
					if hit != null:
						top = maxf(top, (hit as Vector3).y)
				var from_eave: float = half.y - absf(z) if n.x >= n.y else half.x - absf(x)
				worst = maxf(worst, absf(top - g.height() - from_eave * g.cell.y / g.cell.x))
		assert_lt(worst, 0.5, "%s: the farthest its tiles are off the slope (m)" % n)


func test_debris_pool_queues_past_the_cap_and_keeps_every_piece() -> void:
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
		pool.spawn(Vector3(float(i) * 4.0, 3.0, 0.0), Vector3.ONE * (1.0 if i % 2 == 0 else 2.0), Vector3.ZERO)
	assert_eq(pool.active_count(), 10, "the cap holds")
	assert_eq(pool.queued_count(), 15, "the rest wait, none frozen in the air")
	var reg: DebrisRegistry = pool.registry
	for f: int in 600:
		await get_tree().physics_frame
		assert_eq(reg.created, reg.active + reg.frozen + reg.baked, "nothing is deleted (frame %d)" % f)
		if pool.active_count() == 0 and pool.queued_count() == 0:
			break
	assert_eq(reg.created, 25, "every spawn became a piece")
	assert_eq(reg.records(), 25, "and every piece a record")
	assert_eq(reg.frozen, 12, "the 2 m pieces keep colliders")
	assert_eq(reg.baked, 13, "the 1 m ones raise the heightfield")
	pool.flush()
	assert_gt(pool.colliders, 12, "boxes plus heightfields near the focus")
	for k: Vector2i in reg.cells:
		for i: int in DebrisRegistry.count((reg.cells[k] as DebrisRegistry.Cell).lot(0).big):
			var xf: Transform3D = DebrisRegistry.record_xf((reg.cells[k] as DebrisRegistry.Cell).lot(0).big, i)
			assert_lt(xf.origin.y, 2.0, "resting on the ground, not left in the air")


## A wall and its windows are one instance with two shaders: values without a
## slot of their own overwrote each other (windows lit by a billion).
func test_every_instance_value_of_the_building_shaders_has_its_own_slot() -> void:
	var slots: Dictionary = {}
	for f: String in ["building_facade.gdshader", "kit_facade.gdshaderinc", "tower_facade.gdshaderinc", "wreck.gdshaderinc", "room.gdshaderinc", "room_wreck.gdshader"]:
		for l: String in FileAccess.get_file_as_string("res://shaders/" + f).split("\n"):
			if l.begins_with("instance uniform"):
				var slot: String = l.get_slice("instance_index(", 1).get_slice(")", 0) if "instance_index(" in l else "none"
				var id: String = l.get_slice(" ", 3)
				assert_true(slot.is_valid_int(), "%s in %s has a slot" % [id, f])
				assert_eq(slots.get(slot, id), id, "slot %s" % slot)
				slots[slot] = id
	assert_gt(slots.size(), 5)
