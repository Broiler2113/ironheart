class_name Cockpit
extends Node3D
## Cockpit interior built from primitives around the pilot's eye point
## (spec 7.2): window frame and struts, console with four diegetic screens,
## side panels, seat and harness, warning lamps, hanging items that swing
## with the mech, the windshield layer (GlassState + cockpit_glass shader)
## and interior lighting that follows the mech's alert state.

const EYE := Vector3(0.0, 0.45, -0.35)
const WINDOW_Z: float = -2.1
const WINDOW_SIZE := Vector2(4.8, 1.9)
const WINDOW_CENTER_Y: float = 0.45
const SCREEN_SIZE := Vector2(0.5, 0.3125)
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
## The hand cursor picks a control within this share of the screen height.
const PICK_RADIUS: float = 0.06
## Hanging items: pivot under the window frame, cord length.
const CLOSE_GORE_RANGE: float = 35.0
const HANGERS: Array[Vector4] = [Vector4(1.25, 1.33, -2.0, 0.2), Vector4(-1.6, 1.33, -2.0, 0.28)]

var mech: Mech = null
var eye_position: Vector3 = EYE
var glass: MeshInstance3D
var glass_state := GlassState.new()
var interior_light: OmniLight3D
var flash_light: OmniLight3D = null
var console_top: Node3D
var screens: Array[CockpitScreen] = []
var screen_quads: Array[MeshInstance3D] = []
var alert: int = MechIntegrity.Alert.NORMAL
## Windshield speed-line strength this frame (0..1).
var speed_lines: float = 0.0
## Impact-driven HUD glitch pulse (0..1) and screen rattle intensity.
var hud_glitch_pulse: float = 0.0
var screen_jitter: float = 0.0
var controls: Array[PanelControl] = []
## Panel mode: held this frame; the hand cursor (share of the viewport) and
## the control under it.
var panel_active: bool = false
var cursor := Vector2(0.5, 0.75)
var hover: PanelControl = null

var _glass_mat: ShaderMaterial = null
var _cracks_hash: int = 0
var _lamps: Array[StandardMaterial3D] = []
var _hangers: Array[Node3D] = []
var _swing: Array[Vector2] = []  ## per hanger: tilt about x, z (rad)
var _swing_vel: Array[Vector2] = []
var _prev_pos: Vector3 = Vector3.INF
var _prev_vel: Vector3 = Vector3.ZERO
var _clock: float = 0.0
var _flicker: float = 1.0
var _flicker_wait: float = 0.0
var _flash_left: float = 0.0
var _flash_dur: float = 0.1
var _flash_peak: float = 0.0
var _rng := RandomNumberGenerator.new()


