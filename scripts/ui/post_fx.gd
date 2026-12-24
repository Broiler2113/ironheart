class_name PostFx
extends CanvasLayer
## Full-screen camera effects drawn over the 3D view and under the HUD:
## aberration pulses from heavy hits on the mech, a vignette that deepens as
## structure drops below half, constant lens dirt (shader), and a slight
## pixel filter (`Settings.pixelate`): blocks of 2 px up to 1080p, more above.
## The console screens are left out of the pixel filter: their corners go to
## the shader each frame (up to `MAX_SCREENS` quads) and stay sharp.

const SHADER: Shader = preload("res://shaders/post_fx.gdshader")
const PULSE_DECAY: float = 2.5  ## aberration lost per second
const PULSE_DAMAGE: float = 300.0  ## a hit this heavy gives a full pulse
const MAX_SCREENS: int = 8

var mech: Mech = null
var aberration: float = 0.0
var vignette: float = 0.0
var _mat := ShaderMaterial.new()


func setup(p_mech: Mech) -> void:
	mech = p_mech
	layer = 5
	_mat.shader = SHADER
	var rect := ColorRect.new()
	rect.name = "Screen"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = _mat
	add_child(rect)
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
	_mat.set_shader_parameter(&"pixel", maxf(2.0, roundf(get_viewport().get_visible_rect().size.y / 540.0))
		if Settings.pixelate else 1.0)
	if Settings.pixelate:
		_send_screens()


## The console screens' corners in screen UV, four per screen, for the
## shader to keep out of the pixel filter.
func _send_screens() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var corners := PackedVector2Array()
	corners.resize(MAX_SCREENS * 4)
	var n: int = 0
	if cam != null and mech != null and mech.cockpit != null:
		var view: Vector2 = get_viewport().get_visible_rect().size
		for q: MeshInstance3D in mech.cockpit.screen_quads:
			if n == MAX_SCREENS or not q.is_visible_in_tree():
				break
			var half: Vector2 = (q.mesh as QuadMesh).size * 0.5
			var xf: Transform3D = q.global_transform
			var pts: Array[Vector3] = [xf * Vector3(-half.x, -half.y, 0.0), xf * Vector3(half.x, -half.y, 0.0),
				xf * Vector3(half.x, half.y, 0.0), xf * Vector3(-half.x, half.y, 0.0)]
			if pts.any(func(p: Vector3) -> bool: return cam.is_position_behind(p)):
				continue
			for i: int in 4:
				corners[n * 4 + i] = cam.unproject_position(pts[i]) / view
			n += 1
	_mat.set_shader_parameter(&"screens", corners)
	_mat.set_shader_parameter(&"screen_count", n)
