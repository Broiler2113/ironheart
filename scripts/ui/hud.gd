class_name Hud
extends Node
## Diegetic mission HUD coordinator (spec v2.1 0, 1.1–1.3).
## The flat screen-space HUD overlay has been REMOVED: Hud is a plain Node (not
## a CanvasLayer) that binds Cockpit's GlassHudViewport + 7 physical console
## screens S1..S7, Comms, and camera PostFx. Sensor degradation, EMP blackout
## and power dimming are pushed directly onto Cockpit's glass HUD shader.

var mech: Mech = null
## Points to mech.cockpit.glass_hud (drawn inside Cockpit's 3D GlassHudViewport).
var canvas: HudCanvas = null
var degradation: float = 0.0
var emp: float = 0.0
var post_fx: PostFx = null
var comms: Comms = null

var _emp_left: float = 0.0


func setup(m: Mech) -> void:
	mech = m
	if mech and mech.cockpit:
		canvas = mech.cockpit.glass_hud
	comms = Comms.new()
	comms.name = "Comms"
	add_child(comms)
	post_fx = PostFx.new()
	post_fx.name = "PostFx"
	add_child(post_fx)
	post_fx.setup(m)
	Events.emp_hit.connect(func(d: float) -> void: _emp_left = maxf(_emp_left, d))


## Intro boot-up progress (0..1); 1 shows the full glass HUD.
func set_boot(v: float) -> void:
	if canvas:
		canvas.boot = clampf(v, 0.0, 1.0)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"hud.process", probe_t0)


func _probed_process(delta: float) -> void:
	_emp_left = maxf(_emp_left - delta, 0.0)
	if mech:
		degradation = mech.integrity.hud_degradation()
	var glitch: float = mech.cockpit.hud_glitch_pulse if mech and mech.cockpit else 0.0
	emp = clampf(_emp_left / 0.3, 0.0, 1.0)
	if mech and mech.cockpit:
		canvas = mech.cockpit.glass_hud  # a swapped cockpit builds a new one
		canvas.visible = _emp_left < 0.15
		var power_dim: float = clampf(mech.power.pool_mult if mech.power else 1.0, 0.25, 1.0)
		mech.cockpit.set_glass_hud_state(clampf(degradation + glitch * 0.65, 0.0, 1.0), emp, power_dim)
