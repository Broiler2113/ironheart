class_name PostFx
extends CanvasLayer
## Full-screen camera effects drawn over the 3D view and under the HUD:
## aberration pulses from heavy hits on the mech, a vignette that deepens as
## structure drops below half, what the window does with the finished picture
## (spec v2.5 2.5 and 2.6: heat shimmer, glare of the sun and of blasts, rings
## and tremble in the glass, a white-out and the glass that dims against it),
## and a slight pixel filter (`Settings.pixelate`): blocks of 2 px up to 1080p, more above.
## The console screens are left out of the pixel filter: their corners go to
## the shader each frame (up to `MAX_SCREENS` quads) and stay sharp. The glass
## HUD goes over it all, projected onto the window (`Cockpit.hud_mat`).

const SHADER: Shader = preload("res://shaders/post_fx.gdshader")
const PULSE_DECAY: float = 2.5  ## aberration lost per second
const PULSE_DAMAGE: float = 300.0  ## a hit this heavy gives a full pulse
const MAX_SCREENS: int = 8
const BLASTS: int = 3  ## glares besides the sun's
const BLAST_TIME: float = 0.45  ## s one glares
const FLASH_REST: float = 0.34  ## s between white-outs: never more than three a second
const RING_SPEED: float = 3.4  ## canvas heights a second
const RING_TIME: float = 0.6
const STREAKS: int = 6  ## the shader's taps to a side

static var glare: float = 1.0  ## PerfGovernor's part of the streaks

var mech: Mech = null
var aberration: float = 0.0
var vignette: float = 0.0
var white: float = 0.0  ## the white-out of a blast right beside the window
var dim: float = 0.0  ## how far the polarised glass has darkened
var _flash_rest: float = 0.0
var _blasts: Array[Dictionary] = []  ## pos, size (of the picture's height), strength, left (s)
var _rings: Array[Vector4] = []  ## where on the canvas (3.5 : 1), age (s), strength
var _mat := ShaderMaterial.new()
var _glass := ColorRect.new()
var _rng := RandomNumberGenerator.new()


func setup(p_mech: Mech) -> void:
	mech = p_mech
	layer = 5
	process_priority = 100  # after the cockpit and the camera have moved
	_mat.shader = SHADER
	_mat.set_shader_parameter(&"grime_tex", load("res://assets/textures/vfx/glass_grime.png"))
	_mat.set_shader_parameter(&"glare_tex", load("res://assets/textures/vfx/glass_glare.png"))
	var rect := ColorRect.new()
	rect.name = "Screen"
	rect.material = _mat
	_glass.name = "GlassHud"
	for r: ColorRect in [rect, _glass]:
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(r)
	Events.mech_damaged.connect(_on_mech_damaged)
	Events.explosion.connect(_on_explosion)
	Events.glass_impact.connect(func(uv: Vector2, strength: float) -> void: _ring(uv, 0.4 + strength))


func _on_mech_damaged(_c: StringName, amount: float, _type: int, _pos: Vector3) -> void:
	aberration = maxf(aberration, clampf(amount / PULSE_DAMAGE, 0.0, 1.0))


