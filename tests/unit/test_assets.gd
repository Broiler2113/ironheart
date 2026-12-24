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
		if str(s.get("status", "placeholder")) != "placeholder":
			var refs: Array = s.get("manifest_ids", []) as Array
			assert_gt(refs.size(), 0, "real slot '%s' references manifest entry" % sid)
			for mid: Variant in refs:
				assert_true(m_ids.has(str(mid)), "real slot '%s' manifest_id '%s' exists" % [sid, mid])


## Spec v2.4 R1: a release build never falls back to a placeholder; a debug
## build does, with a warning.
func test_release_builds_refuse_placeholders() -> void:
	ContentRegistry.reload()
	assert_eq(ContentRegistry.strict, not OS.is_debug_build(), "strict in release builds only")
	var s: Dictionary = (ContentRegistry.get_slot(str(ContentRegistry.all_slots().keys()[0]))).duplicate()
	assert_false((ContentRegistry.get_script() as GDScript).call("refuses", s), "a bound slot resolves")
	s["status"] = "placeholder"
	assert_true((ContentRegistry.get_script() as GDScript).call("refuses", s), "release: a placeholder resolves to nothing")
	s["status"] = "real"
	s["path"] = "res://does/not/exist.glb"
	assert_true((ContentRegistry.get_script() as GDScript).call("refuses", s), "release: a missing file resolves to nothing")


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
	assert_true(ContentRegistry.has_asset("material.master.concrete"), "A1 concrete slot marked real")
	assert_true(ContentRegistry.has_asset("ui.font.hud_mono"), "A1 HUD mono font marked real")
	assert_true(ContentRegistry.has_asset("sky.hdri.overcast"), "A1 overcast HDRI marked real")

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


func test_a2_materials_skies_decals_and_texture_budgets() -> void:
	# All 8 master materials + trim sheet + 6 terrain PBR materials exist and bind textures.
	for mname: String in ["master_metal_painted", "master_metal_bare", "master_concrete", "master_brick",
			"master_asphalt", "master_glass", "master_rubber", "master_organic", "trim_industrial",
			"terrain_grass", "terrain_dirt_mud", "terrain_rock", "terrain_snow", "terrain_sand", "terrain_volcanic"]:
		var mp: String = "res://data/art/materials/%s.tres" % mname
		var mat: ShaderMaterial = load(mp) as ShaderMaterial
		assert_not_null(mat, "A2 material loads: %s" % mp)
		var has_tex: bool = mat.get_shader_parameter(&"has_textures") == true
		var has_det: bool = mat.get_shader_parameter(&"has_detail_normal") == true \
			or mat.get_shader_parameter(&"has_skin_tex") == true
		assert_true(has_tex or has_det, "A2 material '%s' binds real textures" % mname)

	# Unique material library cap <= 40 (Asset Spec 5.3 / 10).
	var mdir := DirAccess.open("res://data/art/materials")
	assert_not_null(mdir)
	var mat_count: int = 0
	for f: String in mdir.get_files():
		if f.ends_with(".tres"):
			mat_count += 1
	assert_lte(mat_count, 40, "shared material library count <= 40 (%d)" % mat_count)

	# All 6 HDRI sky slots marked real and exist.
	for sky_id: String in ["dawn", "day", "dusk", "night", "overcast", "storm"]:
		var sid: String = "sky.hdri.%s" % sky_id
		assert_true(ContentRegistry.has_asset(sid), "sky slot '%s' is real" % sid)
		assert_true(FileAccess.file_exists(ContentRegistry.resolve_path(sid)), "sky HDRI file exists for %s" % sid)

	# Every non-HDR texture under res://assets/textures/ fits <= 2048px budget.
	var tex_checked: int = 0
	for sub: String in ["materials", "decals", "vfx"]:
		var d := DirAccess.open("res://assets/textures/%s" % sub)
		if d == null:
			continue
		for f: String in d.get_files():
			if not (f.ends_with(".png") or f.ends_with(".jpg")):
				continue
			var tp: String = "res://assets/textures/%s/%s" % [sub, f]
			var tex: Texture2D = load(tp) as Texture2D
			assert_not_null(tex, "texture loads: %s" % tp)
			var sz: Vector2i = tex.get_size()
			assert_lte(sz.x, 2048, "%s width <= 2048 (%d)" % [tp, sz.x])
			assert_lte(sz.y, 2048, "%s height <= 2048 (%d)" % [tp, sz.y])
			assert_gte(sz.x, 64, "%s width >= 64" % tp)
			tex_checked += 1
	assert_gte(tex_checked, 40, "verified >= 40 A2 textures (%d)" % tex_checked)

	# Real decals load and Gore Off still blocks organic decals.
	var scorch_tex: Texture2D = VfxManager._decal_texture(&"scorch")
	assert_not_null(scorch_tex, "real scorch decal loads")
	assert_eq(scorch_tex.get_size(), Vector2(512.0, 512.0), "scorch decal is 512x512 real texture")
	var saved_gore: int = Settings.gore
	Settings.gore = Settings.Gore.OFF
	assert_null(VfxManager.decal(&"blood", Vector3.ZERO, Vector3.UP, 2.0), "Gore Off blocks blood decal")
	Settings.gore = saved_gore


