extends GutTest
## Spec v2 13.5-13.7: fire automaton, smoke grid, utility graph.

var layout: CityLayout


func before_each() -> void:
	layout = load("res://data/city/city_layout.tres") as CityLayout


func _fire(wind: Vector2, moisture: float) -> FireGrid:
	var f := FireGrid.new()
	f.setup(Vector2.ZERO, Vector2(200.0, 200.0), 4.0, layout, 7)
	f.set_fuel(StreetPlan.corners(Rect2(0.0, 0.0, 200.0, 200.0)), 0.9)
	f.set_moisture(StreetPlan.corners(Rect2(0.0, 0.0, 200.0, 200.0)), moisture)
	f.wind = wind
	return f


func _burn(f: FireGrid, seconds: float) -> void:
	var t: float = 0.0
	while t < seconds:
		f.step(0.25)
		t += 0.25


func _reach(f: FireGrid, dir: Vector2) -> float:
	var best: float = 0.0
	for i: int in f.state.size():
		if f.state[i] != FireGrid.State.UNBURNT:
			best = maxf(best, (f.center(i) - Vector2(100.0, 100.0)).dot(dir))
	return best


func test_fire_spreads_and_burns_out() -> void:
	var f := _fire(Vector2.ZERO, 0.0)
	assert_true(f.ignite(Vector2(100.0, 100.0)))
	_burn(f, 20.0)
	assert_gt(f.burning.size(), 4, "spreads")
	_burn(f, 400.0)
	assert_eq(f.burning.size(), 0, "burns out")
	assert_eq(f.state[f.index(Vector2(100.0, 100.0))], FireGrid.State.BURNT)


func test_fire_leans_downwind() -> void:
	var f := _fire(Vector2(8.0, 0.0), 0.0)
	f.ember_chance = 0.0
	f.ignite(Vector2(100.0, 100.0))
	_burn(f, 40.0)
	assert_gt(_reach(f, Vector2.RIGHT), _reach(f, Vector2.LEFT) + 8.0)


func test_embers_past_the_edge_go_nowhere() -> void:
	for wind: Vector2 in [Vector2(9.0, 4.0), Vector2(-4.0, -9.0)]:
		var f := _fire(wind, 0.0)
		f.ember_chance = 1.0
		for x: float in [2.0, 100.0, 198.0]:
			for z: float in [2.0, 100.0, 198.0]:
				f.ignite(Vector2(x, z))
		_burn(f, 40.0)  # an index outside the grid is an engine error, which fails the test
		assert_gt(f.state.count(FireGrid.State.BURNT), 100)


func test_moisture_slows_fire() -> void:
	var dry := _fire(Vector2.ZERO, 0.0)
	var wet := _fire(Vector2.ZERO, 0.8)
	dry.ignite(Vector2(100.0, 100.0))
	wet.ignite(Vector2(100.0, 100.0))
	_burn(dry, 30.0)
	_burn(wet, 30.0)
	assert_gt(wet.state.count(FireGrid.State.UNBURNT), dry.state.count(FireGrid.State.UNBURNT))


func test_firebreak_stops_fire() -> void:
	var f := _fire(Vector2.ZERO, 0.0)
	f.ember_chance = 0.0
	f.set_fuel(StreetPlan.corners(Rect2(120.0, 0.0, 12.0, 200.0)), 0.0)
	f.ignite(Vector2(100.0, 100.0))
	_burn(f, 600.0)
	assert_eq(f.state[f.index(Vector2(150.0, 100.0))], FireGrid.State.UNBURNT)
	assert_eq(f.state[f.index(Vector2(116.0, 100.0))], FireGrid.State.BURNT)


func test_nothing_burns_without_fuel() -> void:
	var f := _fire(Vector2.ZERO, 0.0)
	f.set_fuel(StreetPlan.corners(Rect2(0.0, 0.0, 200.0, 200.0)), 0.0)
	assert_false(f.ignite(Vector2(100.0, 100.0)))


func test_smoke_drifts_and_fades() -> void:
	var s := SmokeGrid.new()
	s.setup(Vector2.ZERO, Vector2(240.0, 240.0), 12.0, 0.9)
	s.wind = Vector2(6.0, 0.0)
	s.add(Vector2(60.0, 120.0), 1.0)
	var start: float = s.sample(Vector2(66.0, 126.0))
	for i: int in 40:
		s.step(0.25)
	assert_gt(s.sample(Vector2(126.0, 126.0)), s.sample(Vector2(6.0, 126.0)), "carried downwind")
	var total: float = 0.0
	for d: float in s.density:
		total += d
	assert_lt(total, start, "thins out")