func _on_explosion(pos: Vector3, radius: float, _damage: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var d: float = maxf(cam.global_position.distance_to(pos), 1.0)
	var behind: bool = cam.is_position_behind(pos)
	if d < radius * 25.0 and not behind:
		if _blasts.size() >= BLASTS:
			_blasts.pop_front()
		_blasts.append({"pos": pos, "size": clampf(radius * 5.0 / d, 0.12, 1.1), "strength": clampf(radius * 6.0 / d, 0.15, 1.0), "left": BLAST_TIME})
	if d < radius * 2.5 + 20.0:
		var view: Vector2 = get_viewport().get_visible_rect().size
		_ring(Vector2(0.5, 0.4) if behind else cam.unproject_position(pos) / view, clampf(radius * 2.0 / d, 0.2, 1.0))
	if d < radius * 1.5 + 6.0 and _flash_rest <= 0.0:
		_flash_rest = FLASH_REST
		white = maxf(white, 0.75 * Settings.flash_intensity * (0.35 if Settings.reduced_effects else 1.0) * (1.0 - 0.7 * dim))


func _ring(uv: Vector2, strength: float) -> void:
	if mech == null or mech.cockpit == null or mech.cockpit.hud_mat == null:
		return
	var to_canvas: Variant = mech.cockpit.hud_mat.get_shader_parameter(&"to_canvas")
	if to_canvas == null:
		return
	var q: Vector3 = to_canvas as Basis * Vector3(uv.x, uv.y, 1.0)
	if q.z <= 0.0:
		return
	if _rings.size() >= 2:
		_rings.pop_front()
	_rings.append(Vector4(q.x / q.z * 3.5, q.y / q.z, 0.0, strength))


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"post_fx.process", probe_t0)


func _probed_process(delta: float) -> void:
	aberration = move_toward(aberration, 0.0, delta * PULSE_DECAY)
	var s: MechIntegrity = mech.integrity if mech else null
	vignette = clampf(1.0 - s.structure / (s.stats.structure_max * 0.5), 0.0, 1.0) if s else 0.0
	_mat.set_shader_parameter(&"aberration", aberration)
	_mat.set_shader_parameter(&"vignette", vignette)
	_mat.set_shader_parameter(&"heat", 0.0 if mech == null else (1.0 if mech.heat.is_overheated() else
		clampf((mech.heat.fraction() - 0.75) * 2.0, 0.0, 0.5)))
	_mat.set_shader_parameter(&"pixel", maxf(2.0, roundf(get_viewport().get_visible_rect().size.y / 540.0))
		if Settings.pixelate else 1.0)
	_send_screens()
	_tick_glass(delta)


## The sun's and the blasts' glare, the rings and the tremble, the white-out and
## the polarised glass (none in the basic optics, none under EMP) that answers it.
func _tick_glass(delta: float) -> void:
	_mat.set_shader_parameter(&"optics", 1.0 if _glass.visible else 0.0)
	_flash_rest -= delta
	white = move_toward(white, 0.0, delta * 3.0)
	for b: Dictionary in _blasts:
		b["left"] = float(b["left"]) - delta
	_blasts = _blasts.filter(func(b: Dictionary) -> bool: return float(b["left"]) > 0.0)
	for i: int in _rings.size():
		_rings[i].z += delta
	_rings = _rings.filter(func(r: Vector4) -> bool: return r.z < RING_TIME)
	if not _glass.visible:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	var view: Vector2 = get_viewport().get_visible_rect().size
	var at: Array[Vector4] = []
	var colors := PackedVector3Array()
	var load_on: float = white
	var share: float = Settings.flash_intensity * (0.5 if Settings.reduced_effects else 1.0)
	var sun: Vector4 = mech.cockpit.sun_seen()
	var way := Vector3(sun.x, sun.y, sun.z)
	if sun.w > 0.02 and not cam.is_position_behind(cam.global_position + way):
		var uv: Vector2 = cam.unproject_position(cam.global_position + way * 100.0) / view
		at.append(Vector4(uv.x, uv.y, 1.2, sun.w * 0.3))
		colors.append(Vector3(1.0, 0.86, 0.66))
		load_on = maxf(load_on, sun.w * 0.4 * smoothstep(0.75, 0.3, uv.distance_to(Vector2(0.5, 0.5))))
	for b: Dictionary in _blasts:
		var pos: Vector3 = b["pos"]
		if cam.is_position_behind(pos):
			continue
		var uv: Vector2 = cam.unproject_position(pos) / view
		var lit: float = float(b["strength"]) * pow(float(b["left"]) / BLAST_TIME, 1.5) * share
		at.append(Vector4(uv.x, uv.y, float(b["size"]), lit))
		colors.append(Vector3(1.0, 0.72, 0.42))
		load_on = maxf(load_on, lit)
	var tier: SensorTierDef = mech.cockpit.glass_hud.sensor_tier_def()
	var want: float = 0.0 if mech.emp_left > 0.0 or tier == null else tier.dimming * clampf(load_on * 1.6, 0.0, 1.0)
	dim = move_toward(dim, want, delta * (9.0 if want > dim else 0.8))
	_mat.set_shader_parameter(&"streaks", roundi(STREAKS * glare))
	_mat.set_shader_parameter(&"glare_count", at.size() if glare > 0.0 else 0)
	at.resize(4)
	colors.resize(4)
	_mat.set_shader_parameter(&"glares", at)
	_mat.set_shader_parameter(&"glare_colors", colors)
	var rings: Array[Vector4] = []
	for r: Vector4 in _rings:
		rings.append(Vector4(r.x, r.y, r.z * RING_SPEED, r.w * (1.0 - r.z / RING_TIME)))
	rings.resize(2)
	_mat.set_shader_parameter(&"shocks", rings)
	var shake: float = mech.cockpit.screen_jitter * Settings.camera_shake * 0.0022
	_mat.set_shader_parameter(&"tremor", Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * shake)
	_mat.set_shader_parameter(&"dim", dim)
	mech.cockpit.shade(dim, white)
	_mat.set_shader_parameter(&"sill", mech.cockpit.sill())
	_mat.set_shader_parameter(&"from_canvas", (mech.cockpit.hud_mat.get_shader_parameter(&"to_canvas") as Basis).inverse())