func test_a3_audio_core_formats_peaks_and_variants() -> void:
	AudioManager.wait_ready()
	var bank: SoundBank = AudioManager.bank
	assert_not_null(bank)
	assert_gte(bank.max_sfx_voices, 32, "SoundBank has configured SFX voice cap")

	var real_sfx_count: int = 0
	var multi_variant_count: int = 0
	for ev: SoundEvent in bank.events:
		var slot_id: String = "sfx.%s" % String(ev.id)
		if not ContentRegistry.has_asset(slot_id):
			continue
		real_sfx_count += 1
		var st: AudioStream = AudioManager.stream(ev.id)
		assert_not_null(st, "real SFX stream loads: %s" % ev.id)
		if ev.variants.size() >= 3:
			multi_variant_count += 1
			assert_true(st is AudioStreamRandomizer, "%s uses AudioStreamRandomizer" % ev.id)
			for v: AudioStream in ev.variants:
				_assert_wav_quality(v, String(ev.id))
		else:
			_assert_wav_quality(st, String(ev.id))
	assert_gte(real_sfx_count, 100, "A3 binds >= 100 real SFX events (%d)" % real_sfx_count)
	assert_gte(multi_variant_count, 25, "A3 has >= 25 multi-variant SFX pools (%d)" % multi_variant_count)

	for freq_id: StringName in [&"mech_footstep", &"explosion", &"hit_armor", &"weapon_autocannon", &"ui_click"]:
		assert_true(AudioManager.stream(freq_id) is AudioStreamRandomizer, "%s uses multi-variant randomizer" % freq_id)


func _assert_wav_quality(st: AudioStream, label: String) -> void:
	if not (st is AudioStreamWAV):
		return
	var wav: AudioStreamWAV = st as AudioStreamWAV
	assert_eq(wav.mix_rate, 44100, "%s is 44.1 kHz" % label)
	assert_eq(wav.format, AudioStreamWAV.FORMAT_16_BITS, "%s is 16-bit PCM" % label)
	var data: PackedByteArray = wav.data
	assert_gt(data.size(), 100, "%s has audio samples" % label)
	var peak: int = 0
	var step: int = maxi(2, floori(float(data.size()) / 4000.0) & ~1)
	for i: int in range(0, data.size() - 1, step):
		peak = maxi(peak, absi(data.decode_s16(i)))
	assert_gt(peak, 16000, "%s is normalized and audible (peak=%d)" % [label, peak])
	assert_lt(peak, 32500, "%s has zero digital clipping (peak=%d)" % [label, peak])


