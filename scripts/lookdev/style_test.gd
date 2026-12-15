class_name StyleTestScene
extends Node3D
## Asset Spec Milestone A1 Art Direction Lock showcase scene (scenes/lookdev/style_test.tscn):
## Combines the real Poly Haven CC0 HDRI sky, GradingPreset switcher (overcast/dusk/day/
## dawn/night/storm), all 8 unified PBR Master Materials (real Poly Haven textures +
## shared wear/grime shader), a 30 m retro-industrial mech reference, 1.8 m human reference,
## concrete/brick/glass/asphalt street block, organic kaiju hide boulder, chrome & grey
## calibration spheres, palette swatches, and a retro-phosphor UI typography card.

const HDRI_PATH: String = "res://assets/textures/skies/overcast_industrial_courtyard_1k.hdr"
const THEME_PATH: String = "res://data/art/ui_theme.tres"

var active_grading: StringName = &"overcast"
var _env: Environment = null
var _sun: DirectionalLight3D = null
var _grading_label: Label = null


func _ready() -> void:
	var req_g: String = DebugOverlay.setup_value("grading") if DebugOverlay else ""
	if req_g != "":
		active_grading = StringName(req_g)
	_build_lighting()
	_build_ground_and_street()
	_build_mech_reference()
	_build_city_corner()
	_build_organic_and_calibration()
	_build_camera()
	_build_hud_card()
	apply_grading(active_grading)


func _build_lighting() -> void:
	var sky_mat := PanoramaSkyMaterial.new()
	if ResourceLoader.exists(HDRI_PATH):
		sky_mat.panorama = load(HDRI_PATH) as Texture2D
	var sky := Sky.new()
	sky.sky_material = sky_mat

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.ssao_enabled = true
	_env.ssao_radius = 2.4
	_env.ssao_intensity = 1.4
	_env.glow_enabled = true
	_env.glow_intensity = 0.5
	_env.glow_bloom = 0.12
	_env.glow_hdr_threshold = 1.05

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = _env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.shadow_enabled = true
	_sun.directional_shadow_blend_splits = true
	add_child(_sun)


func apply_grading(preset_id: StringName) -> void:
	var g: GradingPreset = GradingPreset.load_preset(preset_id)
	if g == null:
		return
	active_grading = preset_id
	g.apply_to(_env, _sun)
	if _env != null:
		_env.ambient_light_color = g.fog_color.lerp(g.sun_color, 0.45)
		_env.ambient_light_sky_contribution = 0.45 if preset_id == &"dusk" or preset_id == &"night" else 0.85
	if _grading_label != null:
		_grading_label.text = "GRADING: %s  |  HDRI: OVERCAST INDUSTRIAL COURTYARD (CC0)" % g.display_name.to_upper()


func _mat(id: String) -> Material:
	var p: String = "res://data/art/materials/master_%s.tres" % id
	return load(p) as Material if ResourceLoader.exists(p) else MeshUtil.mat(Color(0.5, 0.5, 0.5))


func _build_ground_and_street() -> void:
	var road := PlaneMesh.new()
	road.size = Vector2(220.0, 220.0)
	MeshUtil.add(road, _mat("asphalt"), self, Vector3.ZERO)

	# Concrete sidewalk curb separating mech bay from building corner
	var curb := BoxMesh.new()
	curb.size = Vector3(44.0, 0.45, 22.0)
	MeshUtil.add(curb, _mat("concrete"), self, Vector3(16.0, 0.225, -18.0))


