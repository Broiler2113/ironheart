extends GutTest
## M19: biome definitions, generation (BiomeGen) and mechanics (BiomeSim):
## avalanche trigger, ice cracking, eruption timer, flood, mud; biome
## weather, node biomes, biome monster traits.


func _features(id: StringName, p_seed: int = 1337) -> Array:
	var def := BiomeDef.get_def(id)
	var l: CityLayout = BiomeGen.layout(def, load(City.LAYOUT_PATH) as CityLayout)
	var gen := WorldGen.new(load(StreamWorld.WORLD_PATH) as WorldLayout, l, p_seed, 900.0, def)
	var plan: Dictionary = CityGenerator.plan(gen, def)
	return [def, l, plan, plan["features"], gen]


func test_every_biome_loads() -> void:
	var all: Array[BiomeDef] = BiomeDef.all()
	assert_eq(all.size(), 8, "city, forest, mountains, tundra, volcanic, desert, swamp, dam")
	assert_eq(all[0].id, &"city")
	var ids: Dictionary = {}
	for b: BiomeDef in all:
		ids[b.id] = true
		assert_gt(b.weight, 0.0, "%s has a weight" % b.id)
		assert_ne(b.description, "", "%s has a description" % b.id)
	assert_eq(ids.size(), all.size(), "ids are unique")
	for region: int in 3:
		assert_true(all.any(func(b: BiomeDef) -> bool: return b.regions.has(region)), "region %d has biomes" % region)


func test_layout_overrides_leave_the_district_alone() -> void:
	var base := load(City.LAYOUT_PATH) as CityLayout
	var def: BiomeDef = BiomeDef.get_def(&"forest")
	var forest: CityLayout = BiomeGen.layout(def, base)
	assert_null(forest.landmark, "no tower in the woods")
	assert_null(forest.highway)
	assert_gt(forest.block_size, base.block_size, "roads far apart")
	assert_true(def.archetypes.all(func(a: BuildingArchetype) -> bool: return a.roof == BuildingArchetype.Roof.PITCHED), "houses only")
	assert_gt(def.park_chance, 0.5, "and few of them")
	assert_not_null(base.landmark, "the district keeps its landmark")
	assert_not_null(base.highway)


func test_generation_is_deterministic_and_clear() -> void:
	for def: BiomeDef in BiomeDef.all():
		var a: Array = _features(def.id)
		var b: Array = _features(def.id)
		assert_eq(str(a[3]), str(b[3]), "%s: same features from the same seed" % def.id)
		assert_eq(str(a[2]["buildings"].map(func(x: Dictionary) -> Vector3: return x["pos"])),
			str(b[2]["buildings"].map(func(x: Dictionary) -> Vector3: return x["pos"])), "%s: same buildings" % def.id)
		var f: Dictionary = a[3]
		var plan: Dictionary = a[2]
		assert_eq(f["peaks"].size(), def.peaks + (BiomeGen.RIM.size() if def.dam else 0), "%s peaks" % def.id)
		assert_eq(f["slabs"].size(), def.peaks * def.slabs, "%s slabs" % def.id)
		assert_lte(f["slabs"].size(), BiomeWorld.FIELDS, "%s: the rock's shader shows them all" % def.id)
		assert_eq(f["lakes"].size(), def.lakes, "%s lakes" % def.id)
		assert_eq(f["vents"].size(), def.vents, "%s vents" % def.id)
		assert_eq(f["mud"].size(), def.mud, "%s mud" % def.id)
		assert_eq(int(f["dam"]) >= 0, def.dam != null, "%s dam" % def.id)
		var taken: Array[Rect2] = []
		for p: Dictionary in f["peaks"]:
			taken.append(p["rect"] as Rect2)
		taken.append_array(f["lakes"] as Array[Rect2])
		var specs: Array[Dictionary] = []
		for i: int in plan["buildings"].size():
			if i != int(f["dam"]):
				specs.append(plan["buildings"][i])
		var gen: WorldGen = a[4]
		for c: Vector2i in gen.all_chunks():
			specs.append_array(gen.generate(c)["buildings"])
		assert_gt(specs.size(), 20, "%s has houses" % def.id)
		for s: Dictionary in specs:
			for r: Rect2 in taken:
				if StreetPlan.area_of(StreetPlan.cut_to(CityGenerator.footprint(s, a[1].cell_size), r)) > 0.5:
					fail_test("%s: a building at %s on a feature" % [def.id, s["pos"]])
		for p: Dictionary in plan["props"]:
			var at: Vector3 = p["pos"]
			assert_false(taken.any(func(r: Rect2) -> bool: return r.has_point(Vector2(at.x, at.z))), "%s: no prop on a feature" % def.id)
		for m: Dictionary in f["mud"]:
			for k: Vector2 in BiomeGen.KEEP:
				assert_gt((m["pos"] as Vector2).distance_to(k), BiomeGen.KEEP_RADIUS, "%s: mud clear of the start points" % def.id)
		for s: Dictionary in f["slabs"]:
			assert_gt((s["pos"] as Vector3).y, 0.0, "slabs sit up the slopes")