func test_a4_cockpit_glbs_required_nodes_icons_and_hud() -> void:
	var bank: CockpitBank = CockpitBank.get_bank()
	assert_not_null(bank)
	assert_eq(bank.cockpits.size(), 6, "all 6 cockpit definitions present")

	for cdef: CockpitDef in bank.cockpits:
		var slot_id: String = "cockpit.%s.interior" % String(cdef.id)
		assert_true(ContentRegistry.is_real(slot_id), "%s is real" % slot_id)
		assert_true(ContentRegistry.resolve_path(slot_id).ends_with("cockpit_kit.glb"), "%s is a kit piece" % slot_id)
		var inst: Node3D = ContentRegistry.instantiate_piece(slot_id)
		assert_not_null(inst, "cockpit piece instantiates: %s" % slot_id)
		if inst == null:
			continue
		add_child_autofree(inst)

		# Required Asset Spec 7.3 + v2.1 Section 6 nodes
		var names: Dictionary = {}
		var tris: int = _collect_nodes_and_tris(inst, names)
		assert_true(names.has("Camera_Eye"), "%s has Camera_Eye" % cdef.id)
		assert_true(names.has("Light_Interior"), "%s has Light_Interior" % cdef.id)
		for s_id: String in ["Screen_S1", "Screen_S2", "Screen_S3", "Screen_S4", "Screen_S5", "Screen_S6", "Screen_S7"]:
			assert_true(names.has(s_id), "%s has %s" % [cdef.id, s_id])
		for pane: Dictionary in cdef.glass_panes:
			assert_true(names.has("GlassRegion_%s" % String(pane["id"])), "%s has its pane %s" % [cdef.id, pane["id"]])
		for i: int in cdef.struts.size():
			assert_true(names.has("Strut_%d" % i), "%s has Strut_%d" % [cdef.id, i])
		assert_true(names.has("Panel_0") and names.has("Panel_11"), "%s has Panel_*" % cdef.id)
		assert_true(names.has("Shell") and names.has("Dressing"), "%s has its shell and dressing" % cdef.id)
		assert_gt(tris, 500, "%s has real 3D geometry (%d tris)" % [cdef.id, tris])
		assert_lte(tris, 300000, "%s within 300k tri budget (%d tris)" % [cdef.id, tris])

		# Runtime Cockpit.build() mounts the kit, the shared dressing and real parts, no primitives
		var cp := Cockpit.new()
		add_child_autofree(cp)
		cp.build(cdef)
		var mount: Node = cp.get_node_or_null("CockpitKitMesh")
		assert_not_null(mount, "%s mounts the real kit in Cockpit.build()" % cdef.id)
		if mount:
			assert_not_null(mount.get_node_or_null("cockpit_dressing"), "%s mounts the shared dressing" % cdef.id)
		for mi: Node in cp.find_children("*", "MeshInstance3D", true, false):
			var mesh: Mesh = (mi as MeshInstance3D).mesh
			if mesh is PrimitiveMesh:
				assert_true(mesh is QuadMesh and (String(mi.name).begins_with("Screen_") or String(mi.get_parent().name).begins_with("GlassRegion")
					or String(mi.name).contains("Glass") or String(mi.name).contains("Hud")),
					"%s: only screen and glass quads are primitives (%s)" % [cdef.id, mi.get_path()])
		assert_eq(cp.controls.size(), Cockpit.PANEL.size(), "%s has every panel control" % cdef.id)
	for part: String in ["dressing", "bezel", "lamp", "hanger_mask", "hanger_cable", "control_base", "button", "switch",
			"guard", "lever"]:
		var slot: String = "cockpit.part." + part
		assert_true(ContentRegistry.is_real(slot), "%s is real" % slot)
		var pc: Node3D = ContentRegistry.instantiate_piece(slot)
		assert_not_null(pc, "%s instantiates" % slot)
		if pc:
			add_child_autofree(pc)
			assert_gt(_collect_nodes_and_tris(pc, {}), 100, "%s has real geometry" % slot)

	# HUD art loads cleanly and Credits lists CC-BY 3.0 Game-Icons
	for id: StringName in [&"reticle", &"frame", &"arrow", &"line", &"panel", &"bar_fill", &"hex", &"hatch", &"static"]:
		assert_not_null(HudDraw.tex(id), "HUD art loads: %s" % id)
	var credits_md: String = FileAccess.get_file_as_string("res://CREDITS.md")
	assert_true(credits_md.contains("Game-Icons.net") and credits_md.contains("CC-BY-3.0"), "CREDITS.md includes Game-Icons CC-BY 3.0 attribution")


## The screens show nothing where an icon or a drawing is missing, so every id
## the game can hand them has one.
func test_console_screens_have_every_icon_and_drawing() -> void:
	var icons: Array[String] = ["weather_night"]
	for w: WeatherDef in WeatherManager.table.weathers:
		icons.append("weather_%s" % w.id)
	for sup: SupportDef in ItemCatalog.get_catalog().supports:
		icons.append("support_%s" % sup.id)
	for kind: String in MissionDef.Kind:
		icons.append("mission_%s" % kind.to_lower())
	for cat: String in MonsterAdaptation.NAMES:
		icons.append("dmg_%s" % cat.to_lower())
	var gen: MonsterGenConfig = MonsterGenConfig.get_config()
	var attacks: Array[AttackStats] = gen.base.attacks + gen.moveset
	for ab: AbilityDef in gen.abilities:
		attacks.append_array(ab.attacks)
	for t: TraitDef in gen.traits:
		attacks.append_array(t.attacks)
	for a: AttackStats in attacks:
		icons.append("attack_%s" % a.id)
	var source: String = FileAccess.get_file_as_string("res://scripts/ui/cockpit_screen.gd")
	for m: RegExMatch in RegEx.create_from_string("(?:HudDraw\\.icon|_dial|_gauge_row)\\([^\\n]*?&\"([a-z_]+)\"").search_all(source):
		icons.append(m.get_string(1))
	assert_gt(icons.size(), 60)
	for id: String in icons:
		assert_not_null(IconLibrary.get_icon(StringName(id)), "icon: %s" % id)

	var drawings: Array[String] = ["mech", "mech_top"]
	for plan: String in BodyPlan.Style:
		if MonsterBody.MODELS.has(BodyPlan.Style[plan]):
			drawings.append_array(["kaiju_" + plan.to_lower(), "kaiju_%s_top" % plan.to_lower()])
	for d: ModuleDef in ItemCatalog.get_catalog().modules:
		if StatResolver.weapon(ModuleInstance.make(d.id)) != null:
			drawings.append(ContentRegistry.slot_node("module.%s.mesh" % d.id))
	assert_gt(drawings.size(), 20)
	for id: String in drawings:
		assert_true(ScreenArt.has(StringName(id)), "drawing: %s" % id)


