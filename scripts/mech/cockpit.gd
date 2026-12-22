class_name Cockpit
extends Node3D
## Diegetic cockpit interior built around the pilot's eye point (spec v2.1 1 & 2):
## - Required nodes: Camera_Eye, GlassRegion_*, Strut_*, Screen_S1..S7, Panel_*, Light_*.
## - Glass HUD: GlassHudViewport (transparent SubViewport) projected onto every
##   non-shattered GlassRegion with shaders/glass_hud.gdshader (additive, depth-tested).
## - World-to-glass ray projection checks strut AABBs first (blind spots emit
##   edge indicators) and maps hits to glass UV.
## - All 7 required physical screens S1..S7 with SubViewport bindings and full
##   v2 7.3 panel controls with identical hotkey mirrors.

const EYE := Vector3(0.0, 0.45, -0.35)
const WINDOW_Z: float = -2.1
const WINDOW_SIZE := Vector2(4.8, 1.9)
const WINDOW_CENTER_Y: float = 0.45
const SCREEN_SIZE := Vector2(0.56, 0.35)
const SIDE_SCREEN_SIZE := Vector2(0.58, 0.36)
const GLASS_HUD_SHADER: Shader = preload("res://shaders/glass_hud.gdshader")
## Lamps above the window: caution, alarm, reactor, heat.
const LAMP_COLORS: Array[Color] = [Color(1.0, 0.65, 0.15), Color(1.0, 0.15, 0.1), Color(0.6, 1.0, 0.7), Color(1.0, 0.4, 0.1)]
const LIGHT_NORMAL := Color(0.75, 0.85, 1.0)
const LIGHT_WARN := Color(1.0, 0.6, 0.2)
const LIGHT_CRIT := Color(1.0, 0.12, 0.08)
const LIGHT_LEAK := Color(0.7, 1.0, 0.75)
## Panel controls along the near edge of the console (spec v2 7.3): action,
## title, kind, colour. Every one mirrors a hotkey.
const PANEL: Array = [
	[&"preset_weapons", "WPN", PanelControl.Kind.BUTTON, Color(1.0, 0.35, 0.2)],
	[&"preset_shield", "SHLD", PanelControl.Kind.BUTTON, Color(0.3, 0.6, 1.0)],
	[&"preset_mobility", "MOB", PanelControl.Kind.BUTTON, Color(0.3, 1.0, 0.5)],
	[&"preset_balanced", "BAL", PanelControl.Kind.BUTTON, Color(0.9, 0.9, 0.9)],
	[&"repair", "REPAIR", PanelControl.Kind.BUTTON, Color(1.0, 0.8, 0.2)],
	[&"wipe", "WIPERS", PanelControl.Kind.SWITCH, Color(0.6, 0.8, 1.0)],
	[&"vent", "VENT", PanelControl.Kind.LEVER, Color(0.3, 0.8, 1.0)],
	[&"overdrive", "OVERDRIVE", PanelControl.Kind.SWITCH, Color(1.0, 0.2, 0.1)],
	[&"support_1", "SUP 1", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
	[&"support_2", "SUP 2", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
	[&"support_3", "SUP 3", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
	[&"support_4", "SUP 4", PanelControl.Kind.SWITCH, Color(1.0, 0.55, 0.1)],
]
const PICK_RADIUS: float = 0.06
const CLOSE_GORE_RANGE: float = 35.0
const HANGERS: Array[Vector4] = [Vector4(1.25, 1.33, -2.0, 0.2), Vector4(-1.6, 1.33, -2.0, 0.28)]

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
var interior_light: OmniLight3D = null
var flash_light: OmniLight3D = null
var console_top: Node3D = null
var screens: Array[CockpitScreen] = []
var screen_quads: Array[MeshInstance3D] = []
var screen_map: Dictionary = {}  ## &"S1"..&"S7" -> CockpitScreen
var screen_quad_map: Dictionary = {}  ## &"S1"..&"S7" -> MeshInstance3D
var screen_sizes: Dictionary = {}  ## &"S1"..&"S7" -> Vector2
var alert: int = MechIntegrity.Alert.NORMAL
var speed_lines: float = 0.0
var hud_glitch_pulse: float = 0.0
var screen_jitter: float = 0.0
var exposure_multiplier: float = 1.0
var controls: Array[PanelControl] = []
var panel_active: bool = false
var cursor := Vector2(0.5, 0.75)
var hover: PanelControl = null

var _glass_mat: ShaderMaterial = null
var _splat_count: int = 0
var _cracks_hash: int = 0
var _lamps: Array[StandardMaterial3D] = []
var _hangers: Array[Node3D] = []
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
		exposure_multiplier = def.exposure_multiplier()
		view_coverage = def.view_coverage()
	else:
		eye_position = EYE
		exposure_multiplier = 1.0
		view_coverage = Vector2(95.0, 50.0)

	var shell := MeshUtil.pbr_mat("green_metal_rust", Color(0.28, 0.30, 0.28), 0.75, 0.35, 0.55)
	var frame := MeshUtil.pbr_mat("metal_plate_02", Color(0.42, 0.44, 0.46), 0.50, 0.72, 0.65)
	var trim := MeshUtil.pbr_mat("metal_plate_02", Color(0.95, 0.92, 0.85), 0.52, 0.40, 1.0, false, false)
	var seat_mat := MeshUtil.pbr_mat("rubber_tiles", Color(0.24, 0.25, 0.26), 0.90, 0.05, 0.8)

	camera_eye = Marker3D.new()
	camera_eye.name = "Camera_Eye"
	camera_eye.position = eye_position
	add_child(camera_eye)

	var kept_nodes: Array[Node] = []
	var has_real_kit: bool = _mount_real_cockpit_kit(kept_nodes, shell, frame, trim, seat_mat)

	var half_w: float = 2.7
	var wy0: float = WINDOW_CENTER_Y - WINDOW_SIZE.y * 0.5
	var wy1: float = WINDOW_CENTER_Y + WINDOW_SIZE.y * 0.5
	if not has_real_kit:
		# Fallback procedural shell when GLB kit is unavailable.
		MeshUtil.box(Vector3(half_w * 2.0, 0.15, 4.6), shell, self, Vector3(0.0, -1.55, -0.1))
		MeshUtil.box(Vector3(half_w * 2.0, 0.15, 4.6), shell, self, Vector3(0.0, 1.85, -0.1))
		MeshUtil.box(Vector3(half_w * 2.0, 3.4, 0.15), shell, self, Vector3(0.0, 0.1, 2.2))
		for side: int in [-1, 1]:
			MeshUtil.box(Vector3(0.15, 3.4, 4.6), shell, self, Vector3(half_w * side, 0.1, -0.1))
		MeshUtil.box(Vector3(half_w * 2.0, wy0 + 1.55, 0.15), shell, self, Vector3(0.0, (wy0 - 1.55) * 0.5, WINDOW_Z - 0.04))

	# Window struts from CockpitDef (recorded in strut_boxes for ray occlusion).
	if def and not def.struts.is_empty():
		for idx: int in def.struts.size():
			var st: Dictionary = def.struts[idx]
			var s_pos: Vector3 = st.get("center", Vector3.ZERO) as Vector3
			var s_sz: Vector3 = st.get("size", Vector3(0.12, 1.5, 0.2)) as Vector3
			var s_rot: Vector3 = st.get("rot_deg", Vector3.ZERO) as Vector3
			var sb: MeshInstance3D = MeshUtil.box(s_sz, frame, self, s_pos, s_rot)
			sb.name = "Strut_%d" % idx
			if has_real_kit:
				sb.visible = false  # Visual strut provided by real beveled GLB kit; keep AABB + node.
			kept_nodes.append(sb)
			strut_boxes.append(AABB(s_pos - s_sz * 0.5, s_sz))
	else:
		MeshUtil.box(Vector3(WINDOW_SIZE.x + 0.3, 0.14, 0.25), frame, self, Vector3(0.0, wy0, WINDOW_Z + 0.05))
		MeshUtil.box(Vector3(WINDOW_SIZE.x + 0.3, 0.14, 0.25), frame, self, Vector3(0.0, wy1, WINDOW_Z + 0.05))
		var strut_xs: Array[float] = [-WINDOW_SIZE.x * 0.5, -0.85, 0.85, WINDOW_SIZE.x * 0.5]
		for idx: int in strut_xs.size():
			var sx: float = strut_xs[idx]
			var strut_pos := Vector3(sx, WINDOW_CENTER_Y, WINDOW_Z + 0.06)
			var strut_sz := Vector3(0.12, WINDOW_SIZE.y, 0.22)
			var sb: MeshInstance3D = MeshUtil.box(strut_sz, frame, self, strut_pos)
			sb.name = "Strut_%d" % idx
			kept_nodes.append(sb)
			strut_boxes.append(AABB(strut_pos - strut_sz * 0.5, strut_sz))

	# Shared modular console & panel deck below the window.
	var p_origin: Vector3 = def.panel_origin if def and def.panel_origin != Vector3.ZERO else Vector3(0.0, -0.55, -1.6)
	var p_rot: Vector3 = def.panel_rot_deg if def else Vector3(28.0, 0.0, 0.0)
	var p_space: float = def.panel_spacing if def and def.panel_spacing > 0.05 else 0.20
	console_top = MeshUtil.pivot("ConsoleTop", self, p_origin)
	console_top.rotation_degrees = p_rot
	if not has_real_kit:
		MeshUtil.box(Vector3(4.6, 0.12, 1.0), shell, console_top)
		MeshUtil.box(Vector3(4.6, 1.0, 0.9), shell, self, Vector3(0.0, -1.05, -1.65))
		MeshUtil.box(Vector3(4.7, 0.06, 0.06), trim, console_top, Vector3(0.0, 0.07, 0.48))

	# Build all 7 required screens S1..S7 from CockpitDef.screen_layout (or default).
	if def and not def.screen_layout.is_empty():
		for kind: int in CockpitScreen.SCREEN_IDS.size():
			var sid: StringName = CockpitScreen.SCREEN_IDS[kind]
			var entry: Dictionary = def.screen_layout.get(sid, {}) as Dictionary
			var sp: Vector3 = entry.get("pos", Vector3((float(kind) - 3.0) * 0.55, -0.32, -1.7)) as Vector3
			var ssz: Vector2 = entry.get("size", SCREEN_SIZE) as Vector2
			if bool(entry.get("look_at_eye", true)):
				_add_angled_screen(kind, sp, ssz, frame)
			else:
				_add_screen(kind, self, sp, entry.get("rot_deg", Vector3.ZERO) as Vector3, ssz, frame)
	else:
		for i: int in 4:
			var pos := Vector3((float(i) - 1.5) * (SCREEN_SIZE.x + 0.08), 0.08, -0.24)
			_add_screen(i, console_top, pos, Vector3(-90.0, 0.0, 0.0), SCREEN_SIZE, frame)
		_add_angled_screen(CockpitScreen.Kind.COMMS, Vector3(-1.45, -0.18, -1.35), SIDE_SCREEN_SIZE, frame)
		_add_angled_screen(CockpitScreen.Kind.SUPPORT, Vector3(1.45, -0.18, -1.35), SIDE_SCREEN_SIZE, frame)
		_add_angled_screen(CockpitScreen.Kind.FEED, Vector3(1.55, 0.42, -1.25), SIDE_SCREEN_SIZE, frame)

	# Side switch banks (decorative switches).
	var switch_on := MeshUtil.mat(Color(0.2, 1.0, 0.4), 0.5, 0.0, Color(0.2, 1.0, 0.4), 2.0)
	var switch_warn := MeshUtil.mat(Color(1.0, 0.6, 0.1), 0.5, 0.0, Color(1.0, 0.6, 0.1), 2.0)
	for side: int in [-1, 1]:
		var panel := MeshUtil.pivot("SidePanel_%d" % side, self, Vector3(2.25 * side, -0.35, -0.5))
		panel.rotation_degrees = Vector3(0.0, -35.0 * side, 0.0)
		MeshUtil.box(Vector3(0.1, 1.1, 1.3), shell, panel)
		for i: int in 8:
			MeshUtil.box(Vector3(0.05, 0.07, 0.1), switch_on if i % 3 != 0 else switch_warn, panel,
				Vector3(-0.07 * side, -0.35 + float(i % 4) * 0.22, -0.35 + float(i % 2) * 0.5))
		MeshUtil.batch(panel)

	# Warning lamps above the window (Light_*).
	for i: int in LAMP_COLORS.size():
		var m := MeshUtil.mat(LAMP_COLORS[i] * 0.25, 0.4, 0.0, LAMP_COLORS[i], 0.0)
		_lamps.append(m)
		var lamp: MeshInstance3D = MeshUtil.box(Vector3(0.2, 0.07, 0.04), m, self, Vector3((float(i) - 1.5) * 0.28, wy1 + 0.13, WINDOW_Z + 0.12))
		lamp.name = "Light_Lamp_%d" % i
		kept_nodes.append(lamp)

	if not has_real_kit:
		# Seat and harness behind the pilot (fallback).
		MeshUtil.box(Vector3(1.0, 0.25, 1.0), seat_mat, self, Vector3(0.0, -0.75, 0.35))
		MeshUtil.box(Vector3(1.0, 1.6, 0.25), seat_mat, self, Vector3(0.0, 0.15, 0.95))
		for side: int in [-1, 1]:
			MeshUtil.box(Vector3(0.08, 1.2, 0.05), trim, self, Vector3(0.28 * side, 0.2, 0.8))

	# Hanging items.
	var tag := MeshUtil.mat(Color(0.7, 0.7, 0.66), 0.3, 0.9)
	var cable := MeshUtil.mat(Color(0.05, 0.05, 0.05), 0.8, 0.0)
	for i: int in HANGERS.size():
		var h: Vector4 = HANGERS[i]
		var pivot := MeshUtil.pivot("Hanger%d" % i, self, Vector3(h.x, h.y, h.z))
		MeshUtil.box(Vector3(0.008, h.w, 0.008) if i == 0 else Vector3(0.016, h.w, 0.016), tag if i == 0 else cable, pivot, Vector3(0.0, -h.w * 0.5, 0.0))
		if i == 0:
			MeshUtil.box(Vector3(0.05, 0.08, 0.006), tag, pivot, Vector3(0.0, -h.w - 0.04, 0.0))
		else:
			MeshUtil.box(Vector3(0.04, 0.07, 0.03), MeshUtil.mat(Color(0.6, 0.5, 0.1), 0.5, 0.6), pivot, Vector3(0.0, -h.w - 0.035, 0.0))
		_hangers.append(pivot)
		_swing.append(Vector2.ZERO)
		_swing_vel.append(Vector2.ZERO)

	# GlassHudViewport + diegetic Glass HUD + GlassRegions from CockpitDef.
	_build_glass_hud_viewport()
	_build_glass_regions_from_def()

	interior_light = OmniLight3D.new()
	interior_light.name = "Light_Interior"
	interior_light.position = def.light_positions[0] if def and def.light_positions.size() > 0 else Vector3(0.0, 1.5, 0.2)
	interior_light.omni_range = 4.5
	interior_light.light_color = LIGHT_NORMAL
	interior_light.light_energy = 0.6
	interior_light.shadow_enabled = false
	add_child(interior_light)
	flash_light = OmniLight3D.new()
	flash_light.name = "Light_ImpactFlash"
	flash_light.position = def.light_positions[1] if def and def.light_positions.size() > 1 else Vector3(0.0, 0.8, -1.6)
	flash_light.omni_range = 6.0
	flash_light.light_color = Color(1.0, 0.85, 0.55)
	flash_light.light_energy = 0.0
	flash_light.shadow_enabled = false
	add_child(flash_light)

	var keep: Array[Node] = kept_nodes.duplicate()
	for gr: GlassRegion in glass_regions:
		if gr.glass_mesh:
			keep.append(gr.glass_mesh)
		if gr.hud_mesh:
			keep.append(gr.hud_mesh)
	for q: MeshInstance3D in screen_quads:
		keep.append(q)
	MeshUtil.batch(self, keep)
	MeshUtil.batch(console_top, keep)

	for i: int in PANEL.size():
		var c := PanelControl.new()
		c.name = "Panel_%s" % String(PANEL[i][0])
		console_top.add_child(c)
		c.build(PANEL[i][0] as StringName, PANEL[i][1] as String, int(PANEL[i][2]), PANEL[i][3] as Color)
		c.position = Vector3((float(i) - float(PANEL.size() - 1) * 0.5) * p_space, 0.06, 0.18)
		controls.append(c)

	if not _signals_connected:
		_signals_connected = true
		Events.glass_impact.connect(glass_state.impact)
		Events.glass_splatter.connect(_splatter)
		Events.hit_confirmed.connect(_on_hit_confirmed)
		Settings.changed.connect(_on_settings_changed)
		Events.explosion.connect(_on_explosion)
		Events.building_collapse_started.connect(_on_collapse)
		Events.monster_part_severed.connect(_on_severed)
		Events.mech_damaged.connect(_on_mech_damaged)
		Events.mech_footstep.connect(func(_p: Vector3, side: int) -> void: _kick(Vector2(0.0, 0.6 * float(side))))


func _mount_real_cockpit_kit(kept_nodes: Array[Node], shell: Material, frame: Material, trim: Material, seat_mat: Material) -> bool:
	if def == null:
		return false
	var slot_id: String = "cockpit.%s.interior" % String(def.id)
	if not ContentRegistry.has_asset(slot_id):
		return false
	var path: String = ContentRegistry.resolve_path(slot_id)
	if path == "" or not path.ends_with(".glb") or not ResourceLoader.exists(path):
		return false
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return false
	var kit: Node3D = ps.instantiate() as Node3D
	if kit == null:
		return false
	kit.name = "CockpitKitMesh"
	add_child(kit)
	_apply_kit_materials(kit, shell, frame, trim, seat_mat)
	kept_nodes.append(kit)
	return true


func _apply_kit_materials(node: Node, shell: Material, frame: Material, trim: Material, seat_mat: Material) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var sm: Material = mi.mesh.surface_get_material(0)
			var mname: String = sm.resource_name if sm != null else ""
			if mname.contains("hull"):
				mi.material_override = shell
			elif mname.contains("frame"):
				mi.material_override = frame
			elif mname.contains("trim"):
				mi.material_override = trim
			elif mname.contains("rubber"):
				mi.material_override = seat_mat
	for c: Node in node.get_children():
		_apply_kit_materials(c, shell, frame, trim, seat_mat)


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
	_swing.clear()
	_swing_vel.clear()
	glass = null
	_glass_mat = null
	glass_hud_viewport = null
	glass_hud = null


func _build_glass_hud_viewport() -> void:
	glass_hud_viewport = SubViewport.new()
	glass_hud_viewport.name = "GlassHudViewport"
	glass_hud_viewport.size = HudCanvas.VIEWPORT_SIZE
	glass_hud_viewport.transparent_bg = true
	glass_hud_viewport.disable_3d = true
	glass_hud_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(glass_hud_viewport)
	glass_hud = HudCanvas.new()
	glass_hud.name = "GlassHud"
	glass_hud.mech = mech
	glass_hud.cockpit = self
	glass_hud_viewport.add_child(glass_hud)


func _build_glass_regions_from_def() -> void:
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = load("res://shaders/cockpit_glass.gdshader") as Shader
	_glass_mat.set_shader_parameter(&"aspect", WINDOW_SIZE.x / WINDOW_SIZE.y)
	_glass_mat.set_shader_parameter(&"residue", GlassState.BLOOD_RESIDUE)
	var blood: FluidProfile = FluidProfile.get_profile(&"blood")
	for k: String in ["fresh", "venous", "dried"]:
		_glass_mat.set_shader_parameter(StringName("blood_" + k), blood.get(k))
	_glass_mat.set_shader_parameter(&"venous_time", blood.venous_time)
	_glass_mat.set_shader_parameter(&"dry_time", blood.dry_time)
	_glass_mat.set_shader_parameter(&"splat_tex", load("res://assets/textures/blood/glass_splats.png"))
	_glass_mat.set_shader_parameter(&"run_tex", load("res://assets/textures/blood/glass_run.png"))
	_glass_mat.set_shader_parameter(&"smear_tex", load("res://assets/textures/blood/glass_smear.png"))
	if ResourceLoader.exists("res://assets/textures/vfx/glass_scratches.png"):
		_glass_mat.set_shader_parameter(&"scratch_tex", load("res://assets/textures/vfx/glass_scratches.png"))
		_glass_mat.set_shader_parameter(&"frost_tex", load("res://assets/textures/vfx/glass_frost_mask.png"))
		_glass_mat.set_shader_parameter(&"rain_normal_tex", load("res://assets/textures/vfx/glass_rain_normal.png"))
		_glass_mat.set_shader_parameter(&"crack_tex", load("res://assets/textures/vfx/glass_cracks.png"))
		_glass_mat.set_shader_parameter(&"has_glass_maps", true)

	if def and not def.glass_panes.is_empty():
		for pane: Dictionary in def.glass_panes:
			var rot_d: Vector3 = pane.get("rot_deg", Vector3.ZERO) as Vector3
			var b := Basis.from_euler(Vector3(deg_to_rad(rot_d.x), deg_to_rad(rot_d.y), deg_to_rad(rot_d.z)))
			var region := GlassRegion.make(
				pane.get("id", &"pane") as StringName,
				pane.get("center", Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z)) as Vector3,
				pane.get("size", Vector2(2.0, 1.4)) as Vector2,
				pane.get("uv_rect", Rect2(0.0, 0.0, 1.0, 1.0)) as Rect2,
				b,
				float(pane.get("hp", 100.0)),
				int(pane.get("seed", 1))
			)
			_attach_glass_region(region)
	else:
		var region := GlassRegion.make(&"main", Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z),
			WINDOW_SIZE, Rect2(0.0, 0.0, 1.0, 1.0), Basis.IDENTITY, 100.0, 1)
		_attach_glass_region(region)
	if not glass_regions.is_empty():
		glass = glass_regions[0].glass_mesh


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
	g_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(g_mesh)
	region.glass_mesh = g_mesh
	region.glass_mat = _glass_mat

	# Additive depth-tested Glass HUD projection quad sitting 4 mm inside the pane.
	var h_mesh := MeshInstance3D.new()
	h_mesh.name = "GlassHudQuad_%s" % String(region.id)
	var hq := QuadMesh.new()
	hq.size = region.size
	h_mesh.mesh = hq
	h_mesh.position = region.local_center + region.local_basis.z * 0.004
	h_mesh.basis = region.local_basis
	var h_mat := ShaderMaterial.new()
	h_mat.shader = GLASS_HUD_SHADER
	h_mat.set_shader_parameter(&"hud_tex", glass_hud_viewport.get_texture())
	h_mat.set_shader_parameter(&"uv_rect", Vector4(region.uv_rect.position.x, region.uv_rect.position.y, region.uv_rect.size.x, region.uv_rect.size.y))
	h_mat.set_shader_parameter(&"shattered", 1.0 if region.shattered else 0.0)
	h_mesh.material_override = h_mat
	h_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(h_mesh)
	region.hud_mesh = h_mesh
	region.hud_mat = h_mat
	glass_regions.append(region)


func _add_angled_screen(kind: int, pos: Vector3, sz: Vector2, bezel: Material) -> void:
	var to_eye: Vector3 = (eye_position - pos).normalized()
	var scr_basis := Basis.looking_at(-to_eye, Vector3.UP)
	_add_screen_basis(kind, self, pos, scr_basis, sz, bezel)


func _add_screen(kind: int, parent: Node3D, at: Vector3, rot_deg: Vector3, sz: Vector2, bezel: Material) -> void:
	var b := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	_add_screen_basis(kind, parent, at, b, sz, bezel)


func _add_screen_basis(kind: int, parent: Node3D, at: Vector3, scr_basis: Basis, sz: Vector2, bezel: Material) -> void:
	var sid: StringName = CockpitScreen.SCREEN_IDS[clampi(kind, 0, CockpitScreen.SCREEN_IDS.size() - 1)]
	var sub := SubViewport.new()
	sub.name = "Viewport_%s" % String(sid)
	sub.size = CockpitScreen.SIZE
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
	quad.material_override = m
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.position = at
	quad.basis = scr_basis
	parent.add_child(quad)
	screen_quads.append(quad)
	screen_quad_map[sid] = quad
	screen_sizes[sid] = sz
	var bz := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(sz.x + 0.04, sz.y + 0.04, 0.024)
	bz.mesh = bmesh
	bz.material_override = bezel
	bz.position = at - scr_basis.z * 0.015
	bz.basis = scr_basis
	parent.add_child(bz)


func screen_by_id(sid: StringName) -> CockpitScreen:
	return screen_map.get(sid, null) as CockpitScreen


func screen_quad_by_id(sid: StringName) -> MeshInstance3D:
	return screen_quad_map.get(sid, null) as MeshInstance3D


# --- glass projection algorithm (spec v2.1 1.3) ----------------------------------

## Casts a ray from the pilot eye toward `world_pos`, testing physical struts
## first (creating genuine blind spots) and then every non-shattered GlassRegion.
## Returns {visible: bool, uv: Vector2, region_id: StringName, occluded_by_strut: bool,
## edge_dir: Vector2}.
func project_world_to_glass(world_pos: Vector3, custom_eye_world: Vector3 = Vector3.INF) -> Dictionary:
	var eye_local: Vector3 = eye_position
	var target_local: Vector3 = world_pos
	if is_inside_tree():
		var eye_world: Vector3
		if custom_eye_world.is_finite():
			eye_world = custom_eye_world
		elif mech and mech.rig:
			var nominal_world: Vector3 = to_global(eye_position)
			var live_world: Vector3 = mech.rig.global_position
			eye_world = live_world.lerp(nominal_world, clampf(Settings.hud_stabilisation, 0.0, 1.0))
		else:
			eye_world = to_global(eye_position)
		eye_local = to_local(eye_world)
		target_local = to_local(world_pos)
	elif custom_eye_world.is_finite():
		eye_local = custom_eye_world

	var ray_dir: Vector3 = target_local - eye_local
	if ray_dir.length_squared() < 0.00001:
		return {"visible": false, "uv": Vector2(0.5, 0.5), "region_id": &"", "occluded_by_strut": false, "edge_dir": Vector2.RIGHT}
	ray_dir = ray_dir.normalized()

	# Find nearest glass pane hit.
	var best_t: float = INF
	var best_region: GlassRegion = null
	var best_uv := Vector2(0.5, 0.5)
	for r: GlassRegion in glass_regions:
		if r.shattered:
			continue
		var res: Dictionary = r.intersect_local_ray(eye_local, ray_dir)
		if bool(res["hit"]) and float(res["t"]) < best_t:
			best_t = float(res["t"])
			best_region = r
			best_uv = res["hud_uv"] as Vector2

	# Test whether any physical strut occludes the ray before/at the glass pane.
	var strut_hit: bool = false
	for box: AABB in strut_boxes:
		var hit_p: Variant = box.intersects_ray(eye_local, ray_dir)
		if hit_p != null:
			var st: float = eye_local.distance_to(hit_p as Vector3)
			if st <= best_t + 0.15:
				strut_hit = true
				break

	if best_region != null and not strut_hit:
		return {
			"visible": true,
			"uv": best_uv,
			"region_id": best_region.id,
			"occluded_by_strut": false,
			"edge_dir": Vector2.ZERO,
		}

	# Occluded by strut, outside window bounds, or shattered: map to nearest non-shattered glass edge.
	var edge_uv := Vector2(0.5, 0.5)
	var edge_dir := Vector2(ray_dir.x, -ray_dir.y).normalized()
	var best_dot: float = -INF
	for r: GlassRegion in glass_regions:
		if r.shattered:
			continue
		var to_r: Vector3 = (r.local_center - eye_local).normalized()
		var sc: float = to_r.dot(ray_dir)
		if sc > best_dot:
			best_dot = sc
			var e: Dictionary = r.nearest_edge_uv(eye_local, ray_dir)
			edge_uv = e["hud_uv"] as Vector2
			edge_dir = e["dir"] as Vector2
	return {
		"visible": false,
		"uv": edge_uv,
		"region_id": &"",
		"occluded_by_strut": strut_hit,
		"edge_dir": edge_dir,
	}


func set_glass_hud_state(degradation: float, emp: float, power_dim: float) -> void:
	_hud_degradation = clampf(degradation, 0.0, 1.0)
	_hud_emp = clampf(emp, 0.0, 1.0)
	_hud_power_dim = clampf(power_dim, 0.15, 1.0)
	_sync_glass_hud_uniforms()


func _sync_glass_hud_uniforms() -> void:
	var red_flk: float = 1.0 if (Settings.reduced_flicker or Settings.reduced_effects) else 0.0
	var crack_amt: float = glass_state.damage()
	for r: GlassRegion in glass_regions:
		if r.hud_mat == null:
			continue
		r.hud_mat.set_shader_parameter(&"brightness", Settings.hud_brightness)
		r.hud_mat.set_shader_parameter(&"contrast", Settings.hud_contrast)
		r.hud_mat.set_shader_parameter(&"degradation", _hud_degradation)
		r.hud_mat.set_shader_parameter(&"emp", _hud_emp)
		r.hud_mat.set_shader_parameter(&"power_dim", _hud_power_dim)
		r.hud_mat.set_shader_parameter(&"crack_amount", clampf(maxf(crack_amt, r.damage_fraction()), 0.0, 1.0))
		r.hud_mat.set_shader_parameter(&"reduced_flicker", red_flk)
		r.hud_mat.set_shader_parameter(&"shattered", 1.0 if r.shattered else 0.0)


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


func wipe() -> void:
	if glass_state.start_wipe():
		AudioManager.play(&"wiper")


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"cockpit.process", probe_t0)


