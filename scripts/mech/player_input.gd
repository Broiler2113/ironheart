class_name PlayerInput
extends Node
## Reads InputMap actions and mouse motion into a MechInput once per physics
## frame. On gamepad the right stick click is shared: a tap cycles the target
## part, a hold (TAP_TIME or longer) free-looks.

const TAP_TIME: float = 0.2
const PRESET_ACTIONS: Array[StringName] = [&"preset_weapons", &"preset_shield", &"preset_mobility", &"preset_balanced"]

var target: MechInput = null
var stats: MechStats = null
var enabled: bool = true

var _mouse_delta: Vector2 = Vector2.ZERO
var _free_look_time: float = -1.0
var _free_look_from_joy: bool = false
var _cycle: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	var motion := event as InputEventMouseMotion
	if motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_delta += motion.screen_relative
	if event.is_action_pressed(&"free_look"):
		_free_look_from_joy = event is InputEventJoypadButton
	if event.is_action_pressed(&"cycle_target"):
		_cycle = 1
	elif event.is_action_pressed(&"cycle_target_prev"):
		_cycle = -1


func poll(delta: float) -> void:
	var c: MechInput = target
	c.clear_impulses()
	if not enabled:
		c.clear_all()
		_mouse_delta = Vector2.ZERO
		return
	c.move = Input.get_axis(&"move_back", &"move_forward")
	c.turn = Input.get_axis(&"turn_left", &"turn_right")

	var look: Vector2 = -_mouse_delta * deg_to_rad(stats.mouse_deg_per_px) * Settings.mouse_sensitivity
	_mouse_delta = Vector2.ZERO
	var stick := Vector2(Input.get_axis(&"aim_right", &"aim_left"), Input.get_axis(&"aim_down", &"aim_up"))
	look += stick * deg_to_rad(stats.stick_deg_per_sec) * Settings.stick_sensitivity * delta
	if Settings.invert_y:
		look.y = -look.y

	var free_look: bool = false
	if Input.is_action_pressed(&"free_look"):
		_free_look_time = maxf(_free_look_time, 0.0) + delta
		free_look = not _free_look_from_joy or _free_look_time >= TAP_TIME
	else:
		if _free_look_from_joy and _free_look_time >= 0.0 and _free_look_time < TAP_TIME:
			_cycle = 1
		_free_look_time = -1.0
	c.free_look = free_look
	if free_look:
		c.look_delta = look
	else:
		c.aim_delta = look

	c.fire_primary = Input.is_action_pressed(&"fire_primary")
	c.fire_missiles = Input.is_action_pressed(&"fire_missiles")
	c.fire_heavy = Input.is_action_pressed(&"fire_heavy")
	c.melee_held = Input.is_action_pressed(&"melee")
	c.melee_pressed = Input.is_action_just_pressed(&"melee")
	c.bunker_pressed = Input.is_action_just_pressed(&"bunker")
	c.boost_pressed = Input.is_action_just_pressed(&"boost")
	c.shield = Input.is_action_pressed(&"shield")
	c.vent = Input.is_action_pressed(&"vent")
	c.repair_pressed = Input.is_action_just_pressed(&"repair")
	c.wipe_pressed = Input.is_action_just_pressed(&"wipe")
	for i: int in PRESET_ACTIONS.size():
		if Input.is_action_just_pressed(PRESET_ACTIONS[i]):
			if Input.is_action_pressed(&"power_fine") and i < 3:
				c.fine_pressed = i
			else:
				c.preset_pressed = i
	c.cycle_target = _cycle
	_cycle = 0
