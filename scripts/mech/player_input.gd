class_name PlayerInput
extends Node
## Reads InputMap actions and mouse motion into a MechInput once per physics
## frame (controls: spec v2 section 6). A tap of boost (shorter than
## TAP_TIME) dashes as it is released; holding it fires the jump jets.
## Shared pad buttons: a tap of the right stick click cycles the target
## part, a hold free-looks; LB + RB raises the shield; LB + D-pad
## up/right/down/left picks the weapons, shield, mobility or balanced
## preset (D-pad up alone is overdrive). A pad alt-fire (LB, RB) fires when
## the button is released without having been part of a chord; holding one
## alone holds the alt (zoom). A tap of Y fires the shoulder weapons and a
## hold vents (the keyboard has E and R). Holding panel mode (Ctrl, Back)
## moves the hand cursor instead of the aim; LMB or A clicks (and neither
## fires nor boosts meanwhile). The "hotkeys only" setting turns it off.

const TAP_TIME: float = 0.2
const PRESET_ACTIONS: Array[StringName] = [&"preset_weapons", &"preset_shield", &"preset_mobility", &"preset_balanced"]
## The D-pad actions that pick presets while LB is held, in preset order.
const PAD_PRESET_ACTIONS: Array[StringName] = [&"overdrive", &"support_2", &"support_3", &"support_1"]
## The D-pad in the same order (up, right, down, left) while the pad's panel button is held.
const PAD_GLASS_ACTIONS: Array[StringName] = [&"wiper_mode", &"washer", &"defrost", &"wipe"]

var target: MechInput = null
var stats: MechStats = null
var enabled: bool = true

var _mouse_delta: Vector2 = Vector2.ZERO
var _free_look_time: float = -1.0
var _free_look_from_joy: bool = false
var _boost_time: float = -1.0
var _shoulder_time: float = -1.0
var _shoulder_from_joy: bool = false
var _cycle: int = 0
var _repair_pick: int = -1
var _repair_cycle: int = 0
var _repair_confirm: bool = false
var _lb: bool = false
var _rb: bool = false
var _chord: bool = false  ## the held shoulder buttons were used in a chord
var _pad_alt: int = 0  ## pad alt-fires released this frame: 1 left, 2 right
var _mouse_delta_px: Vector2 = Vector2.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	# The last device used picks the aim assist level (AimAssist.level).
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.4):
		Settings.using_pad = true
	elif event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventKey:
		Settings.using_pad = false
	var motion := event as InputEventMouseMotion
	if motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_delta += motion.screen_relative
	if event.is_action_pressed(&"free_look"):
		_free_look_from_joy = event is InputEventJoypadButton
	if event.is_action_pressed(&"fire_shoulder"):
		_shoulder_from_joy = event is InputEventJoypadButton
		_shoulder_time = 0.0
	var jb := event as InputEventJoypadButton
	if jb and (jb.button_index == JOY_BUTTON_LEFT_SHOULDER or jb.button_index == JOY_BUTTON_RIGHT_SHOULDER):
		var left: bool = jb.button_index == JOY_BUTTON_LEFT_SHOULDER
		if jb.pressed and (_rb if left else _lb):
			_chord = true
		elif not jb.pressed and not _chord:
			_pad_alt |= 1 if left else 2
		if left:
			_lb = jb.pressed
		else:
			_rb = jb.pressed
		if not _lb and not _rb:
			_chord = false
	if event.is_action_pressed(&"cycle_target"):
		_cycle = 1
	elif event.is_action_pressed(&"cycle_target_prev"):
		_cycle = -1
	var ke := event as InputEventKey
	if ke and ke.pressed and not ke.echo and not Input.is_action_pressed(&"panel_mode"):
		if ke.keycode >= KEY_1 and ke.keycode <= KEY_7:
			_repair_pick = int(ke.keycode) - int(KEY_1)
		elif ke.keycode == KEY_UP:
			_repair_cycle = -1
		elif ke.keycode == KEY_DOWN:
			_repair_cycle = 1
		elif ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER:
			_repair_confirm = true


