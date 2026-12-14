class_name MechInput
extends RefCounted
## Command state for one physics frame. Filled by PlayerInput or BotPilot,
## consumed by Mech. "pressed" fields are one-frame impulses.

var move: float = 0.0  ## -1..1, forward positive
var turn: float = 0.0  ## -1..1, right positive
var aim_delta: Vector2 = Vector2.ZERO  ## radians: x = yaw (left +), y = pitch (up +)
var aim_target: Vector3 = Vector3.INF  ## if finite, aim straight at this world point
var free_look: bool = false
var look_delta: Vector2 = Vector2.ZERO  ## head free-look delta, radians
var fire_primary: bool = false
var fire_missiles: bool = false
var fire_heavy: bool = false
var melee_held: bool = false
var melee_pressed: bool = false
var bunker_pressed: bool = false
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
var wipe_pressed: bool = false


func clear_impulses() -> void:
	aim_delta = Vector2.ZERO
	look_delta = Vector2.ZERO
	melee_pressed = false
	bunker_pressed = false
	boost_pressed = false
	slide_pressed = false
	preset_pressed = -1
	fine_pressed = -1
	cycle_target = 0
	repair_pressed = false
	wipe_pressed = false


func clear_all() -> void:
	clear_impulses()
	move = 0.0
	turn = 0.0
	aim_target = Vector3.INF
	free_look = false
	fire_primary = false
	fire_missiles = false
	fire_heavy = false
	melee_held = false
	jets = false
	sprint = false
	shield = false
	vent = false