func _build_mech_reference() -> void:
	# 30 m blocky retro-industrial mech mockup showcasing olive drab painted metal,
	# rust-orange shoulder accent, bare steel hydraulics, rubber hoses, and amber cockpit visor.
	var pal: ArtPalette = ArtPalette.get_palette()
	var painted: ShaderMaterial = (_mat("metal_painted") as ShaderMaterial).duplicate() as ShaderMaterial
	var orange: ShaderMaterial = painted.duplicate() as ShaderMaterial
	orange.set_shader_parameter(&"albedo_tint", pal.mech_rust_orange * 1.4)
	var bare: Material = _mat("metal_bare")
	var rubber: Material = _mat("rubber")
	var glass: Material = _mat("glass")

	var mech := Node3D.new()
	mech.name = "RefMech_30m_Industrial"
	mech.position = Vector3(-12.0, 0.0, -8.0)
	mech.rotation_degrees.y = 22.0
	add_child(mech)

	# Feet & legs (0..14 m)
	for side: float in [-3.4, 3.4]:
		MeshUtil.box(Vector3(3.4, 1.8, 5.6), bare, mech, Vector3(side, 0.9, 0.6))
		MeshUtil.box(Vector3(2.8, 7.2, 3.0), painted, mech, Vector3(side, 5.2, 0.0))
		MeshUtil.box(Vector3(3.2, 2.2, 3.4), bare, mech, Vector3(side, 9.6, 0.2))
		MeshUtil.box(Vector3(2.6, 5.6, 2.8), painted, mech, Vector3(side, 13.0, 0.0))
		# Exposed hydraulic piston & rubber cable
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.35
		cyl.bottom_radius = 0.35
		cyl.height = 6.5
		MeshUtil.add(cyl, bare, mech, Vector3(side + (1.5 if side > 0.0 else -1.5), 6.2, -1.1))
		var hose := CylinderMesh.new()
		hose.top_radius = 0.22
		hose.bottom_radius = 0.22
		hose.height = 5.0
		MeshUtil.add(hose, rubber, mech, Vector3(side * 0.65, 11.5, -1.3))

	# Pelvis & chunky riveted torso (15..27 m)
	MeshUtil.box(Vector3(9.4, 3.2, 5.4), bare, mech, Vector3(0.0, 16.4, 0.0))
	MeshUtil.box(Vector3(10.8, 8.6, 7.2), painted, mech, Vector3(0.0, 22.0, 0.0))
	# Rust-orange industrial shoulder pauldrons & hazard stripe plate
	MeshUtil.box(Vector3(3.8, 3.6, 5.6), orange, mech, Vector3(-7.2, 24.4, 0.0))
	MeshUtil.box(Vector3(3.8, 3.6, 5.6), orange, mech, Vector3(7.2, 24.4, 0.0))
	MeshUtil.box(Vector3(4.6, 1.8, 1.2), glass, mech, Vector3(0.0, 23.4, 3.4))
	# Emissive warning beacon on cockpit brow (Asset Spec emissive discipline)
	var warn := MeshUtil.mat(pal.emissive_warning, 0.3, 0.0, pal.emissive_warning, 4.5)
	MeshUtil.box(Vector3(1.6, 0.38, 0.3), warn, mech, Vector3(0.0, 25.2, 3.65))
	# Head sensor turret (27..30 m)
	MeshUtil.box(Vector3(4.2, 3.0, 4.0), bare, mech, Vector3(0.0, 28.0, 0.2))
	# Right-arm autocannon barrel + heat glow tip
	MeshUtil.box(Vector3(2.4, 2.4, 7.5), bare, mech, Vector3(7.4, 18.2, 3.6))
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.45
	barrel.bottom_radius = 0.55
	barrel.height = 9.0
	var bmi: MeshInstance3D = MeshUtil.add(barrel, bare, mech, Vector3(7.4, 18.2, 10.5))
	bmi.rotation_degrees.x = 90.0
	var heat_mat := MeshUtil.mat(pal.emissive_heat_glow, 0.4, 0.2, pal.emissive_heat_glow, 3.2)
	MeshUtil.box(Vector3(0.95, 0.95, 1.2), heat_mat, mech, Vector3(7.4, 18.2, 14.5))

	# 1.8 m human reference standing near the right mech foot
	var hum := CapsuleMesh.new()
	hum.radius = 0.26
	hum.height = 1.8
	var hmat := MeshUtil.mat(pal.ui_amber, 0.6)
	MeshUtil.add(hum, hmat, self, Vector3(-4.2, 0.9, 1.5))


func _build_city_corner() -> void:
	var concrete: Material = _mat("concrete")
	var brick: Material = _mat("brick")
	var glass: Material = _mat("glass")
	var bare: Material = _mat("metal_bare")

	var corner := Node3D.new()
	corner.name = "CityCornerBlock"
	corner.position = Vector3(16.0, 0.45, -18.0)
	add_child(corner)

	# Concrete industrial office tower (28 m) with recessed curtain-wall glass bands
	MeshUtil.box(Vector3(14.0, 28.0, 12.0), concrete, corner, Vector3(-4.0, 14.0, 0.0))
	for fl: int in 6:
		MeshUtil.box(Vector3(14.2, 1.7, 10.6), glass, corner, Vector3(-4.0, 4.2 + float(fl) * 3.8, 0.8))
	# Adjacent gritty brick warehouse (13 m) with steel roof vents
	MeshUtil.box(Vector3(12.0, 13.0, 11.0), brick, corner, Vector3(9.5, 6.5, 1.0))
	MeshUtil.box(Vector3(4.0, 2.2, 3.2), bare, corner, Vector3(9.0, 14.1, 1.0))


