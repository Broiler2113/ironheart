extends SceneTree
## Regenerates the [input] section of project.godot from DEFAULTS.
## Run: godot --headless --path . --script res://tools/gen_input_map.gd
## Event specs: "key:<name>" (physical key), "mouse:<button index>",
## "joy:<JoyButton index>", "axis:<JoyAxis index>:<-1|1>".

const DEADZONE: float = 0.25
const DEFAULTS: Dictionary = {
	"move_forward": ["key:W", "axis:1:-1"],
	"move_back": ["key:S", "axis:1:1"],
	"turn_left": ["key:A", "axis:0:-1"],
	"turn_right": ["key:D", "axis:0:1"],
	"aim_left": ["axis:2:-1"],
	"aim_right": ["axis:2:1"],
	"aim_up": ["axis:3:-1"],
	"aim_down": ["axis:3:1"],
	"free_look": ["key:Alt", "joy:8"],
	"fire_primary": ["mouse:1", "axis:5:1"],
	"fire_missiles": ["mouse:2", "axis:4:1"],
	"fire_heavy": ["key:E", "joy:10"],
	"melee": ["key:F", "joy:2"],
	"bunker": ["key:V", "joy:7"],
	"boost": ["key:Space", "joy:0"],
	"shield": ["key:Q", "joy:9"],
	"vent": ["key:R", "joy:3"],
	"preset_weapons": ["key:1", "joy:11"],
	"preset_shield": ["key:2", "joy:12"],
	"preset_mobility": ["key:3", "joy:13"],
	"preset_balanced": ["key:4", "joy:14"],
	"power_fine": ["key:Ctrl"],
	"cycle_target": ["key:Tab", "mouse:5"],
	"cycle_target_prev": ["mouse:4"],
	"repair": ["key:G", "joy:4"],
	"wipe": ["key:C", "joy:1"],
	"pause": ["key:Escape", "joy:6"],
	"skip_intro": ["key:Enter", "joy:0"],
	"debug_overlay": ["key:F3"],
	"debug_heal": ["key:F5"],
	"debug_kill_part": ["key:F6"],
	"debug_next_phase": ["key:F7"],
	"debug_debris_storm": ["key:F8"],
	"debug_god_mode": ["key:F9"],
	"debug_slowmo": ["key:F10"],
}


func _init() -> void:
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
			k.physical_keycode = OS.find_keycode_from_string(p[1])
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
