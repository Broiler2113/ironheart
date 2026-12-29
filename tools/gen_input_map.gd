extends SceneTree
## Regenerates the [input] section of project.godot from DEFAULTS (actions
## not listed are removed; the engine's ui_* actions are left alone).
## Run: godot --headless --path . --script res://tools/gen_input_map.gd
## Event specs: "key:<name>" (physical key), "mouse:<button index>",
## "joy:<JoyButton index>", "axis:<JoyAxis index>:<-1|1>".

const DEADZONE: float = 0.25
## Spec v2 section 6. Pad chords and tap/hold splits live in PlayerInput:
## LB + RB raises the shield, LB + D-pad picks a power preset, a tap of the
## right stick click cycles the target part (a hold free-looks).
const DEFAULTS: Dictionary = {
	"move_forward": ["key:W", "axis:1:-1"],
	"move_back": ["key:S", "axis:1:1"],
	"strafe_left": ["key:A", "axis:0:-1"],
	"strafe_right": ["key:D", "axis:0:1"],
	"aim_left": ["axis:2:-1"],
	"aim_right": ["axis:2:1"],
	"aim_up": ["axis:3:-1"],
	"aim_down": ["axis:3:1"],
	"free_look": ["key:Alt", "joy:8"],
	"fire_left": ["mouse:1", "axis:4:1"],
	"fire_right": ["mouse:2", "axis:5:1"],
	"alt_fire_left": ["mouse:8", "joy:9"],
	"alt_fire_right": ["mouse:9", "joy:10"],
	"fire_shoulder": ["key:E", "joy:3"],
	"sprint": ["key:Shift", "joy:7"],
	"boost": ["key:Space", "joy:0"],
	"slide": ["key:C", "joy:1"],
	"shield": ["key:Q"],
	"melee": ["key:F", "joy:2"],
	"vent": ["key:R"],
	"overdrive": ["key:V", "joy:11"],
	"support_1": ["key:Z", "joy:13"],
	"support_2": ["key:X", "joy:14"],
	"support_3": ["key:G", "joy:12"],
	"support_4": ["key:T"],
	"preset_weapons": ["key:1"],
	"preset_shield": ["key:2"],
	"preset_mobility": ["key:3"],
	"preset_balanced": ["key:4"],
	"cycle_target": ["key:Tab", "mouse:5"],
	"cycle_target_prev": ["mouse:4"],
	"panel_mode": ["key:Ctrl", "joy:4"],
	"repair": ["key:H"],
	"wiper_mode": ["key:N"],
	"wipe": ["key:Shift+N"],
	"washer": ["key:B"],
	"defrost": ["key:M"],
	"pause": ["key:Escape", "joy:6"],
	"skip_intro": ["key:Enter", "joy:0"],
	"debug_cycle_left": ["key:F1"],
	"debug_cycle_right": ["key:F2"],
	"debug_overlay": ["key:F3"],
	"debug_teleport": ["key:F4"],
	"debug_heal": ["key:F5"],
	"debug_kill_part": ["key:F6"],
	"debug_next_phase": ["key:F7"],
	"debug_debris_storm": ["key:F8"],
	"debug_god_mode": ["key:F9"],
	"debug_pause": ["key:F10"],
	"debug_step": ["key:F11"],
	"debug_hitboxes": ["key:F12"],
}


func _init() -> void:
	for prop: Dictionary in ProjectSettings.get_property_list():  # drop actions no longer in DEFAULTS
		var key: String = prop["name"]
		if key.begins_with("input/") and not key.begins_with("input/ui_") and not DEFAULTS.has(key.trim_prefix("input/")):
			ProjectSettings.set_setting(key, null)
	for action: String in DEFAULTS:
		var events: Array[InputEvent] = []
		for spec: String in DEFAULTS[action]:
			var ev: InputEvent = make_event(spec)
			ev.device = -1  # all devices, as the editor's input map does
			events.append(ev)
		ProjectSettings.set_setting("input/" + action, {"deadzone": DEADZONE, "events": events})
	var err: Error = ProjectSettings.save()
	print("input map written: ", DEFAULTS.size(), " actions, err=", err)
	quit(0 if err == OK else 1)


static func make_event(spec: String) -> InputEvent:
	var p: PackedStringArray = spec.split(":")
	match p[0]:
		"key":
			var k := InputEventKey.new()
			var code: int = OS.find_keycode_from_string(p[1])
			k.physical_keycode = (code & KEY_CODE_MASK) as Key
			k.shift_pressed = code & KEY_MASK_SHIFT != 0
			return k
		"mouse":
			var m := InputEventMouseButton.new()
			m.button_index = int(p[1]) as MouseButton
			return m
		"joy":
			var j := InputEventJoypadButton.new()
			j.button_index = int(p[1]) as JoyButton
			return j
		_:
			var a := InputEventJoypadMotion.new()
			a.axis = int(p[1]) as JoyAxis
			a.axis_value = float(p[2])
			return a