func _collect_nodes_and_tris(n: Node, names: Dictionary) -> int:
	names[n.name] = true
	var total: int = 0
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null:
			for s: int in mi.mesh.get_surface_count():
				var arrays: Array = mi.mesh.surface_get_arrays(s)
				var idx: Variant = arrays[Mesh.ARRAY_INDEX]
				if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
					total += floori(float((idx as PackedInt32Array).size()) / 3.0)
				elif arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
					total += floori(float((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3.0)
	for c: Node in n.get_children():
		total += _collect_nodes_and_tris(c, names)
	return total


func test_a5_mech_weapons_modules_and_enemy_chassis() -> void:
	var summary: Dictionary = ContentRegistry.coverage_summary()
	var mod_cat: Dictionary = summary["mech_modules"] as Dictionary
	var em_cat: Dictionary = summary["enemy_mechs"] as Dictionary
	assert_eq(int(mod_cat["bound"]), int(mod_cat["total"]), "all mech_modules slots real")
	assert_eq(int(em_cat["bound"]), int(em_cat["total"]), "all enemy_mechs slots real")

	# Every weapon and module slot binds a piece of the real kit with its nodes, within budget.
	var kit: Node = (load("res://assets/models/mech/mech_kit.glb") as PackedScene).instantiate()
	add_child_autofree(kit)
	var pieces: Dictionary = {}
	for slot_id: String in ContentRegistry.all_slots():
		if ContentRegistry.resolve_path(slot_id) == "res://assets/models/mech/mech_kit.glb":
			assert_true(ContentRegistry.is_real(slot_id), "%s is real" % slot_id)
			pieces[ContentRegistry.slot_node(slot_id)] = true
	assert_eq(pieces.size(), 25, "13 weapons and 12 modules")
	for piece: String in pieces:
		var root: Node = kit.get_node_or_null(piece)
		assert_not_null(root, "kit has %s" % piece)
		if root == null:
			continue
		var names: Dictionary = {}
		var tris: int = _collect_nodes_and_tris(root, names)
		var roles: Array[String] = ["Visual", "Socket_Mount", "MuzzlePoint", "EffectPoints"]
		if piece.begins_with("weapon_"):
			roles.append("HeatGlow")
		for req: String in roles:
			assert_true(names.has(piece + "__" + req), "%s has %s" % [piece, req])
		assert_gt(tris, 500, "%s has geometry (%d tris)" % [piece, tris])
		assert_lte(tris, 15000, "%s within the tri budget (%d)" % [piece, tris])
	assert_true(kit.has_node("weapon_rotary/weapon_rotary__Barrels"), "the rotary's barrels spin")
	assert_true(kit.has_node("weapon_plasma/weapon_plasma__Spike"), "the plasma carries the stake")

	# Enemy mechs are the real chassis at their silhouette's scale.
	for cid: String in ["strider", "mantis", "jackal", "vanguard", "centurion", "ronin", "bastion", "goliath", "colossus"]:
		var slot_id: String = "enemy_mech.silhouette.%s.mesh" % cid
		assert_true(ContentRegistry.is_real(slot_id), "%s is real" % slot_id)
		assert_eq(ContentRegistry.resolve_path(slot_id), "res://assets/models/mech/chassis.glb", "%s is the real chassis" % cid)


## R6: the support carriers are real models with their spinning rotors, and
## a downed one leaves its own model as the wreck (SupportUnit._wreck).
func test_r6_support_carriers_are_real() -> void:
	for carrier: int in SupportUnit.KIT_SLOT:
		var slot: String = SupportUnit.KIT_SLOT[carrier]
		assert_true(ContentRegistry.is_real(slot), "%s is real" % slot)
		var piece: Node3D = ContentRegistry.instantiate_piece(slot)
		assert_not_null(piece, "%s instantiates" % slot)
		if piece == null:
			continue
		add_child_autofree(piece)
		var names: Dictionary = {}
		assert_gt(_collect_nodes_and_tris(piece, names), 50, "%s has geometry" % slot)
		assert_true(names.has("Visual"), "%s has its Visual" % slot)
		if carrier != SupportDef.Carrier.SHELL:
			assert_true(names.has("Rotor"), "%s has its rotor" % slot)


## Generator libraries still on generated pieces, by the R phase that
## replaces them (shrink only: the test fails once one turns real).
const GENERATOR_PENDING: Dictionary = {
	"res://assets/models/nature/tree_conifer.glb": "R8", "res://assets/models/nature/tree_snow_pine.glb": "R8",
	"res://assets/models/nature/tree_burned.glb": "R8", "res://assets/models/nature/tree_swamp_cypress.glb": "R8",
	"res://assets/models/nature/tree_broadleaf.glb": "R8",
}


## v2.4 4.3 generator-input lint: every piece a generator can place (building
## kits and roof dressing, street props, debris, scatter, trees, kaiju) has a
## manifest entry whose provenance is sourced or derived.
func test_generator_inputs_are_real() -> void:
	var prov: Dictionary = {}  # res:// path -> provenance
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ContentRegistry.MANIFEST_PATH))
	for e: Dictionary in manifest["entries"]:
		for p: String in e.get("local_paths", []):
			prov["res://" + p] = str(e["provenance"])
	var lib: Dictionary = {}  # path -> what places it
	for f: String in DirAccess.get_files_at("res://data/city"):
		if f.begins_with("building_archetype_") and f.ends_with(".tres"):
			lib[Building.KIT_PATH % (load("res://data/city/" + f) as BuildingArchetype).kit] = f
	for slug: String in ["roof_tank", "roof_mast", "roof_ac"]:
		lib[Building.ROOF_PATH % slug] = "Building roof"
	for f: String in DirAccess.get_files_at("res://data/city/props"):
		var slot: String = "city.prop." + f.get_basename()
		if f.ends_with(".tres") and slot != "city.prop.tree":
			lib[ContentRegistry.resolve_path(slot)] = slot
	lib[DebrisPool.RUBBLE_PATH] = "DebrisPool"
	for f: String in DirAccess.get_files_at("res://data/world/scatter"):
		var d := load("res://data/world/scatter/" + f) as ScatterDef
		if d != null and not d.tree:
			lib[d.model] = f
	for p: String in Prop.BIOME_TREES.values():
		lib[p] = "Prop.BIOME_TREES"
	for p: String in MonsterBody.MODELS.values():
		lib[(load(p) as KaijuModel).scene.resource_path] = p
	var waiting: Array = []
	for p: String in lib:
		var real: bool = str(prov.get(p, "")) in ["sourced", "derived"]
		if p in GENERATOR_PENDING:
			assert_false(real, "%s is real now: take it off GENERATOR_PENDING" % p)
			waiting.append(p)
		else:
			assert_true(real, "%s (%s) is %s" % [p, lib[p], prov.get(p, "not in the manifest")])
	assert_eq(waiting.size(), GENERATOR_PENDING.size(), "every pending piece is still in a library")