func _probed_process(delta: float) -> void:
	if mech == null:
		return
	_clock += delta
	glass_state.tick(delta)
	hud_glitch_pulse = move_toward(hud_glitch_pulse, 0.0, delta * 3.5)
	screen_jitter = move_toward(screen_jitter, 0.0, delta * 5.0)
	if flash_light:
		if _flash_left > 0.0:
			_flash_left = maxf(_flash_left - delta, 0.0)
			var k: float = _flash_left / maxf(_flash_dur, 0.01)
			flash_light.light_energy = _flash_peak * k * k
		else:
			flash_light.light_energy = 0.0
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
		_glass_mat.set_shader_parameter(&"blood", g.blood)
		if not g.splats.is_empty() or _splat_count > 0:
			_splat_count = g.splats.size()
			var sp: Array[Vector4] = g.splats.duplicate()
			sp.resize(GlassState.MAX_SPLATS)
			var ages: PackedFloat32Array = g.splat_ages()
			ages.resize(GlassState.MAX_SPLATS)
			_glass_mat.set_shader_parameter(&"splats", sp)
			_glass_mat.set_shader_parameter(&"splat_age", ages)
			_glass_mat.set_shader_parameter(&"splat_count", _splat_count)
		_glass_mat.set_shader_parameter(&"acid", g.acid)
		_glass_mat.set_shader_parameter(&"dirt", g.dirt)
		_glass_mat.set_shader_parameter(&"dust", g.dust)
		_glass_mat.set_shader_parameter(&"streaks", g.streaks)
		_glass_mat.set_shader_parameter(&"wet", g.wet)
		_glass_mat.set_shader_parameter(&"frost", g.frost)
		_glass_mat.set_shader_parameter(&"wipe", g.wipe)
		_glass_mat.set_shader_parameter(&"heat", 1.0 if mech.heat.is_overheated() else clampf((mech.heat.fraction() - 0.75) * 2.0, 0.0, 0.5))
		_glass_mat.set_shader_parameter(&"light_color", interior_light.light_color)
		_glass_mat.set_shader_parameter(&"light_energy", interior_light.light_energy)
		var st: MechStats = mech.stats
		speed_lines = clampf((mech.ground_speed() - st.speed_lines_from) / maxf(st.speed_lines_full - st.speed_lines_from, 0.01), 0.0, 1.0) \
			if Settings.speed_lines else 0.0
		_glass_mat.set_shader_parameter(&"speed_lines", speed_lines)


