extends GutTest
## Asset Pass QA suite (Asset Spec Sections 4.3, 7.1, 7.2, 10, 11, 13 A0):
## - Manifest completeness, required fields, approval states, and Tier 3 license blocking.
## - ContentRegistry loads all v2 + v2.1 slots including cockpits, enemy_mechs,
##   hud_widgets, and impact_profiles; every slot resolves to an existing file.
## - Real slots must reference valid manifest entries.
## - Look-dev scenes instantiate cleanly without leaks.
## - Gore Off still suppresses organic gore VFX, and telegraph audio cues exist.

const TIER3_BLOCKED: PackedStringArray = [
	"CC-BY-NC", "CC-BY-ND", "CC-BY-SA", "GPL", "AGPL", "LGPL",
	"TIER3", "EDITORIAL", "UNKNOWN", "ALL RIGHTS RESERVED",
]


func test_manifest_schema_license_policy_and_file_coverage() -> void:
	assert_true(FileAccess.file_exists(ContentRegistry.MANIFEST_PATH), "ASSET_MANIFEST.json exists")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ContentRegistry.MANIFEST_PATH))
	assert_true(parsed is Dictionary, "ASSET_MANIFEST.json parses cleanly")
	var manifest: Dictionary = parsed as Dictionary
	var allow_nc: bool = bool(manifest.get("allow_noncommercial", false))
	var entries: Array = manifest.get("entries", []) as Array
	var covered: Dictionary = {}

	for item: Variant in entries:
		assert_true(item is Dictionary)
		var e: Dictionary = item as Dictionary
		var eid: String = str(e.get("id", ""))
		assert_ne(eid, "", "manifest entry has id")
		assert_true(str(e.get("source_url", "")).begins_with("http"), "%s has source_url" % eid)
		assert_true(str(e.get("license_url", "")).begins_with("http"), "%s has license_url" % eid)
		assert_ne(str(e.get("sha256", "")), "", "%s has sha256" % eid)
		assert_true(["proposed", "approved", "shipping"].has(str(e.get("approval", ""))),
			"%s has valid approval state" % eid)
		var lic: String = str(e.get("license", "")).to_upper()
		for bad: String in TIER3_BLOCKED:
			if lic.contains(bad):
				var nc_ok: bool = allow_nc and bad == "CC-BY-NC" and not lic.contains("ND") and not lic.contains("SA")
				assert_true(nc_ok, "%s uses blocked Tier 3 license '%s'" % [eid, lic])
		for lp: Variant in e.get("local_paths", []) as Array:
			var p: String = str(lp)
			var norm: String = p if p.begins_with("res://") else "res://" + p.trim_prefix("/")
			covered[norm] = true
			assert_true(FileAccess.file_exists(norm), "manifest '%s' local path exists: %s" % [eid, norm])

	# Every asset file under res://assets/ (excluding _inbox, _source, _review, meta) must be in manifest.
	var uncovered: Array[String] = []
	_scan_assets("res://assets", covered, uncovered)
	assert_eq(uncovered.size(), 0, "assets uncovered by ASSET_MANIFEST.json: " + ", ".join(uncovered))


func _scan_assets(dir_path: String, covered: Dictionary, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f: String in dir.get_files():
		if f == ".gitkeep" or f == "ASSET_MANIFEST.json" or f == "REVIEW_QUEUE.md":
			continue
		if f.ends_with(".import") or f.ends_with(".uid"):
			continue
		var full: String = dir_path.path_join(f)
		if not covered.has(full):
			out.append(full)
	for d: String in dir.get_directories():
		if d == "_inbox" or d == "_source" or d == "_review":
			continue
		_scan_assets(dir_path.path_join(d), covered, out)


func test_content_registry_slots_and_v21_categories() -> void:
	ContentRegistry.reload()
	var slots: Dictionary = ContentRegistry.all_slots()
	assert_gte(slots.size(), 450, "all v2 + v2.1 placeholder slots registered (%d)" % slots.size())

	var summary: Dictionary = ContentRegistry.coverage_summary()
	for req_cat: String in ["cockpits", "enemy_mechs", "hud_widgets", "impact_profiles", "mech_modules", "audio", "materials", "skies", "ui_fonts"]:
		assert_true(summary.has(req_cat), "coverage report includes category '%s'" % req_cat)
		assert_gt(int((summary[req_cat] as Dictionary)["total"]), 0, "category '%s' has > 0 slots" % req_cat)

	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ContentRegistry.MANIFEST_PATH)) as Dictionary
	var m_ids: Dictionary = {}
	for e: Variant in manifest.get("entries", []) as Array:
		m_ids[str((e as Dictionary).get("id", ""))] = true

	for sid: Variant in slots.keys():
		var s: Dictionary = slots[sid] as Dictionary
		var resolved: String = ContentRegistry.resolve_path(str(sid))
		assert_ne(resolved, "", "slot '%s' resolves to non-empty path" % sid)
		assert_true(FileAccess.file_exists(resolved), "slot '%s' target exists: %s" % [sid, resolved])
		if str(s.get("status", "placeholder")) == "real":
			var refs: Array = s.get("manifest_ids", []) as Array
			assert_gt(refs.size(), 0, "real slot '%s' references manifest entry" % sid)
			for mid: Variant in refs:
				assert_true(m_ids.has(str(mid)), "real slot '%s' manifest_id '%s' exists" % [sid, mid])