func build() -> void:
	var shell := MeshUtil.mat(Color(0.12, 0.12, 0.13), 0.85, 0.3)
	var frame := MeshUtil.mat(Color(0.2, 0.2, 0.21), 0.6, 0.7)
	var trim := MeshUtil.mat(Color(0.55, 0.3, 0.1), 0.6, 0.3)
	var seat_mat := MeshUtil.mat(Color(0.08, 0.08, 0.09), 0.95, 0.0)

	var half_w: float = 2.7
	var wy0: float = WINDOW_CENTER_Y - WINDOW_SIZE.y * 0.5
	var wy1: float = WINDOW_CENTER_Y + WINDOW_SIZE.y * 0.5
	# Shell: floor, ceiling, back, sides, wall below and above the window.
	MeshUtil.box(Vector3(half_w * 2.0, 0.15, 4.6), shell, self, Vector3(0.0, -1.55, -0.1))
	MeshUtil.box(Vector3(half_w * 2.0, 0.15, 4.6), shell, self, Vector3(0.0, 1.8, -0.1))
	MeshUtil.box(Vector3(half_w * 2.0, 3.4, 0.15), shell, self, Vector3(0.0, 0.1, 2.2))
	for side: int in [-1, 1]:
		MeshUtil.box(Vector3(0.15, 3.4, 4.6), shell, self, Vector3(half_w * side, 0.1, -0.1))
	MeshUtil.box(Vector3(half_w * 2.0, wy0 + 1.55, 0.15), shell, self, Vector3(0.0, (wy0 - 1.55) * 0.5, WINDOW_Z))
	MeshUtil.box(Vector3(half_w * 2.0, 1.8 - wy1, 0.15), shell, self, Vector3(0.0, (wy1 + 1.8) * 0.5, WINDOW_Z))
	# Window frame and struts.
	MeshUtil.box(Vector3(WINDOW_SIZE.x + 0.3, 0.14, 0.25), frame, self, Vector3(0.0, wy0, WINDOW_Z + 0.05))
	MeshUtil.box(Vector3(WINDOW_SIZE.x + 0.3, 0.14, 0.25), frame, self, Vector3(0.0, wy1, WINDOW_Z + 0.05))
	for x: float in [-WINDOW_SIZE.x * 0.5, -0.85, 0.85, WINDOW_SIZE.x * 0.5]:
		MeshUtil.box(Vector3(0.12, WINDOW_SIZE.y, 0.22), frame, self, Vector3(x, WINDOW_CENTER_Y, WINDOW_Z + 0.06))
	# Console below the window, sloped toward the pilot, with the screens.
	console_top = MeshUtil.pivot("ConsoleTop", self, Vector3(0.0, -0.55, -1.6))
	console_top.rotation_degrees.x = 28.0
	MeshUtil.box(Vector3(4.6, 0.12, 1.0), shell, console_top)
	MeshUtil.box(Vector3(4.6, 1.0, 0.9), shell, self, Vector3(0.0, -1.05, -1.65))
	MeshUtil.box(Vector3(4.7, 0.06, 0.06), trim, console_top, Vector3(0.0, 0.07, 0.48))
	for i: int in 4:
		_add_screen(i, Vector3((float(i) - 1.5) * (SCREEN_SIZE.x + 0.06), 0.07, -0.28), frame)
	# Side panels with switches.
	var switch_on := MeshUtil.mat(Color(0.2, 1.0, 0.4), 0.5, 0.0, Color(0.2, 1.0, 0.4), 2.0)
	var switch_warn := MeshUtil.mat(Color(1.0, 0.6, 0.1), 0.5, 0.0, Color(1.0, 0.6, 0.1), 2.0)
	for side: int in [-1, 1]:
		var panel := MeshUtil.pivot("SidePanel", self, Vector3(2.1 * side, -0.35, -0.6))
		panel.rotation_degrees = Vector3(0.0, -35.0 * side, 0.0)
		MeshUtil.box(Vector3(0.1, 1.1, 1.3), shell, panel)
		for i: int in 8:
			MeshUtil.box(Vector3(0.05, 0.07, 0.1), switch_on if i % 3 != 0 else switch_warn, panel,
				Vector3(-0.07 * side, -0.35 + float(i % 4) * 0.22, -0.35 + float(i % 2) * 0.5))
		MeshUtil.batch(panel)
	# Warning lamps above the window.
	for i: int in LAMP_COLORS.size():
		var m := MeshUtil.mat(LAMP_COLORS[i] * 0.25, 0.4, 0.0, LAMP_COLORS[i], 0.0)
		_lamps.append(m)
		MeshUtil.box(Vector3(0.2, 0.07, 0.04), m, self, Vector3((float(i) - 1.5) * 0.28, wy1 + 0.13, WINDOW_Z + 0.12))
	# Seat and harness behind the pilot.
	MeshUtil.box(Vector3(1.0, 0.25, 1.0), seat_mat, self, Vector3(0.0, -0.75, 0.35))
	MeshUtil.box(Vector3(1.0, 1.6, 0.25), seat_mat, self, Vector3(0.0, 0.15, 0.95))
	for side: int in [-1, 1]:
		MeshUtil.box(Vector3(0.08, 1.2, 0.05), trim, self, Vector3(0.28 * side, 0.2, 0.8))
	# Hanging items: a tag on a chain and a coiled cable with a plug.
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
	# Windshield layer.
	glass = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = WINDOW_SIZE
	glass.mesh = q
	glass.position = Vector3(0.0, WINDOW_CENTER_Y, WINDOW_Z)
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = load("res://shaders/cockpit_glass.gdshader") as Shader
	_glass_mat.set_shader_parameter(&"aspect", WINDOW_SIZE.x / WINDOW_SIZE.y)
	_glass_mat.set_shader_parameter(&"residue", GlassState.BLOOD_RESIDUE)
	glass.material_override = _glass_mat
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glass)
	interior_light = OmniLight3D.new()
	interior_light.position = Vector3(0.0, 1.5, 0.2)
	interior_light.omni_range = 4.5
	interior_light.light_color = LIGHT_NORMAL
	interior_light.light_energy = 0.6
	interior_light.shadow_enabled = false
	add_child(interior_light)
	flash_light = OmniLight3D.new()
	flash_light.name = "ImpactFlashLight"
	flash_light.position = Vector3(0.0, 0.8, -1.6)
	flash_light.omni_range = 6.0
	flash_light.light_color = Color(1.0, 0.85, 0.55)
	flash_light.light_energy = 0.0
	flash_light.shadow_enabled = false
	add_child(flash_light)
	MeshUtil.batch(self, [glass])
	MeshUtil.batch(console_top)
	for i: int in PANEL.size():
		var c := PanelControl.new()
		console_top.add_child(c)
		c.build(PANEL[i][0] as StringName, PANEL[i][1] as String, int(PANEL[i][2]), PANEL[i][3] as Color)
		c.position = Vector3((float(i) - float(PANEL.size() - 1) * 0.5) * 0.36, 0.06, 0.18)
		controls.append(c)
	Events.glass_impact.connect(glass_state.impact)
	Events.glass_splatter.connect(_splatter)
	Events.hit_confirmed.connect(_on_hit_confirmed)
	Settings.changed.connect(_on_settings_changed)
	Events.explosion.connect(_on_explosion)
	Events.building_collapse_started.connect(_on_collapse)
	Events.monster_part_severed.connect(_on_severed)
	Events.mech_damaged.connect(_on_mech_damaged)
	Events.mech_footstep.connect(func(_p: Vector3, side: int) -> void: _kick(Vector2(0.0, 0.6 * float(side))))


