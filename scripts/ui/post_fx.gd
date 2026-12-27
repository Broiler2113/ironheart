class_name PostFx
extends CanvasLayer
## Full-screen camera effects drawn over the 3D view and under the HUD:
## aberration pulses from heavy hits on the mech, a vignette that deepens as
## structure drops below half, constant lens dirt (shader), heat shimmer on the
## glass as the mech runs hot, and a slight
## pixel filter (`Settings.pixelate`): blocks of 2 px up to 1080p, more above.
## The console screens are left out of the pixel filter: their corners go to
## the shader each frame (up to `MAX_SCREENS` quads) and stay sharp. The glass
## HUD goes over it all, projected onto the window (`Cockpit.hud_mat`).

const SHADER: Shader = preload("res://shaders/post_fx.gdshader")
const PULSE_DECAY: float = 2.5  ## aberration lost per second
const PULSE_DAMAGE: float = 300.0  ## a hit this heavy gives a full pulse
const MAX_SCREENS: int = 8

var mech: Mech = null
var aberration: float = 0.0
var vignette: float = 0.0
var _mat := ShaderMaterial.new()
var _glass := ColorRect.new()


func setup(p_mech: Mech) -> void:
	mech = p_mech
	layer = 5
	process_priority = 100  # after the cockpit and the camera have moved
	_mat.shader = SHADER
	var rect := ColorRect.new()
	rect.name = "Screen"
	rect.material = _mat
	_glass.name = "GlassHud"
	for r: ColorRect in [rect, _glass]:
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(r)
	Events.mech_damaged.connect(_on_mech_damaged)


func _on_mech_damaged(_c: StringName, amount: float, _type: int, _pos: Vector3) -> void:
	aberration = maxf(aberration, clampf(amount / PULSE_DAMAGE, 0.0, 1.0))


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
