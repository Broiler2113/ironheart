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


func test_wipe_clears_films_and_leaves_blood_streaks() -> void:
	var g := GlassState.new()
	g.splatter(&"blood", 0.6)
	g.splatter(&"acid", 0.7)
	g.splatter(&"acid", 0.7)
	g.splatter(&"dirt", 0.3)
	g.splatter(&"dust", 0.5)
	assert_eq(g.acid, 1.0, "films clamp at 1")
	assert_true(g.start_wipe())
	assert_false(g.start_wipe(), "one sweep at a time")
	g.tick(GlassState.WIPE_TIME * 0.5)
	assert_false(g.is_clean(), "still sweeping")
	g.tick(GlassState.WIPE_TIME * 0.6)
	assert_true(g.is_clean())
	assert_eq(g.wipe, -1.0)
	assert_almost_eq(g.streaks, 0.6 * GlassState.BLOOD_RESIDUE, 0.001)
	assert_true(g.splats.is_empty(), "the wipe takes the splats")
	assert_true(g.start_wipe(), "can wipe again")


func test_blood_lands_as_ageing_splats() -> void:
	var g := GlassState.new()
	g.splatter(&"blood", 0.5)
	assert_eq(g.splats.size(), 3, "more blood, more splats")
	for s: Vector4 in g.splats:
		assert_true(s.x > 0.0 and s.x < 1.0 and s.y > 0.0 and s.y < 1.0, "on the glass")
		assert_true(s.w >= 0.0 and s.w < GlassState.SPLAT_CELLS, "an atlas cell")
	g.tick(5.0)
	assert_eq(g.splat_ages()[0], 5.0, "ages drive the runs and drying in the shader")
	for i: int in 20:
		g.splatter(&"blood", 0.5)
	assert_eq(g.splats.size(), GlassState.MAX_SPLATS, "the smallest give way")
	assert_eq(g.splat_born.size(), g.splats.size())
	assert_eq(g.splat_ways.size(), g.splats.size())


func test_a_wipe_leaves_what_lands_behind_the_blade() -> void:
	var g := GlassState.new()
	g.land(0, Vector2(0.9, 0.5), Vector3(0.0, 0.0, 1.0), 0.3)
	g.start_wipe()  # it starts on the right and comes back there last
	g.tick(GlassState.WIPE_TIME * 0.6)
	var before: int = g.splats.size()
	g.land(0, Vector2(0.1, 0.5), Vector3(0.0, 0.0, 1.0), 0.3)
	var new: int = g.splats.size() - before
	g.tick(GlassState.WIPE_TIME * 0.45)
	assert_eq(g.wipe, -1.0)
	assert_eq(g.splats.size(), new, "the blade had passed the left side when it landed")
	assert_gt(g.blood, 0.0)
	assert_lt(g.splats[0].x, 0.2)


func test_acid_and_dirt_splat_as_their_own_kind() -> void:
	var g := GlassState.new()
	g.splatter(&"acid", 0.3)
	g.splatter(&"dirt", 0.1)
	g.splatter(&"dust", 0.5)
	var kinds: Array = g.splats.map(func(s: Vector4) -> StringName: return GlassState.SPLAT_KINDS[floori(s.w / float(GlassState.SPLAT_CELLS))])
	assert_eq(kinds, [&"acid", &"acid", &"dirt"], "dust is a film alone")
	g.splatter(&"blood", 0.4)
	assert_eq(g.splats.size(), 6)
	g.wash()
	assert_eq(g.splats.size(), 3, "gore Off takes the blood alone")
	assert_eq(g.blood, 0.0)
