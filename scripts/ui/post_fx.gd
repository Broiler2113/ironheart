class_name PostFx
extends CanvasLayer
## Full-screen camera effects drawn over the 3D view and under the HUD:
## aberration pulses from heavy hits on the mech, a vignette that deepens as
## structure drops below half, constant lens dirt (shader), and a slight
## pixel filter (`Settings.pixelate`): blocks of 2 px up to 1080p, more above.

const SHADER: Shader = preload("res://shaders/post_fx.gdshader")
const PULSE_DECAY: float = 2.5  ## aberration lost per second
const PULSE_DAMAGE: float = 300.0  ## a hit this heavy gives a full pulse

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