func _update_light(delta: float) -> void:
	match alert:
		MechIntegrity.Alert.WARNING:
			interior_light.light_color = LIGHT_WARN
			interior_light.light_energy = 0.35 + 0.35 * (0.5 + 0.5 * sin(_clock * 4.0))
		MechIntegrity.Alert.CRITICAL:
			interior_light.light_color = LIGHT_CRIT
			interior_light.light_energy = 1.1 if fmod(_clock, 0.5) < 0.25 else 0.12
		MechIntegrity.Alert.LEAK:
			_flicker_wait -= delta
			if _flicker_wait <= 0.0:
				_flicker_wait = 0.06
				_flicker = 0.2 if _rng.randf() < 0.2 else _rng.randf_range(0.8, 1.0)
			interior_light.light_color = LIGHT_LEAK
			interior_light.light_energy = 0.6 * _flicker
		_:
			interior_light.light_color = LIGHT_NORMAL
			interior_light.light_energy = 0.6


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
		var length: float = HANGERS[i].w
		var s: Vector2 = _swing[i]
		var v: Vector2 = _swing_vel[i]
		v.x += (-9.8 / length * s.x + a.z / length - 1.5 * v.x) * delta
		v.y += (-9.8 / length * s.y - a.x / length - 1.5 * v.y) * delta
		s = (s + v * delta).clamp(Vector2(-1.2, -1.2), Vector2(1.2, 1.2))
		_swing[i] = s
		_swing_vel[i] = v
		_hangers[i].rotation = Vector3(s.x, 0.0, s.y)