func _build_organic_and_calibration() -> void:
	var pal: ArtPalette = ArtPalette.get_palette()
	# Wet scarred kaiju hide reference boulder + weak-point emissive fissure
	var organic_mesh := SphereMesh.new()
	organic_mesh.radius = 3.2
	organic_mesh.height = 5.4
	MeshUtil.add(organic_mesh, _mat("organic"), self, Vector3(2.5, 2.4, -4.5))
	var wp_mat := MeshUtil.mat(pal.emissive_weakpoint, 0.35, 0.0, pal.emissive_weakpoint, 4.0)
	MeshUtil.box(Vector3(1.8, 0.45, 0.6), wp_mat, self, Vector3(2.5, 3.1, -1.6))

	# Calibration spheres (chrome + 50% grey)
	var sph := SphereMesh.new()
	sph.radius = 1.35
	sph.height = 2.7
	var chrome := StandardMaterial3D.new()
	chrome.albedo_color = Color(0.95, 0.95, 0.95)
	chrome.metallic = 1.0
	chrome.roughness = 0.04
	MeshUtil.add(sph, chrome, self, Vector3(-2.5, 1.5, 7.5))

	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.5, 0.5, 0.5)
	grey.roughness = 0.5
	MeshUtil.add(sph, grey, self, Vector3(0.8, 1.5, 7.5))

	# 8 Master material swatch plinths along foreground right
	var swatch_ids: Array[String] = [
		"metal_painted", "metal_bare", "concrete", "brick",
		"asphalt", "glass", "rubber", "organic",
	]
	for i: int in swatch_ids.size():
		MeshUtil.box(Vector3(1.5, 2.2, 0.6), _mat(swatch_ids[i]), self, Vector3(4.5 + float(i) * 1.85, 1.1, 8.0))


func _build_camera() -> void:
	var cam := Camera3D.new()
	cam.name = "LookdevCamera"
	cam.fov = 52.0
	cam.far = 2000.0
	add_child(cam)
	cam.look_at_from_position(Vector3(1.5, 14.5, 45.0), Vector3(1.5, 13.5, -10.0))
	cam.make_current()


func _build_hud_card() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var root_ctl := Control.new()
	root_ctl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if ResourceLoader.exists(THEME_PATH):
		root_ctl.theme = load(THEME_PATH) as Theme
	layer.add_child(root_ctl)

	var pal: ArtPalette = ArtPalette.get_palette()
	var card := PanelContainer.new()
	card.position = Vector2(24.0, 20.0)
	card.custom_minimum_size = Vector2(640.0, 0.0)
	root_ctl.add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 16)
	margin.add_theme_constant_override(&"margin_right", 16)
	margin.add_theme_constant_override(&"margin_top", 10)
	margin.add_theme_constant_override(&"margin_bottom", 10)
	card.add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 4)
	margin.add_child(vb)

	var banner := Label.new()
	banner.text = "IRONHEART // A1 ART DIRECTION LOCK — USED FUTURE INDUSTRIAL"
	banner.add_theme_font_size_override(&"font_size", 28)
	banner.add_theme_color_override(&"font_color", pal.ui_amber)
	var bfont: Font = load("res://assets/ui/fonts/BarlowCondensed-ExtraBold.ttf") as Font
	if bfont:
		banner.add_theme_font_override(&"font", bfont)
	vb.add_child(banner)

	_grading_label = Label.new()
	_grading_label.text = "GRADING: OVERCAST INDUSTRIAL"
	_grading_label.add_theme_font_size_override(&"font_size", 15)
	var mfont: Font = load("res://assets/ui/fonts/ShareTechMono-Regular.ttf") as Font
	if mfont:
		_grading_label.add_theme_font_override(&"font", mfont)
	_grading_label.add_theme_color_override(&"font_color", pal.ui_green)
	vb.add_child(_grading_label)

	var info := Label.new()
	info.text = "SCALE: 30M MECH / 1.8M HUMAN  |  PBR: POLY HAVEN CC0  |  FONTS: SIL OFL 1.1"
	info.add_theme_font_size_override(&"font_size", 13)
	if mfont:
		info.add_theme_font_override(&"font", mfont)
	info.add_theme_color_override(&"font_color", pal.mech_off_white)
	vb.add_child(info)


## Capture hook: `--capture-setup=grading:dusk` (or day, overcast, dawn, night, storm).
func debug_capture_setup(setup: String) -> void:
	for tok: String in setup.split(","):
		if tok.begins_with("grading:"):
			apply_grading(StringName(tok.substr(8)))
