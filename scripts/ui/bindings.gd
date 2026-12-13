class_name Bindings
extends RefCounted
## Display names for the current InputMap bindings (HUD prompts, the
## settings remap rows).

const MOUSE_NAMES: Dictionary = {
	MOUSE_BUTTON_LEFT: "LMB", MOUSE_BUTTON_RIGHT: "RMB", MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_WHEEL_UP: "Wheel Up", MOUSE_BUTTON_WHEEL_DOWN: "Wheel Down",
	MOUSE_BUTTON_XBUTTON1: "Mouse 4", MOUSE_BUTTON_XBUTTON2: "Mouse 5",
}


static func event_text(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var k: InputEventKey = ev as InputEventKey
		return OS.get_keycode_string(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode)
	if ev is InputEventMouseButton:
		var b: int = (ev as InputEventMouseButton).button_index
		return MOUSE_NAMES.get(b, "Mouse %d" % b) as String
	if ev is InputEventJoypadButton:
		return "Pad %d" % (ev as InputEventJoypadButton).button_index
	if ev is InputEventJoypadMotion:
		var m: InputEventJoypadMotion = ev as InputEventJoypadMotion
		return "Axis %d%s" % [m.axis, "+" if m.axis_value > 0.0 else "-"]
	return "?"


## Every binding of `action`, joined ("F / Pad 2").
static func text(action: StringName) -> String:
	var names: PackedStringArray = []
	for ev: InputEvent in InputMap.action_get_events(action):
		names.append(event_text(ev))
	return " / ".join(names) if not names.is_empty() else "-"


## The keyboard or mouse binding of `action` for a prompt ("F").
static func key(action: StringName) -> String:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey or ev is InputEventMouseButton:
			return event_text(ev)
	var all: Array[InputEvent] = InputMap.action_get_events(action)
	return event_text(all[0]) if not all.is_empty() else "?"
