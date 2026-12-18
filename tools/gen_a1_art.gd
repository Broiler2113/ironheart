extends SceneTree
## Generates A1 Art Direction Lock resources (Asset Spec Sections 3, 6, 13 A1):
## - data/art/palette.tres (ArtPalette)
## - data/art/materials/master_{metal_painted,metal_bare,concrete,brick,asphalt,glass,rubber,organic}.tres
## - data/art/grading/{dawn,day,dusk,night,overcast,storm}.tres (GradingPreset + 1D LUTs)
## - data/art/ui_theme.tres (retro-industrial amber/black Theme using real SIL OFL fonts)
## Run AFTER `--import`: godot --headless --path . --script res://tools/gen_a1_art.gd

const SHADER_PATH: String = "res://shaders/master_surface.gdshader"


func _initialize() -> void:
	var pal := ArtPalette.new()
	_save(pal, ArtPalette.PATH)

	var sh: Shader = load(SHADER_PATH) as Shader
	if sh == null:
		printerr("gen_a1_art: failed to load ", SHADER_PATH)
		quit(1)
		return

	# 8 Master Materials (Asset Spec Sections 6, 13 A1/A2)
	_save(_make_mat(sh, "green_metal_rust", Color(0.82, 0.86, 0.78), 0.52, 0.25, 0.85, 0.35, 0.9, 0.35, 0.32, 0.30, 0.38, 0.0, pal, "detail_metal_normal.png"),
		"res://data/art/materials/master_metal_painted.tres")
	_save(_make_mat(sh, "metal_plate_02", Color(0.86, 0.88, 0.90), 0.38, 0.18, 0.72, 0.82, 1.0, 0.30, 0.28, 0.22, 0.45, 0.0, pal, "detail_metal_normal.png"),
		"res://data/art/materials/master_metal_bare.tres")
	_save(_make_mat(sh, "hangar_concrete_floor", Color(0.92, 0.90, 0.87), 0.84, 0.55, 0.96, 0.0, 0.15, 0.22, 0.48, 0.18, 0.08, 0.0, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/master_concrete.tres")
	_save(_make_mat(sh, "factory_brick", Color(0.86, 0.78, 0.72), 0.86, 0.60, 0.96, 0.0, 0.1, 0.30, 0.42, 0.12, 0.05, 0.0, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/master_brick.tres")
	_save(_make_mat(sh, "worn_asphalt", Color(0.75, 0.76, 0.78), 0.88, 0.50, 0.98, 0.0, 0.1, 0.18, 0.30, 0.05, 0.04, 0.18, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/master_asphalt.tres")
	var glass_m: ShaderMaterial = _make_mat(sh, "", Color(0.16, 0.24, 0.28), 0.12, 0.06, 0.28, 0.18, 0.2, 0.5, 0.18, 0.04, 0.12, 0.25, pal, "glass_grime_normal.png")
	var g_orm: Texture2D = load("res://assets/textures/materials/glass_grime_orm.png") as Texture2D
	if g_orm != null:
		glass_m.set_shader_parameter(&"orm_tex", g_orm)
	_save(glass_m, "res://data/art/materials/master_glass.tres")
	_save(_make_mat(sh, "rubber_tiles", Color(0.28, 0.29, 0.30), 0.84, 0.65, 0.95, 0.04, 0.1, 0.6, 0.35, 0.04, 0.08, 0.0, pal, "detail_metal_normal.png"),
		"res://data/art/materials/master_rubber.tres")
	_save(_make_mat(sh, "brown_leather", Color(0.54, 0.46, 0.42), 0.55, 0.22, 0.82, 0.02, 0.05, 0.4, 0.45, 0.15, 0.04, 0.35, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/master_organic.tres")

	# Industrial Trim Sheet Material (UV-mapped)
	var trim_m: ShaderMaterial = _make_mat(sh, "trim_industrial", Color(0.92, 0.92, 0.92), 0.50, 0.20, 0.88, 0.45, 0.9, 1.0, 0.20, 0.12, 0.30, 0.0, pal, "detail_metal_normal.png", "png", false)
	_save(trim_m, "res://data/art/materials/trim_industrial.tres")

	# 6 Terrain PBR Materials (Asset Spec Section 13 A2)
	_save(_make_mat(sh, "sparse_grass", Color(0.76, 0.80, 0.70), 0.90, 0.68, 0.98, 0.0, 0.05, 0.16, 0.25, 0.0, 0.02, 0.08, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/terrain_grass.tres")
	_save(_make_mat(sh, "brown_mud_02", Color(0.78, 0.72, 0.66), 0.78, 0.32, 0.94, 0.0, 0.05, 0.18, 0.30, 0.0, 0.02, 0.32, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/terrain_dirt_mud.tres")
	_save(_make_mat(sh, "rock_face_03", Color(0.82, 0.80, 0.78), 0.88, 0.58, 0.98, 0.0, 0.10, 0.14, 0.36, 0.08, 0.05, 0.05, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/terrain_rock.tres")
	_save(_make_mat(sh, "snow_02", Color(0.92, 0.95, 0.98), 0.72, 0.42, 0.92, 0.0, 0.05, 0.16, 0.10, 0.0, 0.02, 0.06, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/terrain_snow.tres")
	_save(_make_mat(sh, "sand_01", Color(0.92, 0.86, 0.74), 0.90, 0.70, 0.98, 0.0, 0.05, 0.16, 0.15, 0.0, 0.02, 0.0, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/terrain_sand.tres")
	_save(_make_mat(sh, "volcanic_rock_tiles", Color(0.68, 0.64, 0.62), 0.84, 0.52, 0.96, 0.05, 0.15, 0.18, 0.42, 0.14, 0.06, 0.0, pal, "detail_concrete_normal.png"),
		"res://data/art/materials/terrain_volcanic.tres")

	# 6 Global Grading Presets (Asset Spec Section 6: dawn, day, dusk, night, overcast, storm)
	_save(_make_grading(&"dawn", "Cold Industrial Dawn", 1.02, 1.0, 1.08, 0.86,
		Color(0.56, 0.46, 0.44), 0.0014, 0.35, 0.58, 0.90,
		Color(1.0, 0.72, 0.52), 1.25, -14.0, 58.0,
		[Color(0.05, 0.06, 0.10), Color(0.52, 0.48, 0.48), Color(1.0, 0.92, 0.84)]),
		"res://data/art/grading/dawn.tres")
	_save(_make_grading(&"day", "Harsh Clear Day", 1.05, 1.0, 1.12, 0.92,
		Color(0.62, 0.66, 0.72), 0.0005, 0.18, 0.68, 1.10,
		Color(1.0, 0.96, 0.90), 2.1, -48.0, -32.0,
		[Color(0.04, 0.045, 0.05), Color(0.50, 0.50, 0.50), Color(1.0, 0.99, 0.97)]),
		"res://data/art/grading/day.tres")
	_save(_make_grading(&"dusk", "Amber / Slate Dusk", 1.04, 1.0, 1.12, 0.90,
		Color(0.58, 0.38, 0.28), 0.0012, 0.32, 0.56, 0.88,
		Color(1.0, 0.58, 0.30), 1.65, -15.0, -44.0,
		[Color(0.05, 0.06, 0.11), Color(0.54, 0.47, 0.44), Color(1.0, 0.88, 0.76)]),
		"res://data/art/grading/dusk.tres")
	_save(_make_grading(&"night", "Sodium / Cold Night", 0.95, 0.96, 1.16, 0.78,
		Color(0.08, 0.10, 0.14), 0.0018, 0.45, 0.28, 0.32,
		Color(0.45, 0.58, 0.82), 0.55, -52.0, 20.0,
		[Color(0.02, 0.03, 0.06), Color(0.40, 0.45, 0.54), Color(0.90, 0.92, 0.98)]),
		"res://data/art/grading/night.tres")
	_save(_make_grading(&"overcast", "Overcast Industrial (Default)", 1.02, 1.0, 1.08, 0.82,
		Color(0.46, 0.49, 0.51), 0.0015, 0.38, 0.72, 1.0,
		Color(0.86, 0.90, 0.95), 1.15, -36.0, -38.0,
		[Color(0.04, 0.045, 0.055), Color(0.48, 0.50, 0.50), Color(0.95, 0.96, 0.95)]),
		"res://data/art/grading/overcast.tres")
	_save(_make_grading(&"storm", "Heavy Storm & Ash", 0.96, 0.98, 1.14, 0.72,
		Color(0.24, 0.27, 0.30), 0.0026, 0.55, 0.45, 0.55,
		Color(0.68, 0.76, 0.84), 0.75, -28.0, -65.0,
		[Color(0.03, 0.04, 0.055), Color(0.44, 0.47, 0.50), Color(0.88, 0.92, 0.95)]),
		"res://data/art/grading/storm.tres")

	# Retro-industrial UI Theme with real SIL OFL fonts (Asset Spec 3, 8.6, 13 A1)
	_save(_build_theme(pal), "res://data/art/ui_theme.tres")

	print("gen_a1_art: generated palette, 8 master + trim + 6 terrain materials, 6 grading presets, and ui_theme")
	quit(0)


func _make_mat(sh: Shader, tex_slug: String, tint: Color, r_base: float, r_min: float, r_max: float,
		m_base: float, m_scale: float, uv_s: float, grime: float, rust: float, wear: float, wet: float,
		pal: ArtPalette, detail_nrm: String = "", ext: String = "jpg", triplanar: bool = true) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"albedo_tint", tint)
	mat.set_shader_parameter(&"roughness_base", r_base)
	mat.set_shader_parameter(&"roughness_min", r_min)
	mat.set_shader_parameter(&"roughness_max", r_max)
	mat.set_shader_parameter(&"metallic_base", m_base)
	mat.set_shader_parameter(&"metallic_scale", m_scale)
	mat.set_shader_parameter(&"uv_scale", uv_s)
	mat.set_shader_parameter(&"use_triplanar", triplanar)
	mat.set_shader_parameter(&"grime_amount", grime)
	mat.set_shader_parameter(&"grime_color", pal.grime_tint)
	mat.set_shader_parameter(&"rust_amount", rust)
	mat.set_shader_parameter(&"rust_color", pal.rust_tint)
	mat.set_shader_parameter(&"edge_wear", wear)
	mat.set_shader_parameter(&"wetness", wet)
	if tex_slug != "":
		var base: String = "res://assets/textures/materials/%s" % tex_slug
		var alb: Texture2D = load("%s_albedo.%s" % [base, ext]) as Texture2D
		var nrm: Texture2D = load("%s_normal.%s" % [base, ext]) as Texture2D
		var orm: Texture2D = load("%s_orm.%s" % [base, ext]) as Texture2D
		if alb != null and nrm != null and orm != null:
			mat.set_shader_parameter(&"has_textures", true)
			mat.set_shader_parameter(&"albedo_tex", alb)
			mat.set_shader_parameter(&"normal_tex", nrm)
			mat.set_shader_parameter(&"orm_tex", orm)
	if detail_nrm != "":
		var dn: Texture2D = load("res://assets/textures/materials/%s" % detail_nrm) as Texture2D
		if dn != null:
			mat.set_shader_parameter(&"has_detail_normal", true)
			mat.set_shader_parameter(&"detail_normal_tex", dn)
			mat.set_shader_parameter(&"detail_normal_scale", 4.5)
			mat.set_shader_parameter(&"detail_normal_strength", 0.42)
	return mat


func _make_grading(id: StringName, dname: String, exp_v: float, bright: float, contr: float, sat: float,
		fog_c: Color, fog_d: float, fog_sky: float, amb_e: float, sky_e: float,
		sun_c: Color, sun_e: float, pitch: float, yaw: float, lut_stops: Array[Color]) -> GradingPreset:
	var g := GradingPreset.new()
	g.id = id
	g.display_name = dname
	g.tonemap_exposure = exp_v
	g.tonemap_white = 6.0
	g.brightness = bright
	g.contrast = contr
	g.saturation = sat
	g.fog_enabled = true
	g.fog_color = fog_c
	g.fog_density = fog_d
	g.fog_sky_affect = fog_sky
	g.ambient_energy = amb_e
	g.sky_energy = sky_e
	g.sun_color = sun_c
	g.sun_energy = sun_e
	g.sun_pitch_deg = pitch
	g.sun_yaw_deg = yaw
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray(lut_stops)
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	tex.width = 64
	g.color_correction = tex
	return g


func _build_theme(pal: ArtPalette) -> Theme:
	var th := Theme.new()
	var body_font: Font = load("res://assets/ui/fonts/ChakraPetch-Regular.ttf") as Font
	var bold_font: Font = load("res://assets/ui/fonts/ChakraPetch-Bold.ttf") as Font
	var mono_font: Font = load("res://assets/ui/fonts/ShareTechMono-Regular.ttf") as Font
	if body_font:
		th.default_font = body_font
		th.default_font_size = 18

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(pal.ui_near_black.r, pal.ui_near_black.g, pal.ui_near_black.b, 0.94)
	panel_sb.border_color = Color(pal.ui_amber.r, pal.ui_amber.g, pal.ui_amber.b, 0.72)
	panel_sb.set_border_width_all(2)
	panel_sb.set_corner_radius_all(2)
	th.set_stylebox(&"panel", &"PanelContainer", panel_sb)

	var btn_norm := StyleBoxFlat.new()
	btn_norm.bg_color = Color(0.08, 0.085, 0.095, 0.95)
	btn_norm.border_color = Color(pal.ui_amber.r, pal.ui_amber.g, pal.ui_amber.b, 0.55)
	btn_norm.set_border_width_all(2)
	btn_norm.border_width_left = 5
	btn_norm.content_margin_left = 16.0
	btn_norm.content_margin_right = 16.0
	btn_norm.content_margin_top = 8.0
	btn_norm.content_margin_bottom = 8.0

	var btn_hover: StyleBoxFlat = btn_norm.duplicate() as StyleBoxFlat
	btn_hover.bg_color = Color(0.16, 0.13, 0.07, 0.98)
	btn_hover.border_color = pal.ui_amber

	var btn_pressed: StyleBoxFlat = btn_norm.duplicate() as StyleBoxFlat
	btn_pressed.bg_color = Color(0.28, 0.20, 0.05, 1.0)
	btn_pressed.border_color = pal.ui_amber

	var btn_dis: StyleBoxFlat = btn_norm.duplicate() as StyleBoxFlat
	btn_dis.bg_color = Color(0.05, 0.055, 0.06, 0.6)
	btn_dis.border_color = Color(0.25, 0.25, 0.26, 0.4)

	th.set_stylebox(&"normal", &"Button", btn_norm)
	th.set_stylebox(&"hover", &"Button", btn_hover)
	th.set_stylebox(&"focus", &"Button", btn_hover)
	th.set_stylebox(&"pressed", &"Button", btn_pressed)
	th.set_stylebox(&"disabled", &"Button", btn_dis)

	if bold_font:
		th.set_font(&"font", &"Button", bold_font)
	th.set_color(&"font_color", &"Button", pal.mech_off_white)
	th.set_color(&"font_hover_color", &"Button", pal.ui_amber)
	th.set_color(&"font_focus_color", &"Button", pal.ui_amber)
	th.set_color(&"font_pressed_color", &"Button", Color.WHITE)
	th.set_color(&"font_disabled_color", &"Button", Color(0.4, 0.4, 0.42))

	th.set_color(&"font_color", &"Label", pal.mech_off_white)
	if mono_font:
		th.set_font(&"normal_font", &"RichTextLabel", mono_font)
		th.set_font(&"mono_font", &"RichTextLabel", mono_font)
	th.set_color(&"default_color", &"RichTextLabel", pal.mech_off_white)
	return th


func _save(res: Resource, path: String) -> void:
	var err: Error = ResourceSaver.save(res, path)
	if err != OK:
		printerr("gen_a1_art: failed to save ", path, " err=", err)
		quit(1)
