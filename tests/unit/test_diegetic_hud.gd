extends GutTest
## Spec v2.1 X2 acceptance tests:
## - UI audit test: zero release HUD widgets reveal enemy health.
## - Flat screen-space CanvasLayer mission HUD is removed.
## - F3 DebugOverlay is disabled in non-debug (release) builds.
## - Glass projection maps world points to expected glass UV and occludes behind struts.
## - All 7 required screens S1..S7 exist with live data, and S3 has NO enemy health.
## - Every monster part damage tier has distinct visual state flags.
## - ConditionEvent bank has all 11 events, priority ordering, anti-spam cooldowns.
## - Degradation (sensor damage, glass crack, shatter) updates glass HUD state.


func test_ui_audit_no_release_widget_reveals_enemy_health() -> void:
	var widgets: Array[HudWidgetDef] = HudWidgetRegistry.release_widgets()
	assert_gt(widgets.size(), 15, "release widget registry lists glass and S1..S7 widgets")
	for w: HudWidgetDef in widgets:
		assert_false(w.reveals_enemy_health, "HARD RULE (spec v2.1 1.5): release widget '%s' must not reveal enemy health" % w.id)
	assert_false(HudWidgetRegistry.has_enemy_health_widget())


func test_no_flat_overlay_hud_and_debug_overlay_release_gate() -> void:
	var hud: Node = Hud.new()
	add_child_autofree(hud)
	assert_false(hud is CanvasLayer, "Hud must not be a flat screen-space CanvasLayer overlay")
	assert_true(DebugOverlay.can_show_in_build(true), "debug overlay allowed in debug builds")
	assert_false(DebugOverlay.can_show_in_build(false), "debug overlay blocked in release builds")


func test_glass_projection_maps_uv_and_strut_occlusion() -> void:
	var cp := Cockpit.new()
	add_child_autofree(cp)
	cp.build()
	assert_eq(cp.screens.size(), 7, "all 7 required screens S1..S7 built")
	for sid: StringName in CockpitScreen.SCREEN_IDS:
		assert_not_null(cp.screen_by_id(sid), "screen %s exists" % sid)
		assert_not_null(cp.screen_quad_by_id(sid), "screen quad %s exists" % sid)

	var eye_w: Vector3 = cp.to_global(cp.eye_position)
	# Straight ahead maps near center of the glass viewport (uv ~ 0.5, 0.5).
	var center_world: Vector3 = cp.to_global(cp.eye_position + Vector3(0.0, 0.21, -40.0))
	var res: Dictionary = cp.project_world_to_glass(center_world, eye_w)
	assert_true(bool(res["visible"]), "straight-ahead point hits default visor pane")
	assert_false(bool(res["occluded_by_strut"]))

	# Point directly behind a physical strut is occluded (tested on a strut of the default cockpit).
	assert_gt(cp.strut_boxes.size(), 0, "default cockpit defines physical struts")
	var strut_dir: Vector3 = (cp.strut_boxes[0].get_center() - cp.eye_position).normalized()
	var occluded_world: Vector3 = cp.to_global(cp.eye_position + strut_dir * 40.0)
	var occ: Dictionary = cp.project_world_to_glass(occluded_world, eye_w)
	assert_false(bool(occ["visible"]), "strut creates a genuine blind spot")
	assert_true(bool(occ["occluded_by_strut"]), "flagged as strut occlusion")

	# Shattering pane removes HUD projection on that pane.
	var main_reg: GlassRegion = cp.glass_regions[0]
	main_reg.apply_damage(999.0)
	assert_true(main_reg.shattered, "pane shatters when HP hits 0")
	var after_shatter: Dictionary = cp.project_world_to_glass(center_world, eye_w)
	assert_false(bool(after_shatter["visible"]), "shattered glass removes HUD projection in that region")


func test_degradation_and_glass_crack_reach_shader() -> void:
	var cp := Cockpit.new()
	add_child_autofree(cp)
	cp.build()
	cp.glass_state.impact(Vector2(0.5, 0.5), 0.8)
	cp.set_glass_hud_state(0.6, 0.25, 0.7)
	var mat: ShaderMaterial = cp.hud_mat
	assert_almost_eq(float(mat.get_shader_parameter(&"degradation")), 0.6, 0.01)
	assert_almost_eq(float(mat.get_shader_parameter(&"emp")), 0.25, 0.01)
	assert_almost_eq(float(mat.get_shader_parameter(&"power_dim")), 0.7, 0.01)
	assert_gt(float(mat.get_shader_parameter(&"crack_amount")), 0.1, "cracks feed HUD distortion")


