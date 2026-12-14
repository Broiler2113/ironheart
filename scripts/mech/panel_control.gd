class_name PanelControl
extends Node3D
## One physical cockpit control (spec v2 7.3): a button, a guarded flip
## switch or a lever, mirroring an InputMap action. Clicked in panel mode it
## does what its hotkey does (MechInput.press); a lever latches its action
## on until it is pulled back. A hit on the cockpit can break it: then it
## only sparks, and the hotkey still works.

enum Kind { BUTTON, SWITCH, LEVER }

const MOVE_TIME: float = 0.12
const BASE := Color(0.1, 0.1, 0.11)

var action: StringName = &""
var title: String = ""
var kind: int = Kind.BUTTON
## Levers: latched on.
var on: bool = false
var broken: bool = false

var _part: Node3D = null
var _mat: StandardMaterial3D = null
var _label: Label3D = null


func build(p_action: StringName, p_title: String, p_kind: int, color: Color) -> void:
	action = p_action
	title = p_title
	kind = p_kind
	name = String(p_action).to_pascal_case()
	MeshUtil.box(Vector3(0.18, 0.03, 0.18), MeshUtil.mat(BASE, 0.7, 0.5), self)
	_mat = MeshUtil.mat(color, 0.4, 0.0, color, 1.5)
	_part = MeshUtil.pivot("Part", self, Vector3(0.0, 0.015, 0.0))
	match kind:
		Kind.BUTTON:
			MeshUtil.box(Vector3(0.11, 0.05, 0.11), _mat, _part, Vector3(0.0, 0.025, 0.0))
		Kind.SWITCH:
			# Guard frame around a toggle.
			var guard := MeshUtil.mat(Color(0.75, 0.6, 0.1), 0.5, 0.3)
			for side: float in [-0.07, 0.07]:
				MeshUtil.box(Vector3(0.015, 0.09, 0.14), guard, self, Vector3(side, 0.06, 0.0))
			MeshUtil.box(Vector3(0.03, 0.1, 0.03), _mat, _part, Vector3(0.0, 0.05, 0.0))
			_part.rotation.x = 0.5
		Kind.LEVER:
			MeshUtil.box(Vector3(0.035, 0.24, 0.035), MeshUtil.mat(Color(0.5, 0.5, 0.52), 0.4, 0.8), _part, Vector3(0.0, 0.12, 0.0))
			MeshUtil.box(Vector3(0.08, 0.05, 0.05), _mat, _part, Vector3(0.0, 0.25, 0.0))
			_part.rotation.x = 0.6
	_label = Label3D.new()
	_label.text = "%s\n%s" % [title, Bindings.key(action)]
	_label.font_size = 18
	_label.pixel_size = 0.0012
	_label.modulate = Color(0.85, 0.9, 0.85)
	_label.rotation.x = -PI * 0.5
	_label.position = Vector3(0.0, 0.02, 0.15)
	add_child(_label)


## Clicked in panel mode. False when broken (it sparks; use the hotkey).
func activate() -> bool:
	if broken:
		VfxManager.spawn(&"sparks", global_position, Vector3.UP, 0.3)
		return false
	AudioManager.play(&"ui_click")
	var tw: Tween = create_tween()
	match kind:
		Kind.BUTTON:
			tw.tween_property(_part, ^"position:y", -0.02, MOVE_TIME * 0.5)
			tw.tween_property(_part, ^"position:y", 0.015, MOVE_TIME * 0.5)
		Kind.SWITCH:
			tw.tween_property(_part, ^"rotation:x", -0.5, MOVE_TIME)
			tw.tween_property(_part, ^"rotation:x", 0.5, MOVE_TIME)
		Kind.LEVER:
			on = not on
			tw.tween_property(_part, ^"rotation:x", -0.6 if on else 0.6, MOVE_TIME)
	return true


## A hit breaks it: bent, dark, a lever drops its latch.
func break_off() -> void:
	broken = true
	on = false
	_part.rotation = Vector3(0.4, 0.0, 0.7)
	_mat.emission_energy_multiplier = 0.0
	_mat.albedo_color = _mat.albedo_color.darkened(0.6)
	_label.modulate = Color(1.0, 0.3, 0.2)
