class_name Cockpit
extends Node3D
## Diegetic cockpit interior built around the pilot's eye point (spec v2.1 1 & 2):
## - Required nodes: Camera_Eye, GlassRegion_*, Strut_*, Screen_S1..S7, Panel_*, Light_*.
## - Glass HUD: GlassHudViewport (transparent SubViewport), one flat canvas over
##   the whole window (`hud_rect`); PostFx draws it on the panes, never on the
##   metal between them, with shaders/glass_hud.gdshader and `hud_projection`.
## - `project_world_to_glass` finds a world point on that canvas, and whether
##   it is seen through an intact pane or hides behind a strut.
## - All 7 required physical screens S1..S7 with SubViewport bindings and full
##   v2 7.3 panel controls with identical hotkey mirrors.

const EYE := Vector3(0.0, 0.45, -0.35)
const WINDOW_Z: float = -2.1
const WINDOW_SIZE := Vector2(4.8, 1.9)
const WINDOW_CENTER_Y: float = 0.45
const SCREEN_SIZE := Vector2(0.56, 0.35)
const SIDE_SCREEN_SIZE := Vector2(0.58, 0.36)
## The opening of the kit's screen bezel, and its outside.
const BEZEL := Vector2(0.54, 0.34)
const BEZEL_OUTER := Vector2(0.61, 0.41)
## Console screens render at this many pixels per layout pixel (crisp text and lines).
const SCREEN_SUPERSAMPLE: int = 2
const GLASS_HUD_SHADER: Shader = preload("res://shaders/glass_hud.gdshader")
## Glass HUD canvas pixels per tangent of the view: one is a screen pixel at
## 1080p in the default 100 degree view (960 / tan 50).
const HUD_PX: float = 806.0
## The glass HUD renders at this many pixels per canvas pixel.
const HUD_SUPERSAMPLE: float = 1.5
## Lamps above the window: caution, alarm, reactor, heat.
const LAMP_COLORS: Array[Color] = [Color(1.0, 0.65, 0.15), Color(1.0, 0.15, 0.1), Color(0.6, 1.0, 0.7), Color(1.0, 0.4, 0.1)]
## The cabin is dark: a weak cold lamp, the glow of the console screens and what
## daylight falls in at the window (per unit of the sky's ambient light).
const LIGHT_NORMAL := Color(0.6, 0.74, 0.8)
const LAMP_ENERGY: float = 2.0
const GLOW_ENERGY: float = 0.8
const DAY_ENERGY: float = 1.9
const SUN_ENERGY: float = 2.6  ## the sun's beam in the cabin, per unit of the sun's
const SUN_FROM: float = 9.0  ## it is lit from so far outside the window (m)
const SUN_RAY: float = 900.0  ## what stands within this (m) takes the sun away
const CLEAR_DAY: float = 0.62  ## the sky's ambient light on a clear day
const FLASH_SIDE: float = 1.5  ## a gun's fire lights the cabin from its own end of the window
const FIRE_LIGHT: float = 2.4  ## what burning fuel outside the window adds
const LIGHT_WARN := Color(1.0, 0.6, 0.2)
const LIGHT_CRIT := Color(1.0, 0.12, 0.08)
const LIGHT_LEAK := Color(0.7, 1.0, 0.75)
const LIGHT_FIRE := Color(1.0, 0.52, 0.2)
## Panel controls along the near edge of the console (spec v2 7.3): action,
## title, kind, colour. Every one mirrors a hotkey.
const PANEL: Array = [
	[&"preset_weapons", "WPN", PanelControl.Kind.BUTTON, Color(1.0, 0.35, 0.2)],
	[&"preset_shield", "SHLD", PanelControl.Kind.BUTTON, Color(0.3, 0.6, 1.0)],
	[&"preset_mobility", "MOB", PanelControl.Kind.BUTTON, Color(0.3, 1.0, 0.5)],
	[&"preset_balanced", "BAL", PanelControl.Kind.BUTTON, Color(0.9, 0.9, 0.9)],
	[&"repair", "REPAIR", PanelControl.Kind.BUTTON, Color(1.0, 0.8, 0.2)],
	[&"wiper_mode", "WIPERS", PanelControl.Kind.DIAL, Color(0.6, 0.8, 1.0)],
	[&"washer", "WASHER", PanelControl.Kind.BUTTON, Color(0.6, 0.8, 1.0)],
	[&"defrost", "DEFROST", PanelControl.Kind.DIAL, Color(1.0, 0.6, 0.3)],
	[&"vent", "VENT", PanelControl.Kind.LEVER, Color(0.3, 0.8, 1.0)],
	[&"overdrive", "OVERDRIVE", PanelControl.Kind.SWITCH, Color(1.0, 0.2, 0.1)],
	[&"support_1", "SUP 1", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
	[&"support_2", "SUP 2", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
	[&"support_3", "SUP 3", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
	[&"support_4", "SUP 4", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
]
const PICK_RADIUS: float = 0.06
const PANEL_WIDE: float = 0.19  ## m a control takes at its full size
## The cabin's share of the depth range, counted from the eye (Z_CLIP_SCALE):
## all of it is drawn in front of whatever is 6 cm from the eye or farther.
const IN_FRONT: float = 0.1
static var refraction: float = 1.0  ## PerfGovernor: how finely drops and cracks bend the view
static var wear: float = 1.0  ## PerfGovernor: how many layers of drops and frost there are
## What dangles in the cabin, by cockpit (&"" the common spots): its hook under the ceiling or a frame,
## the cord's length (m), the piece on it and how far that reaches down (m).
const HANGERS: Dictionary = {
	&"": [[Vector3(1.0, 1.85, -1.6), 0.45, "cockpit.part.hanger_mask", 0.5], [Vector3(-1.25, 1.85, -1.6), 0.45, "cockpit.part.hanger_cable", 0.3]],
	&"dome": [[Vector3(1.4, 1.33, -1.6), 0.1, "cockpit.part.hanger_mask", 0.5], [Vector3(-1.4, 1.33, -1.6), 0.15, "cockpit.part.hanger_cable", 0.3]],
}
const HANGER_CLEAR: float = 0.1  ## m its end keeps from the glass
const WIPER_OUT: float = 0.006  ## m the wiper blades lie before the glass
## Rain runs down the glass at this speed (m/s); so much airflow holds it, and more tears it off.
const RAIN_RUNS: float = 0.32
const RAIN_HELD: float = 32.0
## The glass care's warnings: GlassState.warned -> the banner and what to do.
const GLASS_WARNS: Dictionary[StringName, Array] = {
	&"frost": ["FROST BUILDUP", "DEFROST [%s]", &"defrost"], &"washer_empty": ["WASHER EMPTY", "WIPERS ONLY [%s]", &"wiper_mode"],
	&"acid_etching": ["ACID ETCHING", "WASH THE GLASS [%s]", &"washer"], &"wiper_worn": ["WIPER WORN", "REPAIR BAY", &""],
	&"wiper_broken": ["WIPER BROKEN", "REPAIR BAY", &""],
}

var mech: Mech = null
var def: CockpitDef = null
var eye_position: Vector3 = EYE
var view_coverage: Vector2 = Vector2.ZERO
var camera_eye: Marker3D = null
var glass: MeshInstance3D = null
var glass_state := GlassState.new()
var glass_regions: Array[GlassRegion] = []
var strut_boxes: Array[AABB] = []
var glass_hud_viewport: SubViewport = null
var glass_hud: HudCanvas = null
## The glass HUD's canvas seen from the eye, in tangents of the view (x right, y up).
var hud_rect := Rect2(-1.16, -0.21, 2.32, 0.66)
var hud_mat: ShaderMaterial = null  ## draws the canvas (on PostFx's layer)
var interior_light: OmniLight3D = null
var flash_light: OmniLight3D = null
var screen_glow: OmniLight3D = null
var day_light: OmniLight3D = null
var sun_beam: SpotLight3D = null  ## the sun through the window: only the cabin throws shadows in it
var sun_open: float = 0.0  ## how much of it no tower or kaiju hides
var _sun: DirectionalLight3D = null
var console_top: Node3D = null
var screens: Array[CockpitScreen] = []
var screen_quads: Array[MeshInstance3D] = []
var screen_map: Dictionary = {}  ## &"S1"..&"S7" -> CockpitScreen
var screen_quad_map: Dictionary = {}  ## &"S1"..&"S7" -> MeshInstance3D
var screen_sizes: Dictionary = {}  ## &"S1"..&"S7" -> Vector2
var alert: int = MechIntegrity.Alert.NORMAL
var hud_glitch_pulse: float = 0.0
var screen_jitter: float = 0.0
var exposure_multiplier: float = 1.0
var controls: Array[PanelControl] = []
var panel_active: bool = false
var cursor := Vector2(0.5, 0.75)
var hover: PanelControl = null

var _glass_mat: ShaderMaterial = null
var _wipers: Array[Node3D] = []
var _slid: float = 0.0
var _runs: float = 0.0
var _rinse: float = 0.0
var _cracks_hash: int = 0
var _sprays: int = 0  ## the washer's, at the last look
var _lamps: Array[BaseMaterial3D] = []
var _hangers: Array[Node3D] = []
var _hang_reach: Array[float] = []  ## m from the hook to the end of what hangs on it
var _swing: Array[Vector2] = []
var _swing_vel: Array[Vector2] = []
var _prev_pos: Vector3 = Vector3.INF
var _prev_vel: Vector3 = Vector3.ZERO
var _clock: float = 0.0
var _flicker: float = 1.0
var _flicker_wait: float = 0.0
var _flash_left: float = 0.0
var _flash_dur: float = 0.1
var _flash_peak: float = 0.0
var _burning: float = 0.0
var _hud_degradation: float = 0.0
var _hud_emp: float = 0.0
var _hud_power_dim: float = 1.0
var _rng := RandomNumberGenerator.new()
var _signals_connected: bool = false


func build(p_def: CockpitDef = null) -> void:
	_clear_interior()
	var bank: CockpitBank = CockpitBank.get_bank()
	var cap_cid: String = DebugOverlay.setup_value("cockpit")
	if cap_cid != "" and bank != null:
		def = bank.get_def(StringName(cap_cid))
	else:
		def = p_def if p_def != null else (bank.get_def(CockpitBank.DEFAULT_ID) if bank else null)
	if def:
		eye_position = def.eye_position
		hud_rect = def.hud_rect
		exposure_multiplier = def.exposure_multiplier()
		view_coverage = def.view_coverage()
	else:
		eye_position = EYE
		exposure_multiplier = 1.0
		view_coverage = Vector2(95.0, 50.0)

	camera_eye = Marker3D.new()
	camera_eye.name = "Camera_Eye"
	camera_eye.position = eye_position
	add_child(camera_eye)

	# The real interior (walls cut to its panes, struts, console) and the
	# dressing every cockpit shares (tools/derive_cockpit_kit.py).
	var kit: Node3D = ContentRegistry.instantiate_piece("cockpit.%s.interior" % String(def.id)) if def else null
	if kit != null:
		kit.name = "CockpitKitMesh"
		add_child(kit)
		var dressing: Node3D = ContentRegistry.instantiate_piece("cockpit.part.dressing")
		if dressing != null:
			kit.add_child(dressing)
		for mi: Node in kit.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# The struts' boxes occlude the glass HUD (the kit draws them).
	if def:
		for idx: int in def.struts.size():
			var st: Dictionary = def.struts[idx]
			var s_pos: Vector3 = st.get("center", Vector3.ZERO) as Vector3
			var s_sz: Vector3 = st.get("size", Vector3(0.12, 1.5, 0.2)) as Vector3
			var marker := Marker3D.new()
			marker.name = "Strut_%d" % idx
			marker.position = s_pos
			add_child(marker)
			strut_boxes.append(AABB(s_pos - s_sz * 0.5, s_sz))

	var p_origin: Vector3 = def.panel_origin if def and def.panel_origin != Vector3.ZERO else Vector3(0.0, -0.55, -1.6)
	var p_rot: Vector3 = def.panel_rot_deg if def else Vector3(28.0, 0.0, 0.0)
	var p_space: float = def.panel_spacing if def and def.panel_spacing > 0.05 else 0.20
	console_top = MeshUtil.pivot("ConsoleTop", self, p_origin)
	console_top.rotation_degrees = p_rot

	# Build all 7 required screens S1..S7 from CockpitDef.screen_layout (or default).
	if def and not def.screen_layout.is_empty():
		for kind: int in CockpitScreen.SCREEN_IDS.size():
			var sid: StringName = CockpitScreen.SCREEN_IDS[kind]
			var entry: Dictionary = def.screen_layout.get(sid, {}) as Dictionary
			var sp: Vector3 = entry.get("pos", Vector3((float(kind) - 3.0) * 0.55, -0.32, -1.7)) as Vector3
			var ssz: Vector2 = entry.get("size", SCREEN_SIZE) as Vector2
			if bool(entry.get("look_at_eye", true)):
				_add_angled_screen(kind, sp, ssz)
			else:
				_add_screen(kind, self, sp, entry.get("rot_deg", Vector3.ZERO) as Vector3, ssz)
	else:
		for i: int in 4:
			var pos := Vector3((float(i) - 1.5) * (SCREEN_SIZE.x + 0.08), 0.08, -0.24)
			_add_screen(i, console_top, pos, Vector3(-90.0, 0.0, 0.0), SCREEN_SIZE)
		_add_angled_screen(CockpitScreen.Kind.COMMS, Vector3(-1.45, -0.18, -1.35), SIDE_SCREEN_SIZE)
		_add_angled_screen(CockpitScreen.Kind.SUPPORT, Vector3(1.45, -0.18, -1.35), SIDE_SCREEN_SIZE)
		_add_angled_screen(CockpitScreen.Kind.FEED, Vector3(1.55, 0.42, -1.25), SIDE_SCREEN_SIZE)

	# Warning lamps above the window (Light_*): the kit lamp, its lens lit per alert.
	var wy1: float = WINDOW_CENTER_Y + WINDOW_SIZE.y * 0.5
	for i: int in LAMP_COLORS.size():
		var lamp: Node3D = ContentRegistry.instantiate_piece("cockpit.part.lamp")
		lamp.name = "Light_Lamp_%d" % i
		lamp.position = Vector3((float(i) - 1.5) * 0.28, wy1 + 0.13, WINDOW_Z + 0.12)
		add_child(lamp)
		var m := MeshUtil.retint(lamp, "M_Light", LAMP_COLORS[i] * 0.25, LAMP_COLORS[i], 0.0)
		if m != null:
			_lamps.append(m)

	# Hanging items: the gas mask and a loose cable, swinging on their cords.
	for h: Array in HANGERS.get(def.id if def else &"", HANGERS[&""]):
		var pivot := MeshUtil.pivot("Hanger%d" % _hangers.size(), self, h[0] as Vector3)
		var cord: Node3D = ContentRegistry.instantiate_piece("cockpit.part.hanger_cable")
		cord.scale.y = float(h[1]) / 0.3
		pivot.add_child(cord)
		var thing: Node3D = ContentRegistry.instantiate_piece(String(h[2]))
		thing.position.y = -float(h[1])
		pivot.add_child(thing)
		_hangers.append(pivot)
		_hang_reach.append(float(h[1]) + float(h[3]))
		_swing.append(Vector2.ZERO)
		_swing_vel.append(Vector2.ZERO)

	# GlassHudViewport + diegetic Glass HUD + GlassRegions from CockpitDef.
	_build_glass_hud_viewport()
	_build_glass_regions_from_def()
	_fit_glass_hud()

	interior_light = _light("Light_Interior", def.light_positions[0] if def and def.light_positions.size() > 0 else Vector3(0.0, 1.5, 0.2),
		4.5, LIGHT_NORMAL)
	flash_light = _light("Light_ImpactFlash", def.light_positions[1] if def and def.light_positions.size() > 1 else Vector3(0.0, 0.8, -1.6),
		6.0, Color(1.0, 0.85, 0.55))
	screen_glow = _light("Light_Screens", Vector3(0.0, -0.05, -1.15), 2.2, Color(1.0, 0.7, 0.4))
	day_light = _light("Light_Day", Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z - 0.6), 5.0, Color(0.75, 0.85, 1.0))
	flash_light.shadow_enabled = true
	flash_light.shadow_caster_mask = Layers.RENDER_CABIN
	sun_beam = SpotLight3D.new()
	sun_beam.name = "Light_Sun"
	sun_beam.light_cull_mask = Layers.RENDER_CABIN
	sun_beam.shadow_caster_mask = Layers.RENDER_CABIN
	sun_beam.shadow_enabled = true
	sun_beam.spot_range = SUN_FROM * 1.6
	sun_beam.spot_attenuation = 0.0
	sun_beam.spot_angle = 16.0
	sun_beam.light_energy = 0.0
	add_child(sun_beam)

	for i: int in PANEL.size():
		var c := PanelControl.new()
		c.name = "Panel_%s" % String(PANEL[i][0])
		console_top.add_child(c)
		c.build(PANEL[i][0] as StringName, PANEL[i][1] as String, int(PANEL[i][2]), PANEL[i][3] as Color)
		c.position = Vector3((float(i) - float(PANEL.size() - 1) * 0.5) * p_space, 0.06, 0.18)
		c.scale = Vector3.ONE * minf(p_space / PANEL_WIDE, 1.0)
		controls.append(c)

	# Indoors: neither sun nor sky lights the cabin or shines in its metal, and
	# nothing outside is ever drawn over it, however close it comes.
	for n: Node in find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).layers = Layers.RENDER_CABIN
		if (n as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED  # its walls face inwards
		if n is Label3D:
			(n as Label3D).no_depth_test = true
		var mi := n as MeshInstance3D
		if mi == null:
			continue
		for i: int in mi.get_surface_override_material_count():
			var m := mi.get_active_material(i) as BaseMaterial3D
			if m != null:
				m.disable_ambient_light = true
				m.use_z_clip_scale = true
				m.z_clip_scale = IN_FRONT

	if not _signals_connected:
		_signals_connected = true
		Events.glass_impact.connect(_on_glass_impact)
		glass_state.warned.connect(_on_glass_warned)
		Events.glass_splatter.connect(_splatter)
		Settings.changed.connect(_on_settings_changed)
		Events.explosion.connect(_on_explosion)
		Events.building_collapse_started.connect(_on_collapse)
		Events.mech_damaged.connect(_on_mech_damaged)
		Events.mech_footstep.connect(func(_p: Vector3, side: int) -> void: _kick(Vector2(0.0, 0.6 * float(side))))


## One of the cabin's own lights, dark until it is given energy.
func _light(p_name: String, at: Vector3, reach: float, color: Color) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = p_name
	l.position = at
	l.omni_range = reach
	l.light_color = color
	l.light_energy = 0.0
	l.light_cull_mask = Layers.RENDER_CABIN
	add_child(l)
	return l


func _clear_interior() -> void:
	for c: Node in get_children():
		if c.name == "Head":
			continue
		remove_child(c)
		c.queue_free()
	glass_regions.clear()
	strut_boxes.clear()
	screens.clear()
	screen_quads.clear()
	screen_map.clear()
	screen_quad_map.clear()
	screen_sizes.clear()
	controls.clear()
	_lamps.clear()
	_hangers.clear()
	_wipers.clear()
	_hang_reach.clear()
	_swing.clear()
	_swing_vel.clear()
	glass = null
	_glass_mat = null
	glass_hud_viewport = null
	glass_hud = null
	hud_mat = null


func _build_glass_hud_viewport() -> void:
	glass_hud_viewport = SubViewport.new()
	glass_hud_viewport.name = "GlassHudViewport"
	glass_hud_viewport.size_2d_override_stretch = true
	glass_hud_viewport.transparent_bg = true
	glass_hud_viewport.disable_3d = true
	glass_hud_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(glass_hud_viewport)
	glass_hud = HudCanvas.new()
	glass_hud.name = "GlassHud"
	glass_hud.mech = mech
	glass_hud.cockpit = self
	glass_hud_viewport.add_child(glass_hud)
	hud_mat = ShaderMaterial.new()
	hud_mat.shader = GLASS_HUD_SHADER
	hud_mat.set_shader_parameter(&"hud_tex", glass_hud_viewport.get_texture())


## Sizes the HUD's canvas to the window; a larger HUD scale leaves it fewer,
## bigger pixels.
func _fit_glass_hud() -> void:
	var px: Vector2 = hud_rect.size * HUD_PX
	var canvas := Vector2i((px / clampf(Settings.hud_scale, 0.8, 1.5)).round())
	glass_hud_viewport.size = Vector2i((px * HUD_SUPERSAMPLE).round())
	glass_hud_viewport.size_2d_override = canvas
	glass_hud.size = Vector2(canvas)
	hud_mat.set_shader_parameter(&"px", Vector2.ONE / glass_hud.size)
	var corners: Array[Vector4] = []
	for r: GlassRegion in glass_regions:
		for o: Rect2 in [r.opening, r.more_glass]:
			var a: Vector2 = hud_px(Vector2(o.position.x, o.end.y)) / glass_hud.size
			var b: Vector2 = hud_px(Vector2(o.end.x, o.position.y)) / glass_hud.size
			corners.append(Vector4(a.x, a.y, b.x, b.y))
	corners.resize(8)
	hud_mat.set_shader_parameter(&"panes", corners)


## A direction (tangents of the view from the eye) in glass HUD canvas pixels.
func hud_px(at: Vector2) -> Vector2:
	return Vector2(at.x - hud_rect.position.x, hud_rect.end.y - at.y) / hud_rect.size * glass_hud.size


## The intact panes' clear glass in canvas pixels: what the default view shows
## of it, or all of it (`whole`).
func hud_panes(whole: bool = false) -> Array[Rect2]:
	var half := Vector2(1.0, 9.0 / 16.0) * tan(deg_to_rad(Settings.fov) * 0.5)
	var out: Array[Rect2] = []
	for r: GlassRegion in glass_regions:
		var o: Rect2 = r.opening if whole else r.opening.intersection(Rect2(-half, half * 2.0))
		if not r.shattered and o.has_area():
			var at: Vector2 = hud_px(Vector2(o.position.x, o.end.y))
			out.append(Rect2(at, hud_px(Vector2(o.end.x, o.position.y)) - at))
	return out


func _build_glass_regions_from_def() -> void:
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = load("res://shaders/cockpit_glass.gdshader") as Shader
	_glass_mat.set_shader_parameter(&"in_front", IN_FRONT)
	_glass_mat.render_priority = Material.RENDER_PRIORITY_MAX  # over the smoke outside
	var blood: FluidProfile = FluidProfile.get_profile(&"blood")
	for k: String in ["fresh", "venous", "dried"]:
		_glass_mat.set_shader_parameter(StringName("blood_" + k), blood.get(k))
	_glass_mat.set_shader_parameter(&"venous_time", blood.venous_time)
	_glass_mat.set_shader_parameter(&"dry_time", blood.dry_time)
	for map: String in ["frost", "drops", "grime", "wear", "cracks"]:
		_glass_mat.set_shader_parameter(StringName(map + "_tex"), load("res://assets/textures/vfx/glass_%s.png" % map))
	_glass_mat.set_shader_parameter(&"drops_when", load("res://assets/textures/vfx/glass_drops.png"))

	if def and not def.glass_panes.is_empty():
		for pane: Dictionary in def.glass_panes:
			var rot_d: Vector3 = pane.get("rot_deg", Vector3.ZERO) as Vector3
			var b := Basis.from_euler(Vector3(deg_to_rad(rot_d.x), deg_to_rad(rot_d.y), deg_to_rad(rot_d.z)))
			var region := GlassRegion.make(
				pane.get("id", &"pane") as StringName,
				pane.get("center", Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z)) as Vector3,
				pane.get("size", Vector2(2.0, 1.4)) as Vector2,
				pane.get("opening", Rect2()) as Rect2,
				b,
				float(pane.get("hp", 100.0)),
				int(pane.get("seed", 1))
			)
			region.more_glass = pane.get("more_glass", Rect2()) as Rect2
			_attach_glass_region(region)
	else:
		var region := GlassRegion.make(&"main", Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z),
			WINDOW_SIZE, hud_rect, Basis.IDENTITY, 100.0, 1)
		_attach_glass_region(region)
	if not glass_regions.is_empty():
		glass = glass_regions[0].glass_mesh
		var sizes: Array[Vector2] = []
		sizes.assign(glass_regions.map(func(r: GlassRegion) -> Vector2: return r.size))
		var arms: Array[int] = []
		arms.assign(glass_regions.map(_arms))
		glass_state.film.use(sizes, true, arms)
		_glass_mat.set_shader_parameter(&"film", glass_state.film.shown)


## Damages the glass pane nearest to `hit_world` (shattering removes HUD on that pane).
func damage_glass_region(hit_world: Vector3, amount: float) -> GlassRegion:
	if glass_regions.is_empty() or amount <= 0.0:
		return null
	var hit_local: Vector3 = to_local(hit_world) if is_inside_tree() else hit_world
	var best: GlassRegion = null
	var best_d: float = INF
	for r: GlassRegion in glass_regions:
		if r.shattered:
			continue
		var d: float = r.local_center.distance_squared_to(hit_local)
		if d < best_d:
			best_d = d
			best = r
	if best:
		best.apply_damage(amount)
		_sync_glass_hud_uniforms()
	return best


func swap_cockpit(new_def: CockpitDef) -> void:
	build(new_def)
	if mech and mech.rig:
		mech.rig.position = eye_position


func _attach_glass_region(region: GlassRegion) -> void:
	# Physical glass surface (cracks, blood, rain, wiper).
	var g_mesh := MeshInstance3D.new()
	g_mesh.name = "GlassRegion_%s" % String(region.id)
	var q := QuadMesh.new()
	q.size = region.size
	g_mesh.mesh = q
	g_mesh.position = region.local_center
	g_mesh.basis = region.local_basis
	g_mesh.material_override = _glass_mat
	g_mesh.set_instance_shader_parameter(&"aspect", region.size.x / region.size.y)
	g_mesh.set_instance_shader_parameter(&"tall", region.size.y)
	g_mesh.set_instance_shader_parameter(&"pane", float(glass_regions.size()))
	g_mesh.set_instance_shader_parameter(&"arms", float(_arms(region)))
	g_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(g_mesh)
	for i: int in 2:  # its wipers, before the glass; the blades reach to GlassFilm's arc
		if _arms(region) >> i & 1 == 0:
			continue
		var pane := GlassFilm.Pane.new(region.size, _arms(region))
		var side: float = 1.0 if i == 1 else -1.0
		var axle := MeshUtil.pivot("Wiper%d" % _wipers.size(), g_mesh, Vector3(side * (region.size.x * 0.5 - pane.side() * region.size.y), -0.58 * region.size.y, -WIPER_OUT))
		var arm: Node3D = ContentRegistry.instantiate_piece("cockpit.part.wiper")
		arm.set_meta(&"turn", Vector3(side, pane.most(), pane.reach() * region.size.y))
		axle.add_child(arm)
		_wipers.append(arm)
	region.glass_mesh = g_mesh
	region.glass_mat = _glass_mat
	glass_regions.append(region)


## The windows have a wiper at each corner, a side pane the one next to the windows.
func _arms(r: GlassRegion) -> int:
	return GlassFilm.Arms.BOTH if absf(r.local_center.x) < 0.5 else (GlassFilm.Arms.RIGHT if r.local_center.x < 0.0 else GlassFilm.Arms.LEFT)


func _add_angled_screen(kind: int, pos: Vector3, sz: Vector2) -> void:
	var to_eye: Vector3 = (eye_position - pos).normalized()
	var scr_basis := Basis.looking_at(-to_eye, Vector3.UP)
	_add_screen_basis(kind, self, pos, scr_basis, sz)


func _add_screen(kind: int, parent: Node3D, at: Vector3, rot_deg: Vector3, sz: Vector2) -> void:
	var b := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	_add_screen_basis(kind, parent, at, b, sz)


func _add_screen_basis(kind: int, parent: Node3D, at: Vector3, scr_basis: Basis, sz: Vector2) -> void:
	var sid: StringName = CockpitScreen.SCREEN_IDS[clampi(kind, 0, CockpitScreen.SCREEN_IDS.size() - 1)]
	var sub := SubViewport.new()
	sub.name = "Viewport_%s" % String(sid)
	sub.size = CockpitScreen.SIZE * SCREEN_SUPERSAMPLE  # drawn at SIZE, rasterised finer
	sub.size_2d_override = CockpitScreen.SIZE
	sub.size_2d_override_stretch = true
	sub.disable_3d = true
	sub.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(sub)
	var screen := CockpitScreen.new()
	screen.name = "Content_%s" % String(sid)
	screen.kind = kind
	screen.screen_id = sid
	screen.mech = mech
	sub.add_child(screen)
	screens.append(screen)
	screen_map[sid] = screen
	var quad := MeshInstance3D.new()
	quad.name = "Screen_%s" % String(sid)
	var mesh := QuadMesh.new()
	mesh.size = sz
	quad.mesh = mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = sub.get_texture()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	quad.material_override = m
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.position = at
	quad.basis = scr_basis
	parent.add_child(quad)
	screen_quads.append(quad)
	screen_quad_map[sid] = quad
	screen_sizes[sid] = sz
	var bz: Node3D = ContentRegistry.instantiate_piece("cockpit.part.bezel")  # framed for 0.54 x 0.34 m
	bz.position = at
	bz.basis = scr_basis * Basis.from_scale(Vector3(sz.x / BEZEL.x, sz.y / BEZEL.y, 1.0))
	parent.add_child(bz)


func screen_by_id(sid: StringName) -> CockpitScreen:
	return screen_map.get(sid, null) as CockpitScreen


func screen_quad_by_id(sid: StringName) -> MeshInstance3D:
	return screen_quad_map.get(sid, null) as MeshInstance3D


# --- glass projection algorithm (spec v2.1 1.3) ----------------------------------

## Where `world_pos` shows on the glass HUD's canvas, seen from the pilot's eye.
## Returns {uv: canvas UV (outside 0..1 off the canvas, far out for a point
## behind the pilot), front: ahead of the eye, on_glass: on the window and not
## in a shattered pane, visible: through an intact pane with no strut before
## it, occluded_by_strut}.
func project_world_to_glass(world_pos: Vector3, custom_eye_world: Vector3 = Vector3.INF) -> Dictionary:
	var eye: Vector3 = eye_position
	var target: Vector3 = world_pos
	if is_inside_tree():
		var eye_world: Vector3 = to_global(eye_position)
		if custom_eye_world.is_finite():
			eye_world = custom_eye_world
		elif mech and mech.rig:
			eye_world = mech.rig.global_position.lerp(eye_world, clampf(Settings.hud_stabilisation, 0.0, 1.0))
		eye = to_local(eye_world)
		target = to_local(world_pos)
	elif custom_eye_world.is_finite():
		eye = custom_eye_world
	var ray: Vector3 = target - eye
	var front: bool = ray.z < -0.05
	var at: Vector2  # tangents from the nominal eye, on the window's plane
	if front:
		var hit: Vector3 = eye + ray * ((WINDOW_Z - eye.z) / ray.z) - eye_position
		at = Vector2(hit.x, hit.y) / (eye_position.z - WINDOW_Z)
	else:
		var side := Vector2(ray.x, ray.y)
		at = (side.normalized() if side.length_squared() > 0.0001 else Vector2(0.0, -1.0)) * 40.0
	var uv: Vector2 = Vector2(at.x - hud_rect.position.x, hud_rect.end.y - at.y) / hud_rect.size
	var intact: bool = false
	var broken: bool = false
	for r: GlassRegion in glass_regions:
		if r.hit_by(eye, ray):
			broken = broken or r.shattered
			intact = intact or not r.shattered
	var strut: bool = strut_boxes.any(func(box: AABB) -> bool: return box.intersects_ray(eye, ray) != null)
	return {
		"uv": uv,
		"front": front,
		"on_glass": front and Rect2(0.0, 0.0, 1.0, 1.0).has_point(uv) and (intact or not broken),
		"visible": intact and not strut,
		"occluded_by_strut": strut,
	}


## Screen UV to glass HUD canvas UV (homogeneous) through `cam`: the pixel's
## ray from the camera, met with the window's plane.
func hud_projection(cam: Camera3D, aspect: float) -> Basis:
	var half: float = tan(deg_to_rad(cam.fov) * 0.5)
	var ray: Basis = global_basis.inverse() * cam.global_basis \
		* Basis(Vector3(2.0 * half * aspect, 0.0, 0.0), Vector3(0.0, -2.0 * half, 0.0), Vector3(-half * aspect, half, -1.0))
	var from: Vector3 = to_local(cam.global_position)
	var depth: float = eye_position.z - WINDOW_Z
	var k: Vector2 = Vector2(from.z - WINDOW_Z, from.z - WINDOW_Z) / (depth * hud_rect.size)
	var shift := Vector2((from.x - eye_position.x) / depth - hud_rect.position.x,
		hud_rect.end.y - (from.y - eye_position.y) / depth) / hud_rect.size
	return Basis(Vector3(k.x, 0.0, 0.0), Vector3(0.0, -k.y, 0.0), Vector3(-shift.x, -shift.y, -1.0)) * ray


func set_glass_hud_state(degradation: float, emp: float, power_dim: float) -> void:
	_hud_degradation = clampf(degradation, 0.0, 1.0)
	_hud_emp = clampf(emp, 0.0, 1.0)
	_hud_power_dim = clampf(power_dim, 0.15, 1.0)
	_sync_glass_hud_uniforms()


func _sync_glass_hud_uniforms() -> void:
	var red_flk: float = 1.0 if (Settings.reduced_flicker or Settings.reduced_effects) else 0.0
	var state := Vector4.ZERO
	for i: int in mini(glass_regions.size(), 4):
		state[i] = 2.0 if glass_regions[i].shattered else glass_regions[i].damage_fraction()
	hud_mat.set_shader_parameter(&"brightness", Settings.hud_brightness)
	hud_mat.set_shader_parameter(&"contrast", Settings.hud_contrast)
	hud_mat.set_shader_parameter(&"degradation", _hud_degradation)
	hud_mat.set_shader_parameter(&"emp", _hud_emp)
	hud_mat.set_shader_parameter(&"power_dim", _hud_power_dim)
	hud_mat.set_shader_parameter(&"crack_amount", clampf(glass_state.damage(), 0.0, 1.0))
	hud_mat.set_shader_parameter(&"pane_damage", state)
	hud_mat.set_shader_parameter(&"reduced_flicker", red_flk)


func shattered_fraction() -> float:
	if glass_regions.is_empty():
		return 0.0
	var total: float = 0.0
	var broken: float = 0.0
	for r: GlassRegion in glass_regions:
		total += r.area
		if r.shattered:
			broken += r.area
	return broken / maxf(total, 0.001)


# --- panel mode & tactical table -------------------------------------------------

var hover_schematic_part: StringName = &""


func update_panel(input: MechInput, cam: Camera3D) -> void:
	panel_active = input.panel
	glass_hud.peek = input.peek or input.panel
	hover = null
	hover_schematic_part = &""
	if input.panel:
		var view: Vector2 = get_viewport().get_visible_rect().size
		cursor = (cursor + input.cursor_delta / view).clamp(Vector2.ZERO, Vector2.ONE)
		hover = pick(cam, cursor * view)
		if hover == null and cam and mech:
			hover_schematic_part = schematic_part(cam, cursor * view)
		if input.panel_click and hover:
			click(hover, input)
		elif input.panel_click and hover_schematic_part != &"":
			input.schematic_part = hover_schematic_part
		elif input.panel_click and cam and mech:
			input.mark = tactical_point(cam, cursor * view)
	for c: PanelControl in controls:
		if c.on:
			input.press(c.action)


func click(c: PanelControl, input: MechInput) -> void:
	if c.activate() and c.kind != PanelControl.Kind.LEVER:
		input.press(c.action)


func schematic_part(cam: Camera3D, at: Vector2) -> StringName:
	var quad: MeshInstance3D = screen_quad_by_id(&"S1")
	if quad == null:
		return &""
	var sz: Vector2 = screen_sizes.get(&"S1", SCREEN_SIZE) as Vector2
	var hit: Variant = Plane(quad.global_basis.z.normalized(), quad.global_position) \
		.intersects_ray(cam.project_ray_origin(at), cam.project_ray_normal(at))
	if hit == null:
		return &""
	var local: Vector3 = quad.global_transform.affine_inverse() * (hit as Vector3)
	var uv := Vector2(local.x / sz.x + 0.5, 0.5 - local.y / sz.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return &""
	return CockpitScreen.schematic_part_at(uv * Vector2(CockpitScreen.SIZE))


func tactical_point(cam: Camera3D, at: Vector2) -> Vector3:
	var quad: MeshInstance3D = screen_quad_by_id(&"S2")
	if quad == null:
		return Vector3.INF
	var sz: Vector2 = screen_sizes.get(&"S2", SCREEN_SIZE) as Vector2
	var hit: Variant = Plane(quad.global_basis.z.normalized(), quad.global_position) \
		.intersects_ray(cam.project_ray_origin(at), cam.project_ray_normal(at))
	if hit == null:
		return Vector3.INF
	var local: Vector3 = quad.global_transform.affine_inverse() * (hit as Vector3)
	var uv := Vector2(local.x / sz.x + 0.5, 0.5 - local.y / sz.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return Vector3.INF
	return CockpitScreen.radar_world(uv * Vector2(CockpitScreen.SIZE), mech.global_position, mech.torso_world_yaw())


func pick(cam: Camera3D, at: Vector2) -> PanelControl:
	var best: PanelControl = null
	var best_d: float = PICK_RADIUS * get_viewport().get_visible_rect().size.y
	for c: PanelControl in controls:
		if cam.is_position_behind(c.global_position):
			continue
		var d: float = cam.unproject_position(c.global_position).distance_to(at)
		if d < best_d:
			best = c
			best_d = d
	return best


func break_random() -> void:
	var ok: Array[PanelControl] = controls.filter(func(c: PanelControl) -> bool: return not c.broken)
	if not ok.is_empty():
		ok[_rng.randi() % ok.size()].break_off()


## The glass care's controls (spec v2.5 2.3).
func mind_glass(input: MechInput) -> void:
	var g := glass_state
	if input.wipe_pressed:
		g.start_wipe()
	if input.wiper_mode_pressed:
		g.turn_dial((g.dial + 1) % GlassState.Dial.size())
		AudioManager.play(&"dial_click")
	if input.defrost_pressed:
		g.turn_heating((g.heating + 1) % GlassState.Heating.size())
		AudioManager.play(&"dial_click")
	if input.washer_pressed:
		g.spray()


## Every sweep is heard, wet or dry; so are the washer, the heating and the ice it cracks.
func _hear_wipers(was: float, delta: float) -> void:
	AudioManager.loop(&"defrost_fan", 0.5 * float(glass_state.heating), 0.85 + 0.15 * float(glass_state.heating))
	if glass_state.sprays < _sprays:
		AudioManager.play(&"washer_spray")
	_sprays = glass_state.sprays
	if glass_state.heating and glass_state.frost > 0.08 and _rng.randf() < delta * 1.5:
		AudioManager.play(&"ice_crack")
	if glass_state.wipe >= 0.0 and (was < 0.0 or glass_state.wipe < was):
		var wet: float = maxf(glass_state.wet, glass_state.blood * 8.0)
		AudioManager.play(&"wiper_wet" if wet > 0.3 or glass_state.washer else (&"wiper" if wet > 0.05 else &"wiper_dry"))


## A hit cracks the glass where it was seen from the seat (`uv` of the screen).
func _on_glass_impact(uv: Vector2, strength: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var best: int = 0
	var at: Vector2 = uv
	var off: float = INF
	if cam:
		var px: Vector2 = uv * get_viewport().get_visible_rect().size
		var from: Vector3 = to_local(cam.project_ray_origin(px))
		var ray: Vector3 = global_basis.inverse() * cam.project_ray_normal(px)
		for k: int in glass_regions.size():
			var r: GlassRegion = glass_regions[k]
			var hit: Variant = Plane(r.local_basis.z, r.local_center).intersects_ray(from, ray)
			if hit == null:
				continue
			var p: Vector3 = ((hit as Vector3) - r.local_center) * r.local_basis
			var there := Vector2(p.x / r.size.x + 0.5, 0.5 - p.y / r.size.y)
			var d: float = there.distance_to(there.clamp(Vector2.ZERO, Vector2.ONE))
			if d < off:
				off = d
				best = k
				at = there.clamp(Vector2.ONE * 0.03, Vector2.ONE * 0.97)
	glass_state.impact(at, strength, best)
	if at.y > 0.8 and strength > 0.4:
		glass_state.strike_wiper(strength * 0.3)


func _on_glass_warned(what: StringName) -> void:
	var w: Array = GLASS_WARNS[what]
	Comms.say(what)
	var sub: String = tr(str(w[1]))
	glass_hud.push_banner(what, tr(str(w[0])), sub % Bindings.key(w[2]) if sub.contains("%s") else sub, 3, 2.6)


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"pilot_at", Vector4.ZERO)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"cockpit.process", probe_t0)


func _probed_process(delta: float) -> void:
	if mech == null:
		return
	_clock += delta
	var eye: Vector3 = to_global(eye_position)
	RenderingServer.global_shader_parameter_set(&"pilot_at", Vector4(eye.x, eye.y, eye.z, 1.0))  # MasterOrganic: stays out
	RenderingServer.global_shader_parameter_set(&"pilot_ahead", -global_basis.z)
	_blow_on_glass()
	var was: float = glass_state.wipe
	glass_state.auto = 1.0 if mech.stats.auto_clear > 0.0 else (2.5 if Settings.glass_assist else 0.0)
	glass_state.tick(delta)
	for c: PanelControl in controls:
		if c.kind == PanelControl.Kind.DIAL:
			c.point(glass_state.dial if c.action == &"wiper_mode" else glass_state.heating)
	_hear_wipers(was, delta)
	_hear_glass(delta)
	hud_glitch_pulse = move_toward(hud_glitch_pulse, 0.0, delta * 3.5)
	screen_jitter = move_toward(screen_jitter, 0.0, delta * 5.0)
	if flash_light:
		if _flash_left > 0.0:
			_flash_left = maxf(_flash_left - delta, 0.0)
			var k: float = _flash_left / maxf(_flash_dur, 0.01)
			flash_light.light_energy = _flash_peak * k * k
		else:
			flash_light.light_energy = 0.0
		if _burning > 0.0:  # a steady light that only trembles: no flash
			_burning = maxf(_burning - delta * 5.0, 0.0)
			flash_light.light_energy = maxf(flash_light.light_energy,
				FIRE_LIGHT * _burning * Settings.flash_intensity * (0.88 + 0.08 * sin(_clock * 23.0) + 0.04 * sin(_clock * 61.0)))
	var g_dmg: float = maxf(maxf(glass_state.damage(), shattered_fraction()), 1.0 - mech.integrity.fraction(&"cockpit"))
	AudioManager.set_glass_damage(g_dmg)
	alert = mech.integrity.alert(mech.heat.is_warning(), mech.heat.is_overheated())
	_update_light(delta)
	_update_lamps()
	_update_hangers(delta)
	_sync_glass_hud_uniforms()
	var g := glass_state
	if _glass_mat:
		if g.cracks.hash() != _cracks_hash:
			_cracks_hash = g.cracks.hash()
			var packed: Array[Vector4] = g.cracks.duplicate()
			packed.resize(GlassState.MAX_CRACKS)
			_glass_mat.set_shader_parameter(&"cracks", packed)
			_glass_mat.set_shader_parameter(&"crack_count", g.cracks.size())
		if not g.etches.is_empty():
			var eaten: Array[Vector4] = g.etches.duplicate()
			eaten.resize(GlassState.MAX_ETCHES)
			_glass_mat.set_shader_parameter(&"etches", eaten)
		_glass_mat.set_shader_parameter(&"etch_count", g.etches.size())
		_glass_mat.set_shader_parameter(&"now", g.film.time)
		_glass_mat.set_shader_parameter(&"coats", g.coats)
		_glass_mat.set_shader_parameter(&"frost", g.frost)
		_glass_mat.set_shader_parameter(&"fog", g.fog)
		_glass_mat.set_shader_parameter(&"scratched", g.scratches)
		_glass_mat.set_shader_parameter(&"density", g.density())
		_glass_mat.set_shader_parameter(&"web", g.web)
		_glass_mat.set_shader_parameter(&"web_left", g.web_left)
		_glass_mat.set_shader_parameter(&"refraction", refraction)
		_glass_mat.set_shader_parameter(&"wear", wear)
		var round_by: float = GlassState.blade(g.wipe) if g.wipe >= 0.0 else -1.0
		_glass_mat.set_shader_parameter(&"stroke", round_by)
		for arm: Node3D in _wipers:
			var turn: Vector3 = arm.get_meta(&"turn")
			var a: float = maxf(round_by, 0.0) * turn.y
			arm.basis = Basis(Vector3.BACK, PI - a if turn.x > 0.0 else a).scaled_local(Vector3(turn.z, 1.0, 1.0))
		_glass_mat.set_shader_parameter(&"homeward", float(g.wipe >= 0.5))
		_rinse = move_toward(_rinse, float(g.washer), delta * 2.5)
		_glass_mat.set_shader_parameter(&"rinse", _rinse)
		var falls: float = 1.0 - mech.get_real_velocity().length() / RAIN_HELD
		_slid += delta * RAIN_RUNS * maxf(falls, 0.0)
		_runs = move_toward(_runs, smoothstep(-0.4, 0.3, falls), delta * 2.0)
		_glass_mat.set_shader_parameter(&"slid", _slid)
		_glass_mat.set_shader_parameter(&"runs", _runs)
		_glass_mat.set_shader_parameter(&"light_color", interior_light.light_color)
		_glass_mat.set_shader_parameter(&"light_energy", interior_light.light_energy * 0.2)


func _update_light(delta: float) -> void:
	var env: Environment = get_world_3d().environment
	var sky: float = env.ambient_light_energy if env else 0.0
	day_light.light_energy = DAY_ENERGY * sky
	if _glass_mat:
		_glass_mat.set_shader_parameter(&"daylight", clampf(sky / CLEAR_DAY, 0.25, 1.0))
		_glass_mat.set_shader_parameter(&"marks", clampf(pow(sky / CLEAR_DAY, 2.5), 0.02, 1.0))
	_update_sun(delta)
	screen_glow.light_energy = GLOW_ENERGY * _hud_power_dim * (1.0 - _hud_emp)
	var steady: bool = Settings.reduced_flicker or Settings.reduced_effects
	match alert:
		MechIntegrity.Alert.WARNING:
			interior_light.light_color = LIGHT_WARN
			interior_light.light_energy = LAMP_ENERGY * (0.55 + 0.25 * sin(_clock * 4.0))
		MechIntegrity.Alert.CRITICAL:
			interior_light.light_color = LIGHT_CRIT
			interior_light.light_energy = LAMP_ENERGY * (1.0 if steady else (1.8 if fmod(_clock, 0.5) < 0.25 else 0.2))
		MechIntegrity.Alert.LEAK:
			_flicker_wait -= delta
			if _flicker_wait <= 0.0:
				_flicker_wait = 0.06
				_flicker = 0.2 if _rng.randf() < 0.2 else _rng.randf_range(0.8, 1.0)
			interior_light.light_color = LIGHT_LEAK
			interior_light.light_energy = LAMP_ENERGY * (1.0 if steady else _flicker)
		_:
			interior_light.light_color = LIGHT_NORMAL
			interior_light.light_energy = LAMP_ENERGY


## The glass dims against glare, or whitens right beside a blast (PostFx).
func shade(dim: float, white: float) -> void:
	_glass_mat.set_shader_parameter(&"dim", dim)
	_glass_mat.set_shader_parameter(&"white", white)


## How far down the glass HUD's canvas (its heights) the console's screens
## begin as the eye sees them: the glass mirrors them about there.
func sill() -> float:
	var s3: MeshInstance3D = screen_quad_map[&"S3"]
	var top: Vector3 = to_local(s3.to_global(Vector3(0.0, (s3.mesh as QuadMesh).size.y * 0.5, 0.0))) - eye_position
	return hud_px(Vector2(0.0, top.y / -top.z)).y / glass_hud.size.y


## Where the sun stands and how bright: x..z from the seat, w 0 when hidden.
func sun_seen() -> Vector4:
	if not is_instance_valid(_sun):
		return Vector4.ZERO
	var way: Vector3 = _sun.global_basis.z
	return Vector4(way.x, way.y, way.z, clampf(_sun.light_energy, 0.0, 1.5) * sun_open)


## The sun falls through the window unless something stands in its way: one ray
## a frame from somewhere in the window, so an edge that passes dims it softly.
func _update_sun(delta: float) -> void:
	if not is_instance_valid(_sun):
		_sun = get_tree().get_first_node_in_group(&"sun") as DirectionalLight3D
		if _sun == null:
			return
	var to_sun: Vector3 = _sun.global_basis.z
	var ahead: float = smoothstep(0.05, 0.3, -(global_basis.inverse() * to_sun).z)
	sun_beam.visible = ahead * _sun.light_energy > 0.01
	if not sun_beam.visible:
		return
	var from: Vector3 = to_global(Vector3(_rng.randf_range(-1.6, 1.6), WINDOW_CENTER_Y + _rng.randf_range(-0.8, 0.8), WINDOW_Z - 1.0))
	var ray := PhysicsRayQueryParameters3D.create(from, from + to_sun * SUN_RAY, Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.MONSTER_HITBOX)
	ray.collide_with_areas = true
	sun_open = lerpf(sun_open, float(get_world_3d().direct_space_state.intersect_ray(ray).is_empty()), 1.0 - exp(-9.0 * delta))
	sun_beam.light_color = _sun.light_color
	sun_beam.light_energy = SUN_ENERGY * _sun.light_energy * ahead * sun_open
	var middle: Vector3 = to_global(Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z))
	sun_beam.look_at_from_position(middle + to_sun * SUN_FROM, middle, global_basis.y)


func _update_lamps() -> void:
	var flash: bool = fmod(_clock, 0.5) < 0.25
	var on: Array[float] = [
		1.0 if alert != MechIntegrity.Alert.NORMAL else 0.0,
		1.0 if alert == MechIntegrity.Alert.CRITICAL and flash else 0.0,
		_flicker if alert == MechIntegrity.Alert.LEAK else 0.0,
		(1.0 if flash else 0.2) if mech.heat.is_overheated() else (1.0 if mech.heat.is_warning() else 0.0),
	]
	for i: int in _lamps.size():
		_lamps[i].emission_energy_multiplier = on[i] * 3.0


func _update_hangers(delta: float) -> void:
	if delta <= 0.0:
		return
	var vel: Vector3 = Vector3.ZERO if not _prev_pos.is_finite() else (global_position - _prev_pos) / delta
	var acc: Vector3 = ((vel - _prev_vel) / delta).limit_length(40.0)
	_prev_pos = global_position
	_prev_vel = vel
	var a: Vector3 = global_basis.inverse() * acc
	for i: int in _hangers.size():
		var length: float = _hang_reach[i]
		var s: Vector2 = _swing[i]
		var v: Vector2 = _swing_vel[i]
		v.x += (-9.8 / length * s.x + a.z / length - 1.5 * v.x) * delta
		v.y += (-9.8 / length * s.y - a.x / length - 1.5 * v.y) * delta
		s = (s + v * delta).clamp(Vector2(-1.2, -1.2), Vector2(1.2, 1.2))
		var end: Vector3 = _hangers[i].position + Basis.from_euler(Vector3(s.x, 0.0, s.y)) * (Vector3.DOWN * length)
		if glass_regions.any(func(g: GlassRegion) -> bool: return ((end - g.local_center) * g.local_basis).z < HANGER_CLEAR):
			s = _swing[i]  # it knocks against the window
			v *= -0.3
		_swing[i] = s
		_swing_vel[i] = v
		_hangers[i].rotation = Vector3(s.x, 0.0, s.y)


func _kick(v: Vector2) -> void:
	for i: int in _swing_vel.size():
		_swing_vel[i] += v * (0.6 + 0.4 * float(i))


## Burning fuel at one end of the window (-1 left, 1 right) lights the cabin;
## called every frame it burns.
func fire_outside(side: float) -> void:
	_burning = minf(_burning + 0.12, 1.0)
	if _flash_left <= 0.0:
		flash_light.light_color = LIGHT_FIRE
		flash_light.position.x = FLASH_SIDE * side


## Called by ImpactDirector's CockpitImpact subscriber (spec v2.1 4.1, 4.2, 4.4).
func apply_cockpit_impact(flash_color: Color, flash_energy: float, flash_duration: float,
		rattle: float, sparks: int, hud_glitch: float, dir_local: Vector3) -> void:
	if flash_light and flash_energy > 0.01 and flash_duration > 0.0:
		flash_light.light_color = flash_color
		flash_light.position.x = FLASH_SIDE * clampf(1.5 * dir_local.x / maxf(dir_local.length(), 1.0), -1.0, 1.0)
		_flash_peak = maxf(_flash_peak * (_flash_left / maxf(_flash_dur, 0.01)), flash_energy)
		_flash_dur = maxf(flash_duration, 0.04)
		_flash_left = _flash_dur
		flash_light.light_energy = _flash_peak
	if rattle > 0.01:
		var side_x: float = clampf(-dir_local.x, -1.0, 1.0) if dir_local.length_squared() > 0.01 else 0.0
		var rng: RandomNumberGenerator = RunRng.stream(&"fx")
		_kick(Vector2(rng.randf_range(-1.0, 1.0) * rattle + 0.5 * rattle, side_x * rattle + rng.randf_range(-0.6, 0.6) * rattle))
		screen_jitter = maxf(screen_jitter, clampf(rattle * 0.25, 0.0, 1.0))
	if rattle > 0.55:  # what has settled up there comes down
		VfxManager.spawn(&"cabin_dust", to_global(Vector3(RunRng.stream(&"fx").randf_range(-1.1, 1.1), 1.35, -1.5)), Vector3.DOWN,
			clampf(rattle, 0.6, 1.4), mech.velocity if mech else Vector3.ZERO)
	if hud_glitch > 0.01:
		hud_glitch_pulse = maxf(hud_glitch_pulse, clampf(hud_glitch, 0.0, 1.0))
	if sparks > 0 and is_inside_tree():
		var count: int = mini(maxi(ceili(float(sparks) / 6.0), 1), 3)
		var rng: RandomNumberGenerator = RunRng.stream(&"fx")
		for _i: int in count:
			var sp_pos: Vector3 = to_global(Vector3(rng.randf_range(-1.4, 1.4), rng.randf_range(0.6, 1.4), rng.randf_range(-1.6, -0.4)))
			VfxManager.spawn(&"cockpit_sparks", sp_pos, Vector3.DOWN, 1.0, mech.velocity if mech else Vector3.ZERO)


# --- what lands on the glass ---------------------------------------------------------

## A parcel of blood reaches pane `k`, its middle `at` from the pane's (m, y
## up), at `way` m/s (the pane's space), its drops `size` m thick and `spread`.
func splash(k: int, at: Vector2, way: Vector3, size: float, spread: float, seed_of: int) -> void:
	var pane: GlassRegion = glass_regions[k]
	glass_state.film.land(k, Vector2(pane.size.x * 0.5 + at.x, pane.size.y * 0.5 - at.y), way, size, spread, seed_of,
		(global_basis * pane.local_basis).orthonormalized().inverse())
	_kick(Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * size * 4.0)


## What comes down on the windows and runs off them is heard, by how hard it
## came and how much: a gout slaps, spray patters, dirt rattles, runs drip.
func _hear_glass(delta: float) -> void:
	var film: GlassFilm = glass_state.film
	var wet: float = sqrt(film.struck[GlassFilm.Fluid.BLOOD] + film.struck[GlassFilm.Fluid.ACID])
	if AudioManager.play(&"glass_splat", wet) or AudioManager.play(&"glass_patter", wet):
		film.struck[GlassFilm.Fluid.BLOOD] = 0.0
		film.struck[GlassFilm.Fluid.ACID] = 0.0
	if AudioManager.play(&"glass_grit", sqrt(film.struck[GlassFilm.Fluid.MUD])):
		film.struck[GlassFilm.Fluid.MUD] = 0.0
	if AudioManager.play(&"glass_drip", pow(film.dripped, 1.0 / 3.0)):
		film.dripped = 0.0
	for i: int in film.struck.size():
		film.struck[i] *= exp(-10.0 * delta)


## What pushes on what runs down the windows: its weight and the airflow.
func _blow_on_glass() -> void:
	var film: GlassFilm = glass_state.film
	film.flows = Settings.gore == Settings.Gore.FULL
	film.jolt = 1.0 if mech.jets.active else 0.0
	var air: Vector3 = Vector3(WeatherManager.wind.x, 0.0, WeatherManager.wind.y) - mech.get_real_velocity()
	for k: int in film.panes.size():
		var turn: Basis = (global_basis * glass_regions[k].local_basis).orthonormalized().inverse()
		var down: Vector3 = turn * Vector3.DOWN
		var wind: Vector3 = turn * air
		film.panes[k].push = Vector2(down.x, -down.y)
		film.panes[k].wind = Vector3(wind.x, -wind.y, wind.z)


func _splatter(kind: StringName, amount: float) -> void:
	glass_state.splatter(kind, amount * (VfxManager.gore_scale() if kind == &"blood" else 1.0))


func _on_settings_changed() -> void:
	if VfxManager.gore_scale() == 0.0:
		glass_state.wash()
	_fit_glass_hud()
	_sync_glass_hud_uniforms()


func _on_explosion(pos: Vector3, radius: float, _damage: float) -> void:
	var d: float = pos.distance_to(global_position)
	if d < radius + 30.0:
		glass_state.splatter(&"dirt", clampf((radius + 30.0 - d) / 60.0, 0.05, 0.4))
		glass_state.splatter(&"soot", clampf((radius + 12.0 - d) / 90.0, 0.0, 0.2))
		_kick(Vector2(_rng.randf_range(-2.0, 2.0), _rng.randf_range(-2.0, 2.0)))


func _on_collapse(_b: Node, pos: Vector3, _mass: float) -> void:
	var d: float = pos.distance_to(global_position)
	if d < 150.0:
		glass_state.splatter(&"dust", 0.35 * (1.0 - d / 150.0))


func _on_mech_damaged(_c: StringName, amount: float, type: int, _pos: Vector3) -> void:
	if type == DamageInfo.Type.ACID:
		glass_state.splatter(&"acid", clampf(amount / 200.0, 0.1, 0.5))
	if amount > 60.0:
		_kick(Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-3.0, 3.0)))