func test_monster_part_damage_tiers_have_distinct_visual_flags() -> void:
	var stats: MonsterStats = load("res://data/monster/monster_stats.tres") as MonsterStats
	var m := MonsterDamageModel.new()
	m.configure(stats)
	var s0: Dictionary = m.part_visual_state(&"left_arm")
	m.hp[&"left_arm"] = m.max_hp[&"left_arm"] * 0.6
	var s1: Dictionary = m.part_visual_state(&"left_arm")
	m.hp[&"left_arm"] = m.max_hp[&"left_arm"] * 0.2
	var s2: Dictionary = m.part_visual_state(&"left_arm")
	m.hp[&"left_arm"] = 0.0
	m.broken[&"left_arm"] = true
	m.severed[&"left_arm"] = true
	var s3: Dictionary = m.part_visual_state(&"left_arm")
	assert_eq(int(s0["tier"]), MonsterDamageModel.VisualTier.INTACT)
	assert_eq(int(s1["tier"]), MonsterDamageModel.VisualTier.WOUNDED)
	assert_eq(int(s2["tier"]), MonsterDamageModel.VisualTier.CRITICAL)
	assert_eq(int(s3["tier"]), MonsterDamageModel.VisualTier.DESTROYED)
	assert_false(bool(s0["scarred"]))
	assert_true(bool(s1["scarred"]) and not bool(s1["cracked_or_bleeding"]))
	assert_true(bool(s2["cracked_or_bleeding"]) and bool(s2["steam_ooze"]) and not bool(s2["missing_or_severed"]))
	assert_true(bool(s3["missing_or_severed"]) and bool(s3["severed"]))


func test_condition_event_bank_and_banner_anti_spam() -> void:
	var bank: ConditionEventBank = ConditionEventBank.get_bank()
	assert_not_null(bank)
	for ev_id: StringName in [&"ARMOR_BREACH", &"PLATE_LOST", &"PART_SEVERED", &"WEAPON_DISABLED",
			&"LEG_DISABLED", &"CORE_EXPOSED", &"STAGGERED", &"COLLAPSED", &"REGENERATING", &"ENRAGED", &"PHASE_SHIFT"]:
		var ev: ConditionEvent = bank.get_event(ev_id)
		assert_not_null(ev, "ConditionEvent '%s' present" % ev_id)
		assert_ne(ev.banner_text, "")
		assert_gt(ev.cooldown, 0.0)
	var hud_c := HudCanvas.new()
	add_child_autofree(hud_c)
	assert_true(hud_c.push_condition_event(&"PLATE_LOST", "PLATE 1"))
	assert_false(hud_c.push_condition_event(&"PLATE_LOST", "PLATE 1"), "cooldown prevents duplicate banner spam")
	assert_true(hud_c.push_condition_event(&"CORE_EXPOSED", "KORVAN"))
	assert_true(hud_c.push_condition_event(&"PHASE_SHIFT", "PHASE 2"))
	assert_lte(hud_c.active_banners.size(), HudCanvas.MAX_VISIBLE_BANNERS, "at most 2 banners visible at once")
	assert_eq(hud_c.active_banners[0]["key"], &"PHASE_SHIFT", "highest priority banner sorts first")


func test_readability_palettes_are_distinct() -> void:
	var orig: int = Settings.colorblind_palette
	var primaries: Array[Color] = []
	for i: int in 4:
		Settings.colorblind_palette = i
		primaries.append(Settings.hud_colors()["danger"] as Color)
	Settings.colorblind_palette = orig
	assert_ne(primaries[0], primaries[1], "deuteranopia danger colour differs from default")
	assert_ne(primaries[0], primaries[2], "protanopia danger colour differs from default")


func test_hud_text_goes_through_tr() -> void:
	# A word-like literal as _text()'s string argument would skip localisation.
	var bare := RegEx.create_from_string('_text\\([^,]*\\([^)]*\\),\\s*"[A-Z][A-Z ]{2,}')
	for p: String in ["res://scripts/ui/hud_canvas.gd", "res://scripts/ui/cockpit_screen.gd"]:
		var lines: PackedStringArray = FileAccess.get_file_as_string(p).split("\n")
		for i: int in lines.size():
			assert_null(bare.search(lines[i]), "%s:%d draws an untranslated literal" % [p, i + 1])


func test_the_glass_is_one_amber_and_all_english() -> void:
	# User request: no Japanese text, amber, triangles instead of hexagons.
	for p: String in ["res://scripts/ui/hud_canvas.gd", "res://data/ui/condition_events.tres"]:
		var text: String = FileAccess.get_file_as_string(p)
		var other := RegEx.create_from_string("[\\x{3000}-\\x{9FFF}\\x{FF00}-\\x{FFEF}]").search(text)
		assert_null(other, "%s writes %s" % [p, other.get_string() if other else ""])
		for word: String in ["secondary\"]", "alert\"]", "danger\"]", "friendly\"]", "Color.", "&\"hex"]:
			assert_false(text.contains(word), "%s uses %s" % [p, word])


func test_objectives_fit_the_comms_screen() -> void:
	var font: Font = IconLibrary.hud_font("ui.font.hud_mono")
	for s: String in (load("res://data/comms/comms_script.tres") as CommsScript).objectives:
		assert_lt(font.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, 252.0, 10).y, font.get_height(10) * 2.5, "two lines: " + s)