func test_peaks_wall_the_sides() -> void:
	var a: Array = _features(&"dam")
	var peaks: Array = a[3]["peaks"]
	for p: Dictionary in peaks.slice(BiomeGen.RIM.size()):
		assert_gt(absf((p["rect"] as Rect2).get_center().x), 100.0, "canyon walls stand at the sides")
	# The first ones hold the reservoir: at its surface there is rock all round it.
	var top: float = (a[0] as BiomeDef).peak_top
	var water: Rect2 = BiomeGen.RESERVOIR
	for k: int in 200:
		var out := Vector2.UP.rotated(lerpf(-PI, PI, k / 200.0))
		var at := Vector2(0.0, -430.0)
		var held: bool = false
		while not held and water.grow(60.0).has_point(at) and at.y < BiomeGen.DAM_Z:
			at += out * 2.0
			held = peaks.slice(0, BiomeGen.RIM.size()).any(func(p: Dictionary) -> bool:
				var rc: Rect2 = p["rect"]
				var wide: float = lerpf(1.0, top, BiomeGen.FULL / float(p["height"]))
				return Rect2(rc.get_center() - rc.size * wide * 0.5, rc.size * wide).has_point(at))
		assert_true(held or absf(at.x) < BiomeGen.DAM_HALF - 10.0, "no way out for the water at %s" % at)


func test_roads_end_at_the_reservoir() -> void:
	var gen: WorldGen = _features(&"dam")[4]
	var net := AmbientSim.Net.new(gen.streets, Vector2(0.0, 0.0), 900.0, 0.0)
	assert_true(gen.streets.barred.has_area())
	var inner: Rect2 = gen.streets.barred.grow(-1.0)
	assert_gt(net.roads.size(), 5)
	for rd: AmbientSim.Road in net.roads.values():
		for t: float in 60:
			var p: Vector2 = rd.street.point(lerpf(rd.ends.x, rd.ends.y, t / 59.0))
			assert_false(inner.has_point(p), "road %d runs into it at %s" % [rd.street.id, p])
		for s: AmbientSim.Stop in rd.stops:
			assert_between(s.at, rd.ends.x - 1.0, rd.ends.y + 1.0, "it is left where it still is")


func test_pipelines_chain() -> void:
	var a: Array = _features(&"desert")
	var def: BiomeDef = a[0]
	var tanks: Array = (a[2]["props"] as Array).filter(func(p: Dictionary) -> bool:
		return p["kind"] == PropStats.Kind.FUEL_TANK and absf((p["pos"] as Vector3).x) >= BiomeGen.PIPE_MIN_X)
	assert_gt(tanks.size(), def.pipelines * 15, "two pipelines of tanks along the streets")
	var gas := PackedVector2Array()
	for t: Dictionary in tanks:
		gas.append(Vector2((t["pos"] as Vector3).x, (t["pos"] as Vector3).z))
	var g := UtilityGraph.build(Vector2(-400.0, 0.0), PackedVector2Array(), PackedVector2Array(), gas, 250.0)
	var line: Dictionary = {}  # x -> tanks on that street
	for q: Vector2 in gas:
		line[q.x] = int(line.get(q.x, 0)) + 1
	var x: float = line.keys().reduce(func(best: float, k: float) -> float: return k if int(line[k]) > int(line[best]) else best, line.keys()[0])
	var first: int = g.nearest(UtilityGraph.Kind.GAS, Vector2(x, 0.0))
	var reached: Dictionary = {first: true}
	var frontier: Array[int] = [first]
	while not frontier.is_empty():  # chained blasts, one hop at a time
		var n: int = frontier.pop_back()
		for m: int in g.gas_chain(n, 1):
			if not reached.has(m) and g.pos[m].x == x:
				reached[m] = true
				frontier.append(m)
	assert_gt(reached.size(), 15, "a blast travels the line (%d tanks)" % reached.size())