func test_lookdev_scenes_and_credits_file_exist() -> void:
	assert_true(FileAccess.file_exists("res://CREDITS.md"), "CREDITS.md exists")
	assert_true(FileAccess.file_exists("res://data/art/credits.json"), "data/art/credits.json exists")
	for scene_p: String in [
		"res://scenes/lookdev/lookdev_stage.tscn",
		"res://scenes/lookdev/audio_test.tscn",
		"res://scenes/lookdev/scale_walkthrough.tscn",
	]:
		var ps: PackedScene = load(scene_p) as PackedScene
		assert_not_null(ps, "lookdev scene loads: %s" % scene_p)
		var inst: Node = ps.instantiate()
		add_child_autofree(inst)
		assert_not_null(inst)


func test_telegraph_cues_and_gore_off_still_intact() -> void:
	# Every monster attack telegraph cue resolves to a known AudioManager event.
	var dir := DirAccess.open("res://data/monster/attacks")
	assert_not_null(dir)
	var checked: int = 0
	for f: String in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var atk: AttackStats = load("res://data/monster/attacks".path_join(f)) as AttackStats
		if atk != null and atk.telegraph_sfx != &"":
			assert_true(AudioManager.has_event(atk.telegraph_sfx),
				"attack '%s' telegraph_sfx '%s' exists in AudioManager" % [atk.id, atk.telegraph_sfx])
			checked += 1
	assert_gt(checked, 5, "verified telegraph audio cues")

	# Gore Off keeps organic VFX suppressed (Asset Spec 10).
	var saved_gore: int = Settings.gore
	Settings.gore = Settings.Gore.OFF
	assert_false(Settings.gore_enabled(), "Gore Off suppresses gore assets")
	Settings.gore = saved_gore


func test_a1_art_direction_resources_and_style_test() -> void:
	var pal: ArtPalette = ArtPalette.get_palette()
	assert_not_null(pal)
	assert_almost_eq(pal.ui_amber.r, 1.0, 0.05)

	for mname: String in ["metal_painted", "metal_bare", "concrete", "brick", "asphalt", "glass", "rubber", "organic"]:
		var mp: String = "res://data/art/materials/master_%s.tres" % mname
		var mat: ShaderMaterial = load(mp) as ShaderMaterial
		assert_not_null(mat, "master material loads: %s" % mp)
		assert_not_null(mat.shader, "master material binds master_surface.gdshader")

	for gname: String in ["dawn", "day", "dusk", "night", "overcast", "storm"]:
		var g: GradingPreset = GradingPreset.load_preset(StringName(gname))
		assert_not_null(g, "grading preset loads: %s" % gname)
		assert_not_null(g.color_correction, "grading preset %s has LUT color_correction" % gname)

	assert_not_null(load("res://data/art/ui_theme.tres") as Theme, "ui_theme.tres loads")
	assert_true(ContentRegistry.is_real("material.master.concrete"), "A1 concrete slot marked real")
	assert_true(ContentRegistry.is_real("ui.font.hud_mono"), "A1 HUD mono font marked real")
	assert_true(ContentRegistry.is_real("sky.hdri.overcast"), "A1 overcast HDRI marked real")

	var st_ps: PackedScene = load("res://scenes/lookdev/style_test.tscn") as PackedScene
	assert_not_null(st_ps, "style_test.tscn loads")
	var st: StyleTestScene = st_ps.instantiate() as StyleTestScene
	add_child_autofree(st)
	st.apply_grading(&"dusk")
	assert_eq(st.active_grading, &"dusk")

	var cm := CreditsMenu.new()
	add_child_autofree(cm)
	cm.refresh()
	assert_true(cm._text.text.contains("Share Tech Mono"), "CreditsMenu lists SIL OFL font attribution")
	assert_true(cm._text.text.contains("Poly Haven"), "CreditsMenu lists CC0 Poly Haven acknowledgments")
