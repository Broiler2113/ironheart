class_name PanelControl
extends Node3D
## One physical cockpit control (spec v2 7.3): a button, a guarded flip
## switch or a lever, mirroring an InputMap action. Clicked in panel mode it
## does what its hotkey does (MechInput.press); a lever latches its action
## on until it is pulled back. A hit on the cockpit can break it: then it
## only sparks, and the hotkey still works.

enum Kind { BUTTON, SWITCH, LEVER, DIAL }

const MOVE_TIME: float = 0.12
## Where the moving part sits on the base, and the lever's axle.
const PART_Y: float = 0.03
const LEVER_Y: float = 0.16
## A dial's first setting points left of ahead, each click turns it on by so much.
const DIAL_FROM: float = 0.9
const DIAL_CLICK: float = -0.6

var action: StringName = &""
var title: String = ""
var kind: int = Kind.BUTTON
## Levers: latched on.
var on: bool = false
var broken: bool = false

var _part: Node3D = null
var _mat: BaseMaterial3D = null
var _label: Label3D = null


## Built from the cockpit kit's parts: a base whose inset lights in `color`,
## a dial for a button, a morse key under a guard bail for a switch, a feed
## handle for a lever; a DIAL is a knob that points at its setting (`point`).
func build(p_action: StringName, p_title: String, p_kind: int, color: Color) -> void:
	action = p_action
	title = p_title
	kind = p_kind
	name = String(p_action).to_pascal_case()
	var base: Node3D = ContentRegistry.instantiate_piece("cockpit.part.control_base")
	add_child(base)
	_mat = MeshUtil.retint(base, "MI_Decal_Red", color, color, 1.5)
	_part = MeshUtil.pivot("Part", self, Vector3(0.0, PART_Y, 0.0))
	match kind:
		Kind.BUTTON:
			_part.add_child(ContentRegistry.instantiate_piece("cockpit.part.button"))
		Kind.SWITCH:
			var guard: Node3D = ContentRegistry.instantiate_piece("cockpit.part.guard")
			guard.position.y = PART_Y
			add_child(guard)
			_part.add_child(ContentRegistry.instantiate_piece("cockpit.part.switch"))
			_part.rotation.x = 0.5
		Kind.DIAL:
			var plate: Node3D = ContentRegistry.instantiate_piece("cockpit.part.dial_plate")
			plate.position.y = PART_Y
			add_child(plate)
			_part.add_child(ContentRegistry.instantiate_piece("cockpit.part.dial"))
			_part.rotation.y = DIAL_FROM
		Kind.LEVER:
			_part.position.y = LEVER_Y
			_part.add_child(ContentRegistry.instantiate_piece("cockpit.part.lever"))
			_part.rotation.x = 0.6
	_label = Label3D.new()
	_label.text = "%s\n%s" % [title, Bindings.key(action)]
	_label.font_size = 18
	_label.pixel_size = 0.0012
	_label.modulate = Color(0.85, 0.9, 0.85)
	_label.rotation.x = -PI * 0.5
	_label.position = Vector3(0.0, 0.035, 0.15)
	add_child(_label)


## Clicked in panel mode. False when broken (it sparks; use the hotkey).
func activate() -> bool:
	if broken:
		VfxManager.spawn(&"cockpit_sparks", global_position, Vector3.UP, 1.0, (GameState.mech as Mech).velocity if GameState.mech else Vector3.ZERO)
		return false
	if kind == Kind.DIAL:  # the cockpit turns those and hears them, by hand or by key
		return true
	AudioManager.play(&"ui_click")
	var tw: Tween = create_tween()
	match kind:
		Kind.BUTTON:
			tw.tween_property(_part, ^"position:y", PART_Y - 0.03, MOVE_TIME * 0.5)
			tw.tween_property(_part, ^"position:y", PART_Y, MOVE_TIME * 0.5)
		Kind.SWITCH:
			tw.tween_property(_part, ^"rotation:x", -0.5, MOVE_TIME)
			tw.tween_property(_part, ^"rotation:x", 0.5, MOVE_TIME)
		Kind.LEVER:
			on = not on
			tw.tween_property(_part, ^"rotation:x", -0.6 if on else 0.6, MOVE_TIME)
	return true


## The knob turns to setting `i`.
func point(i: int) -> void:
	if not broken:
		_part.rotation.y = lerpf(_part.rotation.y, DIAL_FROM + DIAL_CLICK * i, 0.3)


## A hit breaks it: bent, dark, a lever drops its latch.
func break_off() -> void:
	broken = true
	on = false
	_part.rotation = Vector3(0.4, 0.0, 0.7)
	if _mat != null:
		_mat.emission_energy_multiplier = 0.0
		_mat.albedo_color = _mat.albedo_color.darkened(0.6)
	_label.modulate = Color(1.0, 0.3, 0.2)