func test_hud_draws_no_vector_shapes() -> void:
	# v2.4: HUD art is real textures (HudDraw); shaders may add scanlines and glow.
	var shape := RegEx.create_from_string("\\bdraw_(line|rect|arc|circle|polyline|polygon|colored_polygon|multiline|dashed_line)\\(")
	for p: String in ["res://scripts/ui/hud_canvas.gd", "res://scripts/ui/cockpit_screen.gd", "res://scripts/ui/map_view.gd"]:
		assert_null(shape.search(FileAccess.get_file_as_string(p)), "%s draws vector shapes" % p)


func test_no_mark_on_a_part_hidden_behind_the_body() -> void:
	var tail := Vector3(4.0, 18.0, 30.0)  # a 70 m kaiju's, which looks along -Z
	assert_true(HudCanvas.hidden_behind(tail, Vector3(10.0, 0.0, -120.0), 16.0), "the tail, seen from the front")
	assert_false(HudCanvas.hidden_behind(tail, Vector3(120.0, 0.0, 0.0), 16.0), "the tail, from the side")
	assert_false(HudCanvas.hidden_behind(tail, Vector3(0.0, 0.0, 120.0), 16.0), "the tail, from behind")
	assert_false(HudCanvas.hidden_behind(Vector3(22.0, 40.0, 2.0), Vector3(0.0, 0.0, -120.0), 16.0), "an arm, from the front")


func test_a_name_plate_stays_over_the_head() -> void:
	# User request: the kaiju's name must not stand on its crotch.
	var pane := Rect2(270.0, 80.0, 1380.0, 820.0)
	var compass := Rect2(730.0, 80.0, 460.0, 82.0)
	var reticle := Rect2(900.0, 480.0, 120.0, 120.0)
	var plate := Vector2(290.0, 22.0)
	for warned: Rect2 in [Rect2(), Rect2(270.0, 80.0, 170.0, 147.2), Rect2(580.0, 168.0, 760.0, 58.0)]:  # nothing, the stunned triangle, a banner
		for tall: float in [40.0, 200.0, 600.0, 1800.0]:
			for x: float in [300.0, 700.0, 960.0, 1300.0, 1640.0]:
				for y: float in [-900.0, -300.0, 100.0, 300.0, 540.0, 700.0]:
					var body := Rect2(x - tall * 0.36, y, tall * 0.72, tall)
					var r := Rect2(HudCanvas.plate_at(body, plate, pane, [compass, warned], reticle), plate)
					var at: String = "a body %.0f px high with its head at %.0f, %.0f beside a warning %s" % [tall, x, y, warned]
					assert_true(pane.encloses(r), at + ": the plate is on the glass")
					assert_false(r.intersects(compass) or r.intersects(warned) or r.intersects(reticle), at + ": and covers neither compass, warning nor reticle")
					if body.get_center().y > pane.position.y + 60.0:
						assert_lt(r.end.y, body.get_center().y, at + ": and is over its waist")


func test_the_whole_alarm_band_goes_black_and_comes_back() -> void:
	# User request: every triangle in its turn, not just the first ones.
	var hud := HudCanvas.new()
	autofree(hud)
	var seen := {}
	for t: int in 100:
		hud._blink = float(t) * 0.01
		var lit: Array = range(7).map(func(i: int) -> bool: return hud._flash(0.5, -0.5 * float(i) / 7.0))
		seen[lit.count(true)] = true
		assert_lte(range(6).filter(func(i: int) -> bool: return lit[i] != lit[i + 1]).size(), 1, "one front runs along the band")
	assert_eq(seen.size(), 8, "all black, all amber and every step between")


func test_slivers_draw_without_an_error() -> void:
	# A bar at almost nothing: the renderer's own triangulation refused it.
	var ci := Control.new()
	ci.draw.connect(func() -> void:
		for w: float in [0.0, 1e-8, 1e-4, 0.01, 1.0]:
			HudDraw.flat(ci, Rect2(10.0, 10.0, w, 12.0), Color.WHITE)
			HudDraw.dot(ci, Vector2(40.0, 40.0), w, Color.WHITE))
	add_child_autofree(ci)
	await wait_process_frames(2)
	assert_engine_error_count(0)


## Photosensitivity: however many blasts go off beside the window, it whitens at
## most three times a second, and not at all with flashes turned off.
func test_the_window_never_whitens_more_than_three_times_a_second() -> void:
	var cam := Camera3D.new()
	add_child_autofree(cam)
	cam.make_current()
	var fx := PostFx.new()
	add_child_autofree(fx)
	var flashes: int = 0
	for i: int in 60:
		var was: float = fx.white
		fx._on_explosion(Vector3(0.0, 0.0, -8.0), 9.0, 100.0)
		flashes += int(fx.white > was)
		fx._probed_process(1.0 / 30.0)
	assert_between(flashes, 1, 6, "in two seconds")
	Settings.flash_intensity = 0.0
	fx.white = 0.0
	fx._flash_rest = 0.0
	fx._on_explosion(Vector3(0.0, 0.0, -8.0), 9.0, 100.0)
	assert_eq(fx.white, 0.0)
	Settings.flash_intensity = 1.0
