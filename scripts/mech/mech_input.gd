class_name MechInput
extends RefCounted
## Command state for one physics frame. Filled by PlayerInput or BotPilot,
## consumed by Mech. "pressed" fields are one-frame impulses.

var move: float = 0.0  ## -1..1, forward positive
var turn: float = 0.0  ## -1..1, right positive
## Player controls: the legs follow the cockpit, move and strafe are
## relative to where it faces (strafe -1..1, right positive). Bots steer
## the legs with turn instead.
var strafe_mode: bool = false
var strafe: float = 0.0
var aim_delta: Vector2 = Vector2.ZERO  ## radians: x = yaw (left +), y = pitch (up +)
var aim_target: Vector3 = Vector3.INF  ## if finite, aim straight at this world point
var free_look: bool = false
var look_delta: Vector2 = Vector2.ZERO  ## head free-look delta, radians
var fire_left: bool = false  ## left arm weapon (held)
var fire_right: bool = false
var alt_left: bool = false  ## left arm alt-fire (held: zoom)
var alt_right: bool = false
var alt_left_pressed: bool = false  ## alt-fire press (also the grapple's second button)
var alt_right_pressed: bool = false
var shoulder_pressed: bool = false  ## shoulder missiles
var overdrive_pressed: bool = false
var melee_held: bool = false
var melee_pressed: bool = false
var boost_pressed: bool = false  ## boost dash (a tap of the boost button)
var jets: bool = false  ## jump jets (the boost button held)
var sprint: bool = false
var slide_pressed: bool = false  ## slide; in the air, the air slam
var shield: bool = false
var vent: bool = false
var preset_pressed: int = -1  ## PowerSystem.Preset or -1
var fine_pressed: int = -1  ## system index for fine power adjustment or -1
var cycle_target: int = 0  ## +1 / -1 this frame
var repair_pressed: bool = false
var repair_pick: int = -1  ## 0..6 direct component pick while repair menu is open
var repair_cycle: int = 0  ## +1 / -1 arrow-key selection step while repair menu is open
var repair_confirm: bool = false  ## Enter key confirm while repair menu is open
var repair_cancel: bool = false  ## cancel repair menu this frame
var schematic_part: StringName = &""  ## component clicked directly on S1 SCHEMATIC in panel mode
var wipe_pressed: bool = false  ## one sweep of the wipers
var wiper_mode_pressed: bool = false  ## their dial one click on
var washer_pressed: bool = false
var defrost_pressed: bool = false  ## the glass heating's dial one click on
var support_pressed: int = -1  ## deck slot called this frame or -1
var mark: Vector3 = Vector3.INF  ## tactical table: support map mark this frame
## Panel mode (held): the hand cursor moves (viewport pixels) instead of
## the aim, and a click works the control under it.
var panel: bool = false
var peek: bool = false  ## held: everything on the glass, however hectic it is
var cursor_delta: Vector2 = Vector2.ZERO
var panel_click: bool = false


func clear_impulses() -> void:
	aim_delta = Vector2.ZERO
	look_delta = Vector2.ZERO
	melee_pressed = false
	alt_left_pressed = false
	alt_right_pressed = false
	shoulder_pressed = false
	overdrive_pressed = false
	boost_pressed = false
	slide_pressed = false
	preset_pressed = -1
	fine_pressed = -1
	cycle_target = 0
	repair_pressed = false
	repair_pick = -1
	repair_cycle = 0
	repair_confirm = false
	repair_cancel = false
	schematic_part = &""
	wipe_pressed = false
	wiper_mode_pressed = false
	washer_pressed = false
	defrost_pressed = false
	support_pressed = -1
	mark = Vector3.INF
	cursor_delta = Vector2.ZERO
	panel_click = false


func clear_all() -> void:
	clear_impulses()
	move = 0.0
	turn = 0.0
	strafe = 0.0
	panel = false
	aim_target = Vector3.INF
	free_look = false
	fire_left = false
	fire_right = false
	alt_left = false
	alt_right = false
	melee_held = false
	jets = false
	sprint = false
	shield = false
	vent = false


## A cockpit panel control does what its hotkey does: sets the field the
## hotkey sets. False for an action no panel control mirrors.
func press(action: StringName) -> bool:
	match action:
		&"overdrive":
			overdrive_pressed = true
		&"repair":
			repair_pressed = true
		&"wipe":
			wipe_pressed = true
		&"wiper_mode":
			wiper_mode_pressed = true
		&"washer":
			washer_pressed = true
		&"defrost":
			defrost_pressed = true
		&"vent":
			vent = true
		&"support_1", &"support_2", &"support_3", &"support_4":
			support_pressed = int(String(action).right(1)) - 1
		_:
			var i: int = PlayerInput.PRESET_ACTIONS.find(action)
			if i < 0:
				return false
			preset_pressed = i
	return true