func _kick(v: Vector2) -> void:
	for i: int in _swing_vel.size():
		_swing_vel[i] += v * (0.6 + 0.4 * float(i))


## Called by ImpactDirector's CockpitImpact subscriber (spec v2.1 4.1, 4.2, 4.4).
func apply_cockpit_impact(flash_color: Color, flash_energy: float, flash_duration: float,
		rattle: float, sparks: int, hud_glitch: float, dir_local: Vector3) -> void:
	if flash_light and flash_energy > 0.01 and flash_duration > 0.0:
		flash_light.light_color = flash_color
		_flash_peak = maxf(_flash_peak * (_flash_left / maxf(_flash_dur, 0.01)), flash_energy)
		_flash_dur = maxf(flash_duration, 0.04)
		_flash_left = _flash_dur
		flash_light.light_energy = _flash_peak
	if rattle > 0.01:
		var side_x: float = clampf(-dir_local.x, -1.0, 1.0) if dir_local.length_squared() > 0.01 else 0.0
		var rng: RandomNumberGenerator = RunRng.stream(&"fx")
		_kick(Vector2(rng.randf_range(-1.0, 1.0) * rattle + 0.5 * rattle, side_x * rattle + rng.randf_range(-0.6, 0.6) * rattle))
		screen_jitter = maxf(screen_jitter, clampf(rattle * 0.25, 0.0, 1.0))
	if hud_glitch > 0.01:
		hud_glitch_pulse = maxf(hud_glitch_pulse, clampf(hud_glitch, 0.0, 1.0))
	if sparks > 0 and is_inside_tree():
		var count: int = mini(maxi(ceili(float(sparks) / 6.0), 1), 3)
		var rng: RandomNumberGenerator = RunRng.stream(&"fx")
		for _i: int in count:
			var sp_pos: Vector3 = to_global(Vector3(rng.randf_range(-1.4, 1.4), rng.randf_range(0.6, 1.4), rng.randf_range(-1.6, -0.4)))
			VfxManager.spawn(&"cockpit_sparks", sp_pos, Vector3.DOWN, 1.0)