func test_r7_city_kit_fits_the_grid_and_props() -> void:
	var summary: Dictionary = ContentRegistry.coverage_summary()
	assert_eq(int((summary["city_buildings"] as Dictionary)["bound"]), int((summary["city_buildings"] as Dictionary)["total"]), "all city_buildings real")
	for slot: String in ["city.building.office", "city.building.residential", "city.prop.car", "city.prop.shop", "city.fracture.patterns"]:
		assert_true(ContentRegistry.is_real(slot), "%s is real" % slot)
	# Every kit piece fits the 5 x 3 m cell it is cut for (Building scales it), within budget.
	for kit: String in BuildingArchetype.KIT_ALBEDO:
		var inst: Node = (load(Building.KIT_PATH % kit) as PackedScene).instantiate()
		add_child_autofree(inst)
		for piece: String in Building.KIT_PIECES + ["wall"]:
			var mi := inst.find_child(piece, true, false) as MeshInstance3D
			assert_not_null(mi, "%s has %s" % [kit, piece])
			if mi == null:
				continue
			var box: AABB = mi.mesh.get_aabb()
			assert_lte(maxf(box.size.x, box.size.z), Building.KIT_CELL.x + 0.15, "%s %s fits the cell (cornices overhang) (%s)" % [kit, piece, box.size])
			assert_lte(box.size.y, Building.KIT_CELL.y + 0.7, "%s %s height (%s)" % [kit, piece, box.size])
			assert_lte(_collect_nodes_and_tris(mi, {}), 700, "%s %s tris" % [kit, piece])
		var panel: Mesh = (inst.find_child("panel", true, false) as MeshInstance3D).mesh
		var mats: Array[String] = []
		for si: int in panel.get_surface_count():
			mats.append(panel.surface_get_material(si).resource_name)
		assert_true(mats.any(func(n: String) -> bool: return n.contains("glass")), "%s panel has glass (%s)" % [kit, mats])
		assert_eq(mats.size(), 2, "%s panel: one opaque surface (texture array slices) and the glass (%s)" % [kit, mats])
		assert_true(mats.has("kit_" + kit), "%s panel wears its kit's arrays" % kit)
		var slices: int = (load("res://assets/models/city/kit_%s_albedo.jpg" % kit) as TextureLayered).get_layers()
		for si: int in panel.get_surface_count():
			for u: Vector2 in panel.surface_get_arrays(si)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array:
				assert_lt(u.x, float(slices), "%s UV2 within the %d slices" % [kit, slices])
	# Props: real models near their PropStats box, cars one per variant.
	for st: PropStats in (load("res://data/city/city_layout.tres") as CityLayout).props:
		if st.kind == PropStats.Kind.TREE:
			continue
		var am: ArrayMesh = Prop._mesh(st.kind)
		var box: AABB = am.get_aabb()
		for a: int in 3:
			assert_almost_eq(box.size[a], st.size[a] if st.kind != PropStats.Kind.CANOPY or a != 1 else 7.1, maxf(st.size[a] * 0.45, 0.5),
				"%s size %s vs %s" % [PropStats.Kind.keys()[st.kind], box.size, st.size])
	for v: int in Prop.CAR_VARIANTS:
		assert_gt(Prop._mesh(PropStats.Kind.CAR, v).get_surface_count(), 0, "car_%d" % v)
	var rubble: Node = (load(DebrisPool.RUBBLE_PATH) as PackedScene).instantiate()
	add_child_autofree(rubble)
	for n: String in ["chunk", "rebar"]:
		var box: AABB = (rubble.find_child(n, true, false) as MeshInstance3D).mesh.get_aabb()
		assert_almost_eq(box.size.length(), sqrt(3.0), 0.02, "%s fits the unit cube" % n)