func poll(delta: float) -> void:
	var c: MechInput = target
	c.clear_impulses()
	if not enabled:
		c.clear_all()
		_mouse_delta = Vector2.ZERO
		return
	c.move = Input.get_axis(&"move_back", &"move_forward")
	c.strafe_mode = true
	c.strafe = Input.get_axis(&"strafe_left", &"strafe_right")

	var look: Vector2 = -_mouse_delta * deg_to_rad(stats.mouse_deg_per_px) * Settings.mouse_sensitivity
	_mouse_delta_px = _mouse_delta
	_mouse_delta = Vector2.ZERO
	var stick := Vector2(Input.get_axis(&"aim_right", &"aim_left"), Input.get_axis(&"aim_down", &"aim_up"))
	look += stick * deg_to_rad(stats.stick_deg_per_sec) * Settings.stick_sensitivity * delta
	if Settings.invert_y:
		look.y = -look.y

	var panel: bool = Input.is_action_pressed(&"panel_mode") and not Settings.hotkeys_only
	c.panel = panel
	if panel:
		c.cursor_delta = _mouse_delta_px + Vector2(-stick.x, -stick.y) * stats.panel_cursor_speed * get_viewport().get_visible_rect().size.y * delta
		c.panel_click = Input.is_action_just_pressed(&"fire_left") or Input.is_action_just_pressed(&"boost")
		look = Vector2.ZERO
	_mouse_delta_px = Vector2.ZERO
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

	c.fire_left = Input.is_action_pressed(&"fire_left")
	c.fire_right = Input.is_action_pressed(&"fire_right")
	c.alt_left = Input.is_action_pressed(&"alt_fire_left") and not _chord
	c.alt_right = Input.is_action_pressed(&"alt_fire_right") and not _chord
	c.alt_left_pressed = (Input.is_action_just_pressed(&"alt_fire_left") and not _lb) or (_pad_alt & 1) != 0
	c.alt_right_pressed = (Input.is_action_just_pressed(&"alt_fire_right") and not _rb) or (_pad_alt & 2) != 0
	_pad_alt = 0
	var shoulder_down: bool = Input.is_action_pressed(&"fire_shoulder")
	var pad_vent: bool = false
	if _shoulder_from_joy:
		if shoulder_down and _shoulder_time >= 0.0:
			_shoulder_time += delta
			pad_vent = _shoulder_time >= TAP_TIME
		elif not shoulder_down and _shoulder_time >= 0.0:
			c.shoulder_pressed = _shoulder_time < TAP_TIME
			_shoulder_time = -1.0
	else:
		c.shoulder_pressed = Input.is_action_just_pressed(&"fire_shoulder")
	c.overdrive_pressed = Input.is_action_just_pressed(&"overdrive") and not _lb
	c.melee_held = Input.is_action_pressed(&"melee")
	c.melee_pressed = Input.is_action_just_pressed(&"melee")
	var boost_down: bool = Input.is_action_pressed(&"boost")
	if Input.is_action_just_pressed(&"boost"):
		_boost_time = 0.0
	elif boost_down and _boost_time >= 0.0:
		_boost_time += delta
	c.jets = boost_down and _boost_time >= TAP_TIME
	if not boost_down and _boost_time >= 0.0:
		c.boost_pressed = _boost_time < TAP_TIME
		_boost_time = -1.0
	c.sprint = Input.is_action_pressed(&"sprint")
	c.slide_pressed = Input.is_action_just_pressed(&"slide")
	c.shield = Input.is_action_pressed(&"shield") or (_lb and _rb)
	c.vent = Input.is_action_pressed(&"vent") or pad_vent
	c.repair_pressed = Input.is_action_just_pressed(&"repair")
	c.wipe_pressed = Input.is_action_just_pressed(&"wipe")
	c.wiper_mode_pressed = Input.is_action_just_pressed(&"wiper_mode") and not c.wipe_pressed  # Shift+N is an N too
	c.washer_pressed = Input.is_action_just_pressed(&"washer")
	c.peek = Input.is_action_pressed(&"peek")
	c.defrost_pressed = Input.is_action_just_pressed(&"defrost")
	if panel and Settings.using_pad:
		for i: int in PAD_GLASS_ACTIONS.size():
			if Input.is_action_just_pressed(PAD_PRESET_ACTIONS[i]):
				c.overdrive_pressed = false
				c.press(PAD_GLASS_ACTIONS[i])
	for i: int in 4:
		if Input.is_action_just_pressed(StringName("support_%d" % (i + 1))) and not _lb and not (panel and Settings.using_pad):
			c.support_pressed = i
	for i: int in PRESET_ACTIONS.size():
		if Input.is_action_just_pressed(PRESET_ACTIONS[i]):
			if Input.is_action_pressed(&"panel_mode") and i < 3:
				c.fine_pressed = i
			else:
				c.preset_pressed = i
		elif _lb and Input.is_action_just_pressed(PAD_PRESET_ACTIONS[i]):
			c.preset_pressed = i
			_chord = true
	c.cycle_target = _cycle
	_cycle = 0
	c.repair_pick = _repair_pick
	_repair_pick = -1
	c.repair_cycle = _repair_cycle
	_repair_cycle = 0
	c.repair_confirm = _repair_confirm
	_repair_confirm = false
	if panel:
		c.fire_left = false
		c.fire_right = false
		c.boost_pressed = false
		c.jets = false
		_boost_time = -1.0