# --- what lands on the glass ---------------------------------------------------------

func _splatter(kind: StringName, amount: float) -> void:
	glass_state.splatter(kind, amount * (VfxManager.gore_scale() if kind == &"blood" else 1.0))


func _on_settings_changed() -> void:
	if VfxManager.gore_scale() == 0.0:
		glass_state.blood = 0.0
		glass_state.streaks = 0.0
	_sync_glass_hud_uniforms()


func _on_hit_confirmed(kind: StringName, pos: Vector3, damage: float) -> void:
	var d: float = pos.distance_to(global_position)
	if (kind == &"flesh" or kind == &"weak") and d < CLOSE_GORE_RANGE:
		_splatter(&"blood", clampf(damage / 1500.0, 0.0, 0.35) * (1.0 - d / CLOSE_GORE_RANGE))


func _on_explosion(pos: Vector3, radius: float, _damage: float) -> void:
	var d: float = pos.distance_to(global_position)
	if d < radius + 30.0:
		glass_state.splatter(&"dirt", clampf((radius + 30.0 - d) / 60.0, 0.05, 0.4))
		_kick(Vector2(_rng.randf_range(-2.0, 2.0), _rng.randf_range(-2.0, 2.0)))


func _on_collapse(_b: Node, pos: Vector3, _mass: float) -> void:
	var d: float = pos.distance_to(global_position)
	if d < 150.0:
		glass_state.splatter(&"dust", 0.35 * (1.0 - d / 150.0))


func _on_severed(_id: StringName, pos: Vector3) -> void:
	var d: float = pos.distance_to(global_position)
	if d < 80.0:
		_splatter(&"blood", 0.5 * (1.0 - d / 80.0))


func _on_mech_damaged(_c: StringName, amount: float, type: int, _pos: Vector3) -> void:
	if type == DamageInfo.Type.ACID:
		glass_state.splatter(&"acid", clampf(amount / 200.0, 0.1, 0.5))
	if amount > 60.0:
		_kick(Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-3.0, 3.0)))