func test_smoke_along() -> void:
	var s := SmokeGrid.new()
	s.setup(Vector2.ZERO, Vector2(240.0, 240.0), 12.0, 1.0)
	assert_eq(s.along(Vector2(10.0, 10.0), Vector2(200.0, 200.0)), 0.0)
	for x: int in 20:
		s.add(Vector2(6.0 + 12.0 * float(x), 120.0), 1.0)
	assert_almost_eq(s.along(Vector2(30.0, 126.0), Vector2(210.0, 126.0)), 180.0, 1.0)
	assert_lt(s.along(Vector2(30.0, 30.0), Vector2(210.0, 30.0)), 1.0)


func test_smoke_step_on_a_1km_arena_only_visits_the_plume() -> void:
	var s := SmokeGrid.new()
	s.setup(Vector2(-680.0, -680.0), Vector2(1360.0, 1360.0), 12.0, 0.9)
	s.add(Vector2(0.0, 0.0), 1.0)
	s.step(0.25)
	assert_gt(s.active_count(), 0)
	assert_lt(s.last_step_cells, 2000, "the other ~13k cells are skipped")
	assert_gt(s.sample(Vector2(0.0, 0.0)), 0.0)
	for i: int in 300:
		s.step(0.25)
	assert_eq(s.active_count(), 0, "the plume eventually clears")
	assert_eq(s.along(Vector2(-500.0, 0.0), Vector2(500.0, 0.0)), 0.0)


func test_cutting_a_substation_darkens_downstream_only() -> void:
	# Plant at x=0; substation A at 100 feeds substation B at 300 (MST).
	var subs := PackedVector2Array([Vector2(100.0, 0.0), Vector2(300.0, 0.0)])
	var districts := PackedVector2Array([Vector2(110.0, 20.0), Vector2(310.0, 20.0)])
	var g := UtilityGraph.build(Vector2.ZERO, subs, districts, PackedVector2Array(), 250.0)
	var b: int = g.nearest(UtilityGraph.Kind.SUBSTATION, Vector2(300.0, 0.0))
	var a: int = g.nearest(UtilityGraph.Kind.SUBSTATION, Vector2(100.0, 0.0))
	var far: int = g.nearest(UtilityGraph.Kind.DISTRICT, Vector2(310.0, 20.0))
	var near: int = g.nearest(UtilityGraph.Kind.DISTRICT, Vector2(110.0, 20.0))
	assert_eq(Array(g.cut_node(b)), [far])
	assert_eq(Array(g.cut_node(a)), [near], "the rest goes with the upstream one")
	assert_eq(Array(g.cut_node(a)), [], "already dark")


func test_far_districts_hang_off_the_plant() -> void:
	var g := UtilityGraph.build(Vector2.ZERO, PackedVector2Array([Vector2(100.0, 0.0)]),
		PackedVector2Array([Vector2(500.0, 0.0)]), PackedVector2Array(), 250.0)
	assert_eq(Array(g.cut_node(g.nearest(UtilityGraph.Kind.SUBSTATION, Vector2.ZERO))), [])


func test_gas_chain_hops() -> void:
	var gas := PackedVector2Array([Vector2(100.0, 0.0), Vector2(200.0, 0.0), Vector2(300.0, 0.0)])
	var g := UtilityGraph.build(Vector2.ZERO, PackedVector2Array(), PackedVector2Array(), gas, 250.0)
	var mid: int = g.nearest(UtilityGraph.Kind.GAS, Vector2(200.0, 0.0))
	var chain: Array = Array(g.gas_chain(mid, 1))
	chain.sort()
	var want: Array = [g.nearest(UtilityGraph.Kind.GAS, Vector2(100.0, 0.0)), g.nearest(UtilityGraph.Kind.GAS, Vector2(300.0, 0.0))]
	want.sort()
	assert_eq(chain, want)
	assert_eq(g.gas_chain(mid, 2).size(), 3, "two hops reach the main's root too")
	assert_true(g.powered()[mid] == 0, "gas is not power")