## Sends both materials the console screens' place in the view (the pixel filter
## leaves the screens alone, the glass HUD hides behind their frames) and the
## window's.
func _send_screens() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	_glass.visible = cam != null and mech != null and mech.cockpit != null and mech.rig != null and cam == mech.rig.camera
	if not _glass.visible:
		_mat.set_shader_parameter(&"screen_count", 0)
		_mat.set_shader_parameter(&"heat", 0.0)
		return
	var view: Vector2 = get_viewport().get_visible_rect().size
	_glass.material = mech.cockpit.hud_mat
	mech.cockpit.hud_mat.set_shader_parameter(&"to_canvas", mech.cockpit.hud_projection(cam, view.x / view.y))
	for k: StringName in [&"to_canvas", &"panes"]:
		_mat.set_shader_parameter(k, mech.cockpit.hud_mat.get_shader_parameter(k))
	_send_quads(_mat, cam, view, Vector2.ONE)
	_send_quads(mech.cockpit.hud_mat, cam, view, Cockpit.BEZEL_OUTER / Cockpit.BEZEL)


## The screens' corners in screen UV, four per screen, each screen `grow` times
## its size.
func _send_quads(mat: ShaderMaterial, cam: Camera3D, view: Vector2, grow: Vector2) -> void:
	var corners := PackedVector2Array()
	for q: MeshInstance3D in mech.cockpit.screen_quads:
		var half: Vector2 = (q.mesh as QuadMesh).size * 0.5 * grow
		var xf: Transform3D = q.global_transform
		var pts: Array[Vector3] = [xf * Vector3(-half.x, -half.y, 0.0), xf * Vector3(half.x, -half.y, 0.0),
			xf * Vector3(half.x, half.y, 0.0), xf * Vector3(-half.x, half.y, 0.0)]
		if q.is_visible_in_tree() and not pts.any(func(p: Vector3) -> bool: return cam.is_position_behind(p)):
			for p: Vector3 in pts:
				corners.append(cam.unproject_position(p) / view)
	mat.set_shader_parameter(&"screen_count", mini(corners.size() >> 2, MAX_SCREENS))
	corners.resize(MAX_SCREENS * 4)
	mat.set_shader_parameter(&"screens", corners)