func _merged_aabb(n: Node, parent_xf: Transform3D) -> AABB:
	var xf: Transform3D = parent_xf * (n as Node3D).transform if n is Node3D else parent_xf
	var out := AABB()
	var has_any: bool = false
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out = xf * (n as MeshInstance3D).mesh.get_aabb()
		has_any = true
	for c: Node in n.get_children():
		var ca: AABB = _merged_aabb(c, xf)
		if ca.size.length_squared() > 0.0:
			out = out.merge(ca) if has_any else ca
			has_any = true
	return out


func test_a7_monsters_skins_parts_stumps_and_gore_off() -> void:
	var summary: Dictionary = ContentRegistry.coverage_summary()
	var mcat: Dictionary = summary["monsters"] as Dictionary
	assert_eq(int(mcat["bound"]), int(mcat["total"]), "every monster slot is bound")

	# The real organic sets MasterOrganic uses (maps and height) load.
	for slug: String in ["croc_scales", "bone_travertine", "ivory_enamel", "flesh_hide",
			"brown_leather", "rock_face_03", "volcanic_rock_tiles"]:
		for map: String in ["albedo", "normal", "orm", "height"]:
			var bp: String = "res://assets/textures/materials/%s_%s.jpg" % [slug, map]
			assert_not_null(load(bp) as Texture2D, "organic skin map loads: %s" % bp)

	# MonsterBody builds cleanly with real PBR skin bound and respects Gore Off.
	var saved_gore: int = Settings.gore
	Settings.gore = Settings.Gore.OFF
	var stats: MonsterStats = MonsterGenerator.generate(101, 1)
	var body := MonsterBody.new()
	add_child_autofree(body)
	body.build(self, stats)
	assert_true(body._hide.get_shader_parameter(&"has_skin_tex") == true, "MonsterBody binds real PBR skin maps")
	assert_almost_eq(float(body._hide.get_shader_parameter(&"gore")), 0.0, 0.001, "Gore Off sets monster shader gore=0")
	Settings.gore = saved_gore


func test_a8_vfx_flipbooks_shockwave_and_gore_off() -> void:
	var summary: Dictionary = ContentRegistry.coverage_summary()
	var vcat: Dictionary = summary["vfx"] as Dictionary
	var icat: Dictionary = summary["impact_profiles"] as Dictionary
	assert_eq(int(vcat["bound"]), int(vcat["total"]), "all 36 vfx slots marked real")
	assert_eq(int(icat["bound"]), int(icat["total"]), "all 66 impact_profiles slots marked real")

	# Every flipbook texture + shockwave map loads cleanly and obeys <= 1024px budget.
	for k: StringName in EffectLibrary.FLIPBOOKS:
		var tex: Texture2D = EffectLibrary.flipbook_texture(k)
		assert_not_null(tex, "flipbook loads: %s" % k)
		var sz: Vector2 = tex.get_size()
		assert_lte(sz.x, 1024.0, "flipbook width <= 1024: %s" % k)
		assert_lte(sz.y, 1024.0, "flipbook height <= 1024: %s" % k)

	var ring_tex: Texture2D = load(EffectLibrary.RING_TEX_PATH) as Texture2D
	var wave_nrm: Texture2D = load(EffectLibrary.WAVE_NRM_PATH) as Texture2D
	assert_not_null(ring_tex, "shockwave_ring.png loads")
	assert_not_null(wave_nrm, "shockwave_distort_normal.png loads")

	# Built explosion effect mounts 8x8 flipbook particles, shockwave ring texture, and distortion shader normal map.
	var exp_node: Node3D = EffectLibrary.build(&"explosion", 1.0)
	add_child_autofree(exp_node)
	var first_p: GPUParticles3D = exp_node.get_child(0) as GPUParticles3D
	assert_not_null(first_p)
	var qm: QuadMesh = first_p.draw_pass_1 as QuadMesh
	var dm: StandardMaterial3D = qm.material as StandardMaterial3D
	assert_eq(dm.particles_anim_h_frames, 8, "explosion flipbook uses 8 h-frames")
	assert_eq(dm.particles_anim_v_frames, 8, "explosion flipbook uses 8 v-frames")
	var wave_mi: MeshInstance3D = exp_node.get_meta(&"wave") as MeshInstance3D
	assert_true((wave_mi.material_override as ShaderMaterial).get_shader_parameter(&"has_distort") == true, "shockwave shader binds distortion normal map")

	# Gore Off still suppresses organic blood VFX & decals.
	var saved_gore: int = Settings.gore
	Settings.gore = Settings.Gore.OFF
	assert_eq(VfxManager.resolve(&"blood_puff"), &"pale_sparks", "Gore Off swaps blood_puff to pale_sparks")
	assert_eq(VfxManager.resolve(&"blood_mist"), &"", "Gore Off suppresses blood_mist")
	assert_eq(VfxManager.resolve(&"blood_fountain"), &"spark_fountain", "Gore Off swaps blood_fountain to spark_fountain")
	Settings.gore = saved_gore