## One screen: a SubViewport drawn by a CockpitScreen, shown on a quad lying
## on the console top, in a bezel.
func _add_screen(kind: int, at: Vector3, bezel: Material) -> void:
	var sub := SubViewport.new()
	sub.name = "Screen%d" % kind
	sub.size = CockpitScreen.SIZE
	sub.disable_3d = true
	sub.render_target_update_mode = SubViewport.UPDATE_ONCE  # CockpitScreen asks for each refresh
	add_child(sub)
	var screen := CockpitScreen.new()
	screen.kind = kind
	screen.mech = mech
	sub.add_child(screen)
	screens.append(screen)
	var quad := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = SCREEN_SIZE
	quad.mesh = mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = sub.get_texture()
	quad.material_override = m
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.position = at
	quad.rotation_degrees.x = -90.0
	console_top.add_child(quad)
	screen_quads.append(quad)
	MeshUtil.box(Vector3(SCREEN_SIZE.x + 0.04, 0.02, SCREEN_SIZE.y + 0.04), bezel, console_top, at - Vector3(0.0, 0.012, 0.0))


## Panel mode (spec v2 7.3): the hand cursor moves over the console and a
## click works the control under it, which presses its action into the
## mech's input exactly as its hotkey does. Latched levers press theirs
## every frame, panel mode or not.
func update_panel(input: MechInput, cam: Camera3D) -> void:
	panel_active = input.panel
	hover = null
	if input.panel:
		var view: Vector2 = get_viewport().get_visible_rect().size
		cursor = (cursor + input.cursor_delta / view).clamp(Vector2.ZERO, Vector2.ONE)
		hover = pick(cam, cursor * view)
		if input.panel_click and hover:
			click(hover, input)
		elif input.panel_click and cam and mech:
			input.mark = tactical_point(cam, cursor * view)
	for c: PanelControl in controls:
		if c.on:
			input.press(c.action)


func click(c: PanelControl, input: MechInput) -> void:
	if c.activate() and c.kind != PanelControl.Kind.LEVER:
		input.press(c.action)


## The tactical table (spec v2 7.3): the world point under `at` (viewport
## pixels) on the TACTICAL screen, which MAP supports land on; INF off it.
func tactical_point(cam: Camera3D, at: Vector2) -> Vector3:
	var quad: MeshInstance3D = screen_quads[CockpitScreen.Kind.RADAR]
	var hit: Variant = Plane(quad.global_basis.z.normalized(), quad.global_position) \
		.intersects_ray(cam.project_ray_origin(at), cam.project_ray_normal(at))
	if hit == null:
		return Vector3.INF
	var local: Vector3 = quad.global_transform.affine_inverse() * (hit as Vector3)
	var uv := Vector2(local.x / SCREEN_SIZE.x + 0.5, 0.5 - local.y / SCREEN_SIZE.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return Vector3.INF
	return CockpitScreen.radar_world(uv * Vector2(CockpitScreen.SIZE), mech.global_position, mech.torso_world_yaw())


## The control nearest `at` (viewport pixels) within PICK_RADIUS.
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


## A hit on the cockpit breaks a working control (its hotkey still works).
func break_random() -> void:
	var ok: Array[PanelControl] = controls.filter(func(c: PanelControl) -> bool: return not c.broken)
	if not ok.is_empty():
		ok[_rng.randi() % ok.size()].break_off()


func wipe() -> void:
	if glass_state.start_wipe():
		AudioManager.play(&"wiper")


func _process(delta: float) -> void:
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
	AudioManager.set_glass_damage(maxf(glass_state.damage(), 1.0 - mech.integrity.fraction(&"cockpit")))
	alert = mech.integrity.alert(mech.heat.is_warning(), mech.heat.is_overheated())
	_update_light(delta)
	_update_lamps()
	_update_hangers(delta)
	var g := glass_state
	if g.cracks.hash() != _cracks_hash:  # cracks only change on impacts and repairs
		_cracks_hash = g.cracks.hash()
		var packed: Array[Vector4] = g.cracks.duplicate()
		packed.resize(GlassState.MAX_CRACKS)
		_glass_mat.set_shader_parameter(&"cracks", packed)
		_glass_mat.set_shader_parameter(&"crack_count", g.cracks.size())
	_glass_mat.set_shader_parameter(&"blood", g.blood)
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


## Normal cool white, warning amber pulse, critical red flash, reactor leak
## flicker.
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


## Pendulums driven by the cockpit's own acceleration (clamped against
## teleports) plus kicks from footsteps and blasts.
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

## Blood on the glass follows the gore setting (none when Off).
func _splatter(kind: StringName, amount: float) -> void:
	glass_state.splatter(kind, amount * (VfxManager.gore_scale() if kind == &"blood" else 1.0))


func _on_settings_changed() -> void:
	if VfxManager.gore_scale() == 0.0:
		glass_state.blood = 0.0
		glass_state.streaks = 0.0


## Flesh struck at close range spatters the windshield.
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
