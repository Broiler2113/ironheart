extends GutTest
## Windshield layer state: cracks, films and the wiper.


func test_impacts_add_cracks_and_grow_nearby_ones() -> void:
	var g := GlassState.new()
	g.impact(Vector2(0.3, 0.4), 0.4)
	assert_eq(g.cracks.size(), 1)
	assert_almost_eq(g.cracks[0].z, 0.4, 0.001)
	g.impact(Vector2(0.32, 0.41), 0.4)
	assert_eq(g.cracks.size(), 1, "a hit next to a crack grows it")
	assert_almost_eq(g.cracks[0].z, 0.6, 0.001)
	g.impact(Vector2(0.8, 0.2), 0.05)
	assert_eq(g.cracks.size(), 2)
	assert_almost_eq(g.cracks[1].z, 0.1, 0.001, "strength floor")


func test_cracks_are_capped_and_the_smallest_grows() -> void:
	var g := GlassState.new()
	for i: int in GlassState.MAX_CRACKS:
		g.impact(Vector2(0.05 + 0.11 * float(i), 0.5), 0.5 if i != 3 else 0.2)
	g.impact(Vector2(0.5, 0.05), 0.4)
	assert_eq(g.cracks.size(), GlassState.MAX_CRACKS)
	assert_almost_eq(g.cracks[3].z, 0.4, 0.001)


## One drop of `r` m radius at `at` (m from the top left), straight on.
func _drop(g: GlassState, at: Vector2, r: float) -> void:
	g.film._drop(0, at, Vector2.ZERO, 1.0, r, 0.3, 7, GlassFilm.Fluid.BLOOD)


func _run(g: GlassState, secs: float) -> void:
	for i: int in roundi(secs * 30.0):
		g.tick(1.0 / 30.0)


func test_the_ear_learns_how_hard_it_lands_and_what_drips_off() -> void:
	var g := GlassState.new()
	_drop(g, Vector2(1.0, 0.5), 0.004)
	var spray: float = g.film.struck[GlassFilm.Fluid.BLOOD]
	assert_gt(spray, 0.0)
	_drop(g, Vector2(2.0, 1.6), 0.08)
	assert_gt(g.film.struck[GlassFilm.Fluid.BLOOD] - spray, spray * 10.0, "a gout hits harder than spray")
	assert_eq(g.film.struck[GlassFilm.Fluid.MUD], 0.0)
	assert_eq(g.film.dripped, 0.0)
	_run(g, 6.0)
	assert_gt(g.film.dripped, 0.0, "and what runs down it drips off the edge")


func test_the_wiper_takes_what_is_fresh_and_the_washer_the_rest() -> void:
	var g := GlassState.new()
	for i: int in 8:
		_drop(g, Vector2(0.6 + 0.5 * i, 1.0), 0.006)
	g.splatter(&"acid", 0.5)
	g.splatter(&"dirt", 0.3)
	g.splatter(&"dust", 0.5)
	_run(g, 0.5)
	assert_gt(g.acid, 0.0)
	assert_gt(g.blood, 0.0)
	assert_true(g.start_wipe())
	_run(g, GlassState.WIPE_TIME * 0.5)
	assert_false(g.is_clean(), "still sweeping")
	_run(g, GlassState.WIPE_TIME * 0.6)
	assert_true(g.is_clean(), "all of it was fresh")
	assert_eq(g.wipe, -1.0)
	_drop(g, Vector2(1.0, 1.0), 0.02)
	var lay: float = g.film.covered()
	_run(g, GlassFilm.DRIES.y + 1.0)
	assert_gt(g.film.covered(), lay * 0.9, "it stays")
	assert_true(g.start_wipe())
	_run(g, GlassState.WIPE_TIME * 1.1)
	assert_gt(g.film.covered(), lay * 0.9, "the dry blade does not get dried blood off")
	assert_true(g.start_wipe())
	assert_true(g.start_wipe(), "pressed again it washes")
	assert_false(g.start_wipe(), "once")
	_run(g, GlassState.WIPE_TIME * 2.2)
	assert_eq(g.wipe, -1.0)
	assert_almost_eq(g.film.covered(), 0.0, 0.0001, "nothing is left after that")


func test_drops_join_and_run_down() -> void:
	var g := GlassState.new()
	var small: float = 0.004
	_drop(g, Vector2(1.0, 0.3), small)
	assert_eq(g.film.running(), 0, "a small drop stays where it hit")
	for i: int in 24:
		_drop(g, Vector2(1.0, 0.3), small)
	assert_eq(g.film.running(), 1, "many in one place become one that runs")
	var lowest: float = 0.3
	for i: int in 60:
		g.tick(1.0 / 30.0)
		for b: GlassFilm.Bead in g.film._beads:
			lowest = maxf(lowest, b.at.y)
	assert_gt(lowest, 0.4, "down (to %.2f m)" % lowest)
	assert_gt(g.film.covered(), 0.0, "and its trail stays")


func test_the_airflow_drives_it_up_and_out() -> void:
	var g := GlassState.new()
	g.film.panes[0].wind = Vector3(0.0, 0.0, 90.0)  # a dash straight ahead
	_drop(g, Vector2(3.6, 0.5), 0.03)
	assert_gt(g.film.running(), 0)
	var from: Vector2 = g.film._beads[0].at
	for i: int in 6:
		g.tick(1.0 / 30.0)
	if g.film.running() > 0:
		assert_lt(g.film._beads[0].at.y, from.y, "up")
		assert_gt(g.film._beads[0].at.x, from.x, "and away from the middle")


func test_a_storm_leaves_something_to_see_through() -> void:
	var g := GlassState.new()
	for i: int in 60:
		g.splatter(&"blood", 1.0)
		g.tick(1.0 / 30.0)
	_run(g, 1.0)
	assert_gt(g.film.covered(0), 0.35, "a storm coats the window (%.2f)" % g.film.covered(0))
	assert_lt(g.film.covered(0), GlassFilm.MOST + 0.1, "but not all of it (%.2f)" % g.film.covered(0))
	assert_lte(g.film.running(), GlassFilm.BEADS)


func test_a_wipe_leaves_what_lands_behind_the_blade() -> void:
	var g := GlassState.new()
	_drop(g, Vector2(4.3, 1.0), 0.01)
	g.start_wipe()  # it starts on the right and comes back there last
	_run(g, GlassState.WIPE_TIME * 0.75)
	_drop(g, Vector2(0.5, 1.0), 0.01)
	_run(g, GlassState.WIPE_TIME * 0.4)
	assert_eq(g.wipe, -1.0)
	var film: GlassFilm.Pane = g.film.panes[0]
	assert_gt(film.cover[film.cell(Vector2(0.5, 1.0))], 0.0, "the blade had passed the left side when it landed")
	assert_eq(film.cover[film.cell(Vector2(4.3, 1.0))], 0.0)


func test_gore_off_washes_the_glass() -> void:
	var g := GlassState.new()
	g.splatter(&"blood", 0.6)
	_run(g, 0.3)
	g.wash()
	assert_almost_eq(g.blood, 0.0, 0.0001)
