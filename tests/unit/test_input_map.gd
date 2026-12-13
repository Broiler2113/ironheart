extends GutTest

const KBM_AND_PAD: Array[String] = [
	"move_forward", "move_back", "turn_left", "turn_right", "free_look", "fire_primary",
	"fire_missiles", "fire_heavy", "melee", "bunker", "boost", "shield", "vent", "preset_weapons",
	"preset_shield", "preset_mobility", "preset_balanced", "repair", "wipe", "pause", "skip_intro",
]
const PAD_ONLY: Array[String] = ["aim_left", "aim_right", "aim_up", "aim_down"]
const KBM_ONLY: Array[String] = [
	"cycle_target", "cycle_target_prev", "power_fine", "debug_overlay", "debug_heal",
	"debug_kill_part", "debug_next_phase", "debug_debris_storm", "debug_god_mode", "debug_slowmo",
]


func _kinds(action: String) -> Dictionary:
	var k: Dictionary = {"kbm": false, "pad": false}
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey or ev is InputEventMouseButton:
			k["kbm"] = true
		elif ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
			k["pad"] = true
	return k


func test_every_action_exists_with_bindings() -> void:
	for a: String in KBM_AND_PAD:
		assert_true(InputMap.has_action(a), a)
		var k: Dictionary = _kinds(a)
		assert_true(k["kbm"] and k["pad"], a + " needs keyboard/mouse and gamepad")
	for a: String in PAD_ONLY:
		assert_true(_kinds(a)["pad"], a)
	for a: String in KBM_ONLY:
		assert_true(_kinds(a)["kbm"], a)


func test_spec_default_keys() -> void:
	var expect: Dictionary = {"move_forward": KEY_W, "turn_left": KEY_A, "fire_heavy": KEY_E, "melee": KEY_F, "bunker": KEY_V,
		"boost": KEY_SPACE, "shield": KEY_Q, "vent": KEY_R, "preset_weapons": KEY_1, "pause": KEY_ESCAPE, "debug_overlay": KEY_F3}
	for a: String in expect:
		var found: bool = false
		for ev: InputEvent in InputMap.action_get_events(a):
			var key := ev as InputEventKey
			if key and key.physical_keycode == expect[a]:
				found = true
		assert_true(found, a)


func test_events_match_any_device() -> void:
	for a: String in KBM_AND_PAD:
		for ev: InputEvent in InputMap.action_get_events(a):
			assert_eq(ev.device, -1, a)


func test_input_reaches_mech_input() -> void:
	var p := PlayerInput.new()
	p.stats = load("res://data/mech/mech_stats.tres") as MechStats
	p.target = MechInput.new()
	add_child_autofree(p)
	Input.action_press(&"move_forward")
	Input.action_press(&"shield")
	p.poll(1.0 / 60.0)
	assert_eq(p.target.move, 1.0)
	assert_true(p.target.shield)
	Input.action_release(&"move_forward")
	Input.action_release(&"shield")
	p.poll(1.0 / 60.0)
	assert_eq(p.target.move, 0.0)
	assert_false(p.target.shield)