func test_a9_biome_kits_trees_water_and_no_coast() -> void:
	var summary: Dictionary = ContentRegistry.coverage_summary()
	var bcat: Dictionary = summary["biomes"] as Dictionary
	assert_eq(int(bcat["bound"]), int(bcat["total"]), "all 8 biome slots marked real")

	var names: PackedStringArray = ["tree_conifer", "tree_snow_pine", "tree_broadleaf", "tree_burned", "tree_swamp_cypress",
		"rock_cliff_pillar", "rock_boulder_cluster", "biome_volcanic_vent", "biome_oil_derrick", "biome_village_hut",
		"biome_dam_buttress", "biome_ice_floe"]
	for n: String in names:
		var path: String = "res://assets/models/nature/%s.glb" % n
		var ps: PackedScene = load(path) as PackedScene
		assert_not_null(ps, "nature GLB loads: %s" % n)
		if ps == null:
			continue
		var inst: Node = ps.instantiate()
		assert_not_null(inst.find_child("Visual", true, false), "%s has a Visual root" % n)
		var tris: int = 0
		for mi: Node in inst.find_children("*", "MeshInstance3D", true, false):
			var mesh: Mesh = (mi as MeshInstance3D).mesh
			for s: int in mesh.get_surface_count():
				var arr: Array = mesh.surface_get_arrays(s)
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] as PackedInt32Array
				tris += floori(float(idx.size()) / 3.0) if idx.size() > 0 else floori(float((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3.0)
		assert_lte(tris, 4000, "%s within the 4000-tri kit budget" % n)
		if n.begins_with("tree_"):
			assert_not_null(inst.find_child("LOD_Billboard*", true, false), "%s carries a LOD_Billboard card" % n)
		inst.free()

	# Biome trees merge into the prop's 2-surface layout (canopy paint + bark).
	for id: StringName in [&"forest", &"tundra", &"volcanic", &"swamp"]:
		var am: ArrayMesh = Prop._tree_mesh_for_biome(id)
		assert_not_null(am, "biome tree mesh: %s" % id)
		assert_gte(am.get_surface_count(), 2, "biome tree has canopy + trunk surfaces: %s" % id)

	var water: Shader = load("res://shaders/river_water.gdshader") as Shader
	assert_not_null(water, "river water shader loads")

	# Inland only: no coastal/ocean asset anywhere under assets/.
	var stack: Array[String] = ["res://assets"]
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		for sub: String in DirAccess.get_directories_at(dir):
			stack.append(dir.path_join(sub))
		for f: String in DirAccess.get_files_at(dir):
			var low: String = f.to_lower()
			assert_false(low.contains("ocean") or low.contains("coast") or low.contains("beach"), "no coastal asset: %s" % dir.path_join(f))


func test_a10_music_ambience_and_comms() -> void:
	AudioManager.wait_ready()
	var summary: Dictionary = ContentRegistry.coverage_summary()
	var acat: Dictionary = summary["audio"] as Dictionary
	assert_eq(int(acat["bound"]), int(acat["total"]), "all 119 audio slots marked real")
	var total_real: int = 0
	var total_slots: int = 0
	for k: Variant in summary:
		var c: Dictionary = summary[k] as Dictionary
		total_real += int(c["bound"])
		total_slots += int(c["total"])
	assert_eq(total_real, total_slots, "100%% content slot coverage reached (%d/%d)" % [total_real, total_slots])

	# 3 synced 16.0s bar-aligned OGG music stems with loop enabled and gapless crossfade.
	var stem_len: float = -1.0
	for id: StringName in AudioManager.MUSIC:
		var st: AudioStream = AudioManager.stream(id)
		assert_true(st is AudioStreamOggVorbis, "%s is OGG Vorbis" % id)
		var ogg: AudioStreamOggVorbis = st as AudioStreamOggVorbis
		assert_true(ogg.loop, "%s loops seamlessly" % id)
		assert_between(ogg.get_length(), 15.8, 16.2, "%s is bar-aligned 16s loop" % id)
		if stem_len < 0.0:
			stem_len = ogg.get_length()
		else:
			assert_almost_eq(ogg.get_length(), stem_len, 0.05, "%s matches primary stem duration" % id)

	# Music phase escalation starts all 3 synced stems together without dropping playback.
	AudioManager.set_music(0)
	for phase: int in [1, 2, 3, 4]:
		AudioManager.set_music(phase)
		AudioManager._update_music(0.25)
		for p: AudioStreamPlayer in AudioManager._music:
			assert_true(p.playing, "music stem keeps playing across phase %d" % phase)
	AudioManager.set_music(-1)

	# 4 stingers load as non-looping OGGs.
	for id: StringName in [&"stinger_start", &"stinger_phase", &"stinger_victory", &"stinger_defeat"]:
		var st: AudioStream = AudioManager.stream(id)
		assert_true(st is AudioStreamOggVorbis, "%s is OGG Vorbis" % id)
		assert_false((st as AudioStreamOggVorbis).loop, "%s is a one-shot stinger" % id)
		assert_gt(st.get_length(), 1.5, "%s has full stinger tail" % id)

	# Looping ambience beds + multi-variant weather/world OGGs.
	for id: StringName in [&"wind_loop", &"rain_hull"]:
		var st: AudioStream = AudioManager.stream(id)
		assert_true(st is AudioStreamOggVorbis, "%s is OGG Vorbis" % id)
		assert_true((st as AudioStreamOggVorbis).loop, "%s loops seamlessly" % id)
	assert_true(AudioManager.stream(&"siren") is AudioStreamOggVorbis, "siren is OGG Vorbis")
	for id: StringName in [&"distant_boom", &"thunder"]:
		assert_true(AudioManager.stream(id) is AudioStreamRandomizer, "%s has multi-variant pool" % id)

	# Retro VHF radio comms blips: 3 PCM WAV variants, no TTS.
	var radio: AudioStream = AudioManager.stream(&"radio_static")
	assert_true(radio is AudioStreamRandomizer, "radio_static uses multi-variant randomizer")
	assert_gte((radio as AudioStreamRandomizer).streams_count, 3, "radio_static has >= 3 variants")
	for i: int in (radio as AudioStreamRandomizer).streams_count:
		_assert_wav_quality((radio as AudioStreamRandomizer).get_stream(i), "radio_static_%d" % i)


func test_a11_grading_luts_and_quality_mipmap_tiers() -> void:
	# All 6 grading presets apply cleanly without clobbering fog settings.
	var env := Environment.new()
	env.fog_density = 0.019
	for key: StringName in [&"dawn", &"day", &"dusk", &"night", &"overcast", &"storm"]:
		var gp: GradingPreset = GradingPreset.load_preset(key)
		assert_not_null(gp, "GradingPreset loads: %s" % key)
		gp.apply_grading_only(env)
		assert_almost_eq(env.fog_density, 0.019, 0.0001, "apply_grading_only preserves gameplay fog (%s)" % key)
		assert_true(env.adjustment_enabled, "adjustment enabled (%s)" % key)
		assert_not_null(env.adjustment_color_correction, "LUT bound (%s)" % key)

	# Mipmap bias & mesh LOD threshold strictly step down from Low -> Medium -> High -> Ultra.
	var q_low: QualityPreset = Settings.quality_preset(Settings.Quality.LOW)
	var q_med: QualityPreset = Settings.quality_preset(Settings.Quality.MEDIUM)
	var q_high: QualityPreset = Settings.quality_preset(Settings.Quality.HIGH)
	var q_ultra: QualityPreset = Settings.quality_preset(Settings.Quality.ULTRA)
	assert_gt(q_low.texture_mipmap_bias, q_med.texture_mipmap_bias, "Low mip bias > Medium")
	assert_gt(q_med.texture_mipmap_bias, q_high.texture_mipmap_bias, "Medium mip bias > High")
	assert_gt(q_high.texture_mipmap_bias, q_ultra.texture_mipmap_bias, "High mip bias > Ultra")
	assert_gt(q_low.mesh_lod_threshold, q_med.mesh_lod_threshold, "Low LOD threshold > Medium")
	assert_gt(q_med.mesh_lod_threshold, q_high.mesh_lod_threshold, "Medium LOD threshold > High")
	assert_gt(q_high.mesh_lod_threshold, q_ultra.mesh_lod_threshold, "High LOD threshold > Ultra")


func test_a12_credits_menu_and_final_audit() -> void:
	# CreditsMenu loads generated data/art/credits.json and surfaces SIL OFL / CC-BY + CC0 attributions.
	assert_true(FileAccess.file_exists(CreditsMenu.CREDITS_PATH), "credits.json exists")
	var cm := CreditsMenu.new()
	add_child_autofree(cm)
	cm.refresh()
	var body: String = cm._text.text
	assert_string_contains(body, "REQUIRED ATTRIBUTIONS", "CreditsMenu lists required attributions")
	assert_string_contains(body, "CC0", "CreditsMenu lists CC0 acknowledgments")
	assert_string_contains(body, "CC-BY-3.0", "CreditsMenu attributes Game-Icons CC-BY-3.0")
	assert_string_contains(body, "OFL-1.1", "CreditsMenu attributes OFL-1.1 fonts")
	# Zero placeholders left anywhere in ContentRegistry.
	var placeholders: Array[Dictionary] = ContentRegistry.placeholder_slots_by_priority()
	assert_eq(placeholders.size(), 0, "zero placeholder slots remain at A12")