func test_avalanche_trigger() -> void:
	var a: Array = _features(&"mountains")
	var def: BiomeDef = a[0]
	var sim := BiomeSim.new(def, a[3], 1)
	var slab: Vector3 = a[3]["slabs"][0]["pos"]
	assert_eq(sim.trigger(slab + Vector3(def.avalanche_reach + 60.0, 0.0, 0.0), 5.0, 500.0).size(), 0, "too far")
	assert_eq(sim.trigger(slab, 5.0, def.avalanche_force * 0.5).size(), 0, "too weak")
	var out: PackedInt32Array = sim.trigger(slab + Vector3(def.avalanche_reach, 0.0, 0.0), 5.0, def.avalanche_force)
	assert_true(out.has(0), "a strong blast nearby sets it off")
	assert_false(sim.trigger(slab, 5.0, 1000.0).has(0), "a slab slides once")


func test_ice_cracks_then_breaks() -> void:
	var a: Array = _features(&"tundra")
	var def: BiomeDef = a[0]
	var sim := BiomeSim.new(def, a[3], 1)
	var at: Vector2 = (a[3]["lakes"][0] as Rect2).get_center()
	var c: Vector2i = sim.cell_at(at)
	assert_eq(c.x, 0)
	assert_eq(sim.impact(at, 2.0, def.ice_force * 0.5).size(), 0, "a light impact does nothing")
	assert_eq(sim.state(sim.ice[0][c.y]), BiomeSim.Ice.WHOLE)
	sim.impact(at, 2.0, def.ice_hp * 0.6)
	assert_eq(sim.state(sim.ice[0][c.y]), BiomeSim.Ice.CRACKED, "a heavy impact cracks it")
	assert_eq(sim.move_mult(Vector3(at.x, 0.0, at.y)), 1.0, "cracked ice still holds")
	var changed: Array[Vector2i] = sim.impact(at, 2.0, def.ice_hp * 0.6)
	assert_true(changed.has(c), "the change is reported")
	assert_eq(sim.state(sim.ice[0][c.y]), BiomeSim.Ice.BROKEN, "another breaks it open")
	assert_eq(sim.move_mult(Vector3(at.x, 0.0, at.y)), def.water_move_mult, "the water slows")
	assert_eq(sim.move_mult(Vector3(at.x, 10.0, at.y)), 1.0, "not in the air")
	var far: Vector2 = (a[3]["lakes"][0] as Rect2).position + Vector2.ONE
	assert_eq(sim.state(sim.ice[0][sim.cell_at(far).y]), BiomeSim.Ice.WHOLE, "the rest of the lake is whole")


func test_eruption_timer() -> void:
	var a: Array = _features(&"volcanic")
	var def: BiomeDef = a[0]
	var sim := BiomeSim.new(def, a[3], 7)
	var warn: Array[float] = []
	var erupt: Array[float] = []
	var t: float = 0.0
	while erupt.size() < 3:
		t += 0.1
		for e: Vector2i in sim.step(0.1):
			if e.x == 0:
				(warn if e.y == BiomeSim.Erupt.WARNING else erupt).append(t)
	assert_eq(warn.size(), erupt.size(), "every eruption is warned")
	for i: int in erupt.size():
		assert_almost_eq(erupt[i] - warn[i], def.eruption_warning, 0.15, "warned eruption_warning ahead")
		var gap: float = erupt[i] - (erupt[i - 1] if i > 0 else 0.0)
		assert_between(gap, def.eruption_interval.x - 0.15, def.eruption_interval.y + 0.15, "interval in range")
	assert_almost_eq(sim.lava[0], minf(def.lava_radius + def.lava_grow * 3.0, def.lava_max), 0.01, "the pool grows")
	assert_true(sim.in_lava(a[3]["vents"][0] as Vector2))
	var again := BiomeSim.new(def, a[3], 7)
	var first: float = -1.0
	var t2: float = 0.0
	while first < 0.0:
		t2 += 0.1
		for e: Vector2i in again.step(0.1):
			if e.x == 0 and e.y == BiomeSim.Erupt.ERUPTION:
				first = t2
	assert_almost_eq(first, erupt[0], 0.01, "the same seed, the same clock")


