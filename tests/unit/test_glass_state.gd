extends GutTest
## What lies on the windshield and what gets it off (spec v2.5 2).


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
	_run(g, 0.5)
	assert_gt(g.acid, 0.0)
	assert_gt(g.blood, 0.0)
	assert_true(g.start_wipe())
	assert_false(g.start_wipe(), "one sweep at a time")
	_run(g, GlassState.WIPE_TIME * 0.3)
	assert_gt(g.film.covered() + g.film.covered(-1, GlassFilm.Fluid.ACID), 0.0, "still sweeping")
	_run(g, GlassState.WIPE_TIME * 0.8)
	assert_eq(g.wipe, -1.0)
	assert_almost_eq(g.film.covered(0) + g.film.covered(0, GlassFilm.Fluid.ACID), 0.0, 0.02, "all of it was fresh")
	g.wash()
	_drop(g, Vector2(1.0, 1.0), 0.02)
	var lay: float = g.film.covered()
	_run(g, GlassFilm.DRIES.y + 1.0)
	assert_gt(g.film.covered(), lay * 0.9, "it stays")
	assert_true(g.start_wipe())
	_run(g, GlassState.WIPE_TIME * 1.1)
	assert_gt(g.film.covered(), lay * 0.9, "the dry blade does not get dried blood off")
	assert_true(g.spray())
	assert_false(g.spray(), "one at a time")
	_run(g, GlassState.WIPE_TIME * 3.0)
	assert_eq(g.wipe, -1.0)
	assert_eq(g.sprays, GlassState.TANK - 1)
	assert_almost_eq(g.film.covered(), 0.0, 0.0001, "nothing is left after that")


## What each condition does under each control (spec v2.5 2.2).
func test_every_condition_has_its_own_cure() -> void:
	for id: StringName in GlassState.COATS:
		if id == &"smear" or id == &"water":
			continue
		var dry := GlassState.new()
		var wet := GlassState.new()
		for g: GlassState in [dry, wet]:
			g.add(GlassState.COATS.find(id) as GlassState.Coat, 0.8)
		dry.start_wipe()
		wet.spray()
		_run(dry, GlassState.WIPE_TIME * 1.1)
		_run(wet, GlassState.WIPE_TIME * 2.2)
		var at: int = GlassState.COATS.find(id)
		assert_lt(dry.coats[at].y, 0.8, "a dry blade takes some %s" % id)
		assert_lte(wet.coats[at].y, dry.coats[at].y, "the washer more of the %s" % id)
		assert_lt(wet.coats[at].y, 0.12)
		assert_gte(dry.coats[at].x, 0.8, "and none of it from where no blade goes")
		if id != &"snow":
			assert_gt(dry.coats[GlassState.Coat.SMEAR].y, wet.coats[GlassState.Coat.SMEAR].y, "dry it smears the %s" % id)
	var iced := GlassState.new()
	iced.frost = 0.6
	iced.fog = 0.5
	iced.spray()
	_run(iced, GlassState.WIPE_TIME * 2.2)
	assert_eq(iced.frost, 0.6, "no blade gets frost off")
	iced.turn_heating(GlassState.Heating.HIGH)
	for i: int in 240:
		iced.weather(1.0 / 30.0, 0.0, 0.9, 0.0, 0.0, 0.4)
	assert_almost_eq(iced.frost, 0.0, 0.01, "the heating does, against a blizzard")
	assert_almost_eq(iced.fog, 0.0, 0.01, "and dries the breath")


func test_grit_scratches_and_wears_the_wipers() -> void:
	var g := GlassState.new()
	watch_signals(g)
	for i: int in 40:
		g.add(GlassState.Coat.DUST, 1.0)
		g.start_wipe()
		_run(g, GlassState.WIPE_TIME * 1.1)
	assert_gt(g.scratches, 0.1)
	assert_lt(g.rubber, 1.0)
	var clean := GlassState.new()
	for i: int in 10:
		clean.add(GlassState.Coat.DUST, 1.0)
		clean.spray()
		_run(clean, GlassState.WIPE_TIME * 2.2)
	assert_eq(clean.scratches, 0.0, "the washer does it safely")
	g.strike_wiper(1.0)
	assert_signal_emitted_with_parameters(g, "warned", [&"wiper_broken"])
	assert_false(g.start_wipe(), "a broken arm hangs")


