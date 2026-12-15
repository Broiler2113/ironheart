class_name Hud
extends CanvasLayer
## Main combat HUD overlay. HudCanvas draws into a transparent SubViewport
## that is shown through a TextureRect with the scanline/distortion shader,
## so sensor damage (degradation, from the sensors' HP) and EMP (emp)
## distort the HUD only.

var mech: Mech = null
var canvas: HudCanvas = null
var degradation: float = 0.0
var emp: float = 0.0
var post_fx: PostFx = null
var comms: Comms = null

var _sub: SubViewport = null
var _mat: ShaderMaterial = null
var _emp_left: float = 0.0


func setup(m: Mech) -> void:
	mech = m
	layer = 10
	_sub = SubViewport.new()
	_sub.name = "HudViewport"
	_sub.transparent_bg = true
	_sub.disable_3d = true
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_sub)
	canvas = HudCanvas.new()
	canvas.mech = m
	_sub.add_child(canvas)
	comms = Comms.new()
	comms.name = "Comms"
	add_child(comms)
	post_fx = PostFx.new()
	post_fx.name = "PostFx"
	add_child(post_fx)
	post_fx.setup(m)
	var rect := TextureRect.new()
	rect.name = "HudView"
	rect.texture = _sub.get_texture()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/hud_distortion.gdshader") as Shader
	rect.material = _mat
	add_child(rect)
	get_viewport().size_changed.connect(_resize)
	_resize()
	Events.emp_hit.connect(func(d: float) -> void: _emp_left = maxf(_emp_left, d))


## Intro boot-up progress (0..1); 1 shows the full HUD.
func set_boot(v: float) -> void:
	canvas.boot = clampf(v, 0.0, 1.0)


func _resize() -> void:
	var s: Vector2 = get_viewport().get_visible_rect().size
	_sub.size = Vector2i(s)
	canvas.size = s


## EMP: the HUD content blacks out to static, then fades back in.
func _process(delta: float) -> void:
	_emp_left = maxf(_emp_left - delta, 0.0)
	if mech:
		degradation = mech.integrity.hud_degradation()
	var glitch: float = mech.cockpit.hud_glitch_pulse if mech and mech.cockpit else 0.0
	emp = clampf(_emp_left / 0.3, 0.0, 1.0)
	canvas.visible = _emp_left < 0.15
	_mat.set_shader_parameter(&"degradation", clampf(degradation + glitch * 0.65, 0.0, 1.0))
	_mat.set_shader_parameter(&"emp", emp)