func test_flood_after_breach() -> void:
	var a: Array = _features(&"dam")
	var def: BiomeDef = a[0]
	var sim := BiomeSim.new(def, a[3], 1)
	sim.step(30.0)
	assert_eq(sim.flood_level(), 0.0, "no flood before the breach")
	assert_eq(sim.water_depth(Vector3(0.0, BiomeGen.FULL - 4.0, BiomeGen.DAM_Z - 20.0)), 4.0, "the reservoir is full")
	assert_eq(sim.water_depth(Vector3(0.0, 0.0, BiomeGen.DAM_Z + 20.0)), 0.0, "and holds")
	sim.breach()
	sim.step(def.flood_rise * 0.5)
	assert_almost_eq(sim.reservoir_level(), BiomeGen.FULL * 0.5, 0.01, "it runs out as the valley fills")
	assert_almost_eq(sim.flood_level(), def.flood_depth * 0.5, 0.01, "rising")
	sim.step(def.flood_rise)
	assert_almost_eq(sim.flood_level(), def.flood_depth, 0.01, "full")
	assert_eq(sim.water_depth(Vector3(0.0, 0.0, BiomeGen.DAM_Z - 20.0)), 0.0, "the reservoir has run dry")
	assert_almost_eq(sim.move_mult(Vector3(0.0, 0.0, 0.0)), def.flood_move_mult, 0.01, "full depth slows most")
	var half: float = sim.move_mult(Vector3(0.0, def.flood_depth * 0.5, 0.0))
	assert_between(half, def.flood_move_mult + 0.01, 0.99, "shallower water slows less")
	assert_eq(sim.move_mult(Vector3(0.0, 30.0, 0.0)), 1.0, "a peak stays dry")


func test_mud_slows() -> void:
	var a: Array = _features(&"swamp")
	var def: BiomeDef = a[0]
	var sim := BiomeSim.new(def, a[3], 1)
	var m: Dictionary = a[3]["mud"][0]
	var p: Vector2 = m["pos"]
	assert_eq(sim.move_mult(Vector3(p.x, 0.0, p.y)), def.mud_move_mult, "in the mud")
	var out: Vector2 = p + Vector2(float(m["radius"]) + 200.0, 0.0)
	if not (a[3]["mud"] as Array).any(func(x: Dictionary) -> bool: return (x["pos"] as Vector2).distance_to(out) < float(x["radius"])):
		assert_eq(sim.move_mult(Vector3(out.x, 0.0, out.y)), 1.0, "firm ground")


func test_weather_follows_the_biome() -> void:
	var was: bool = WeatherManager.fixed
	WeatherManager.fixed = false
	var seen: Dictionary = {}
	for s: int in 60:
		var r := RandomNumberGenerator.new()
		r.seed = s
		WeatherManager.roll(r, BiomeDef.get_def(&"tundra"))
		assert_eq(WeatherManager.season, &"winter", "the tundra is always winter")
		r.seed = s
		WeatherManager.roll(r, BiomeDef.get_def(&"desert"))
		seen[WeatherManager.weather] = true
		assert_ne(WeatherManager.weather, &"snow")
		r.seed = s
		WeatherManager.roll(r, BiomeDef.get_def(&"city"))
		assert_ne(WeatherManager.weather, &"sandstorm", "no sandstorms in the city")
	assert_true(seen.has(&"sandstorm"), "the desert has sandstorms")
	WeatherManager.roll(RandomNumberGenerator.new(), BiomeDef.get_def(&"swamp"))
	assert_gt(WeatherManager.moisture, 0.39, "the swamp is wet")
	WeatherManager.biome = null
	WeatherManager.fixed = was


func test_nodes_get_biomes() -> void:
	var seen: Dictionary = {}
	for s: int in 60:
		var map: RunMap = RunMap.generate(s)
		var again: RunMap = RunMap.generate(s)
		for i: int in map.nodes.size():
			var n: RunMap.MapNode = map.nodes[i]
			seen[n.biome] = true
			assert_eq(n.biome, again.nodes[i].biome)
			assert_true(BiomeDef.get_def(n.biome).regions.has(n.region), "a biome its region allows")
	assert_eq(seen.size(), BiomeDef.all().size(), "every biome turns up")


func test_swamp_monsters_ambush() -> void:
	var city: int = 0
	var swamp: int = 0
	for s: int in 120:
		city += int(MonsterGenerator.generate(s, 1, 0, &"city").traits.has(&"ambusher"))
		swamp += int(MonsterGenerator.generate(s, 1, 0, &"swamp").traits.has(&"ambusher"))
	assert_gt(swamp, city * 2, "ambushers favoured in the swamp (%d vs %d)" % [swamp, city])


func test_no_flood_no_water() -> void:
	var a: Array = _features(&"dam")
	var sim := BiomeSim.new(a[0] as BiomeDef, a[3], 1)
	assert_eq(sim.move_mult(Vector3(0.0, -0.5, 0.0)), 1.0, "feet a little under the ground line are not under water")