func test_acid_left_alone_etches_for_good_and_the_repair_bay_mends_it() -> void:
	var g := GlassState.new()
	watch_signals(g)
	_drop(g, Vector2(1.7, 1.0), 0.05)
	for c: int in g.film.panes[0].cover.size():
		g.film.panes[0].lay(c, g.film.panes[0].cover[c], GlassFilm.Fluid.ACID)
	_run(g, GlassState.ETCH_AFTER + 30.0)
	assert_signal_emitted_with_parameters(g, "warned", [&"acid_etching"])
	assert_gt(g.etches.size(), 0)
	g.impact(Vector2(0.2, 0.2), 0.7)
	g.scratches = 0.4
	var next := GlassState.new()
	next.from_dict(JSON.parse_string(JSON.stringify(g.to_dict())) as Dictionary)
	assert_eq(next.etches.size(), g.etches.size(), "it goes on to the next mission")
	assert_eq(next.cracks.size(), 1)
	assert_almost_eq(next.scratches, 0.4, 0.001)
	assert_true(next.is_clean(), "the dirt does not")
	assert_gt(GlassState.wear(next.to_dict()), 0.1)
	next.mend()
	assert_eq(GlassState.wear(next.to_dict()), 0.0)


func test_something_is_always_left_to_see_through() -> void:
	var g := GlassState.new()
	for i: int in GlassState.COATS.size():
		g.add(i as GlassState.Coat, 1.0)
	g.frost = 1.0
	g.fog = 1.0
	for i: int in 60:
		g.splatter(&"blood", 1.0)
		g.tick(1.0 / 30.0)
	assert_lte(g.hidden(), GlassState.MOST_HIDDEN + 0.12)
	assert_lt(g.density(), 1.0, "the coats are drawn thinner")
	assert_eq(GlassState.new().density(), 1.0)


func test_the_dial_and_the_assistant_run_the_wipers() -> void:
	var g := GlassState.new()
	g.turn_dial(GlassState.Dial.HIGH)
	_run(g, 0.2)
	assert_gte(g.wipe, 0.0, "the dial sets them off")
	var helped := GlassState.new()
	helped.auto = 1.0
	helped.add(GlassState.Coat.DUST, 0.8)
	helped.frost = 0.5
	_run(helped, 6.0)
	assert_lt(helped.dust, 0.2, "the assistant washes")
	assert_eq(helped.heating, GlassState.Heating.HIGH)
	assert_lt(helped.sprays, GlassState.TANK)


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


## The arms lie along the lower edge, swing up to their own sides and back.
func test_a_wipe_leaves_what_lands_behind_the_blade() -> void:
	var g := GlassState.new()
	var film: GlassFilm.Pane = g.film.panes[0]
	var low := Vector2(film.size.x * 0.42, film.size.y * 0.93)
	var high := Vector2(film.size.x * 0.12, film.size.y * 0.35)
	assert_lt(film.round_at(low / film.size, 0).x, film.round_at(high / film.size, 0).x)
	g.start_wipe()
	_run(g, GlassState.WIPE_TIME * 0.75)
	_drop(g, high, 0.01)
	_drop(g, low, 0.01)
	_run(g, GlassState.WIPE_TIME * 0.4)
	assert_eq(g.wipe, -1.0)
	assert_gt(film.cover[film.cell(high)], 0.0, "the blade had come back past it when it landed")
	assert_eq(film.cover[film.cell(low)], 0.0)


func test_gore_off_washes_the_glass() -> void:
	var g := GlassState.new()
	g.splatter(&"blood", 0.6)
	_run(g, 0.3)
	g.wash()
	assert_almost_eq(g.blood, 0.0, 0.0001)
