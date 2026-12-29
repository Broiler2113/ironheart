extends GutTest
## The InputMap matches spec v2 section 6, and PlayerInput turns it (and the
## pad chords) into MechInput.

const KBM_AND_PAD: Array[String] = [
	"move_forward", "move_back", "strafe_left", "strafe_right", "free_look", "fire_left", "fire_right",
	"alt_fire_left", "alt_fire_right", "fire_shoulder", "sprint", "boost", "slide", "melee", "overdrive",
	"support_1", "support_2", "support_3", "panel_mode", "pause", "skip_intro",
]
const PAD_ONLY: Array[String] = ["aim_left", "aim_right", "aim_up", "aim_down"]
## On the pad these are chords or tap/hold splits handled by PlayerInput.
const KBM_ONLY: Array[String] = [
	"shield", "vent", "preset_weapons", "preset_shield", "preset_mobility", "preset_balanced",
	"support_4", "cycle_target", "cycle_target_prev", "repair", "wipe", "wiper_mode", "washer", "defrost", "peek", "debug_cycle_left", "debug_cycle_right", "debug_overlay",
	"debug_teleport", "debug_heal", "debug_kill_part",
	"debug_next_phase", "debug_debris_storm", "debug_god_mode", "debug_pause", "debug_step",
]


func before_each() -> void:
	# A saved player's key rebinding must not change the spec-default test.
	Settings.reset_input()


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
	var keys: Dictionary = {"move_forward": KEY_W, "strafe_left": KEY_A, "free_look": KEY_ALT, "fire_shoulder": KEY_E,
		"sprint": KEY_SHIFT, "boost": KEY_SPACE, "slide": KEY_C, "shield": KEY_Q, "melee": KEY_F, "vent": KEY_R,
		"overdrive": KEY_V, "support_1": KEY_Z, "support_2": KEY_X, "support_3": KEY_G, "support_4": KEY_T, "preset_weapons": KEY_1,
		"preset_balanced": KEY_4, "cycle_target": KEY_TAB, "panel_mode": KEY_CTRL, "pause": KEY_ESCAPE,
		"debug_overlay": KEY_F3}
	for a: String in keys:
		var found: bool = false
		for ev: InputEvent in InputMap.action_get_events(a):
			var key := ev as InputEventKey
			if key and key.physical_keycode == keys[a]:
				found = true
		assert_true(found, a)
	var buttons: Dictionary = {"fire_left": MOUSE_BUTTON_LEFT, "fire_right": MOUSE_BUTTON_RIGHT,
		"alt_fire_left": MOUSE_BUTTON_XBUTTON1, "alt_fire_right": MOUSE_BUTTON_XBUTTON2}
	for a: String in buttons:
		var found: bool = false
		for ev: InputEvent in InputMap.action_get_events(a):
			var mb := ev as InputEventMouseButton
			if mb and mb.button_index == buttons[a]:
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
	Input.action_press(&"sprint")
	Input.action_press(&"slide")
	p.poll(1.0 / 60.0)
	assert_eq(p.target.move, 1.0)
	assert_true(p.target.shield)
	assert_true(p.target.sprint)
	assert_true(p.target.slide_pressed)
	await get_tree().process_frame  # "just pressed" lasts the whole frame
	for a: StringName in [&"move_forward", &"shield", &"sprint", &"slide"]:
		Input.action_release(a)
	p.poll(1.0 / 60.0)
	assert_eq(p.target.move, 0.0)
	assert_false(p.target.shield or p.target.sprint or p.target.slide_pressed)


func test_boost_tap_dashes_and_hold_fires_jets() -> void:
	var p := PlayerInput.new()
	p.stats = load("res://data/mech/mech_stats.tres") as MechStats
	p.target = MechInput.new()
	add_child_autofree(p)
	Input.action_press(&"boost")
	p.poll(1.0 / 60.0)
	assert_false(p.target.boost_pressed or p.target.jets, "nothing yet while the button is down")
	await get_tree().process_frame
	Input.action_release(&"boost")
	p.poll(1.0 / 60.0)
	assert_true(p.target.boost_pressed, "a tap dashes as it is released")
	assert_false(p.target.jets)
	await get_tree().process_frame
	Input.action_press(&"boost")
	p.poll(1.0 / 60.0)
	await get_tree().process_frame
	p.poll(PlayerInput.TAP_TIME)
	assert_true(p.target.jets, "a hold fires the jets")
	assert_false(p.target.boost_pressed)
	await get_tree().process_frame
	Input.action_release(&"boost")
	p.poll(1.0 / 60.0)
	assert_false(p.target.jets or p.target.boost_pressed, "letting go of a hold does not dash")


func _pad(p: PlayerInput, button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = pressed
	p._unhandled_input(ev)


func test_pad_chords() -> void:
	var p := PlayerInput.new()
	p.stats = load("res://data/mech/mech_stats.tres") as MechStats
	p.target = MechInput.new()
	add_child_autofree(p)
	_pad(p, JOY_BUTTON_LEFT_SHOULDER, true)
	p.poll(1.0 / 60.0)
	assert_false(p.target.shield or p.target.alt_left_pressed, "LB alone does nothing until released")
	_pad(p, JOY_BUTTON_RIGHT_SHOULDER, true)
	p.poll(1.0 / 60.0)
	assert_true(p.target.shield, "LB + RB raises the shield")
	_pad(p, JOY_BUTTON_RIGHT_SHOULDER, false)
	_pad(p, JOY_BUTTON_LEFT_SHOULDER, false)
	p.poll(1.0 / 60.0)
	assert_false(p.target.shield or p.target.alt_left_pressed, "a chord fires no alt-fire")
	_pad(p, JOY_BUTTON_LEFT_SHOULDER, true)
	_pad(p, JOY_BUTTON_LEFT_SHOULDER, false)
	p.poll(1.0 / 60.0)
	assert_true(p.target.alt_left_pressed, "a tap of LB is the left alt-fire")
	_pad(p, JOY_BUTTON_LEFT_SHOULDER, true)
	Input.action_press(&"support_3")
	p.poll(1.0 / 60.0)
	Input.action_release(&"support_3")
	assert_eq(p.target.preset_pressed, PowerSystem.Preset.MOBILITY, "LB + D-pad down picks the mobility preset")
	_pad(p, JOY_BUTTON_LEFT_SHOULDER, false)
	p.poll(1.0 / 60.0)
	assert_false(p.target.alt_left_pressed, "the preset chord fires no alt-fire")


func test_weapon_buttons() -> void:
	var p := PlayerInput.new()
	p.stats = load("res://data/mech/mech_stats.tres") as MechStats
	p.target = MechInput.new()
	add_child_autofree(p)
	for a: StringName in [&"fire_left", &"fire_right", &"alt_fire_right", &"fire_shoulder", &"overdrive"]:
		Input.action_press(a)
	p.poll(1.0 / 60.0)
	assert_true(p.target.fire_left and p.target.fire_right, "both arms fire")
	assert_true(p.target.alt_right and p.target.alt_right_pressed, "the right alt-fire is held and pressed")
	assert_false(p.target.alt_left or p.target.alt_left_pressed)
	assert_true(p.target.shoulder_pressed, "E fires the shoulder weapons on the press")
	assert_true(p.target.overdrive_pressed, "V is overdrive")
	await get_tree().process_frame
	p.poll(1.0 / 60.0)
	assert_false(p.target.alt_right_pressed or p.target.shoulder_pressed or p.target.overdrive_pressed, "presses last one frame")
	assert_true(p.target.alt_right, "the alt is still held (zoom)")
	for a: StringName in [&"fire_left", &"fire_right", &"alt_fire_right", &"fire_shoulder", &"overdrive"]:
		Input.action_release(a)
	p.poll(1.0 / 60.0)
	assert_false(p.target.fire_left or p.target.fire_right or p.target.alt_right)


func test_pad_y_taps_the_shoulders_and_holds_to_vent() -> void:
	var p := PlayerInput.new()
	p.stats = load("res://data/mech/mech_stats.tres") as MechStats
	p.target = MechInput.new()
	add_child_autofree(p)
	_pad(p, JOY_BUTTON_Y, true)
	Input.action_press(&"fire_shoulder")
	p.poll(1.0 / 60.0)
	assert_false(p.target.shoulder_pressed or p.target.vent, "nothing while Y goes down")
	await get_tree().process_frame
	Input.action_release(&"fire_shoulder")
	p.poll(1.0 / 60.0)
	assert_true(p.target.shoulder_pressed, "a tap of Y fires the shoulder weapons")
	assert_false(p.target.vent)
	await get_tree().process_frame
	_pad(p, JOY_BUTTON_Y, true)
	Input.action_press(&"fire_shoulder")
	p.poll(1.0 / 60.0)
	await get_tree().process_frame
	p.poll(PlayerInput.TAP_TIME)
	assert_true(p.target.vent, "holding Y vents")
	assert_false(p.target.shoulder_pressed)
	await get_tree().process_frame
	Input.action_release(&"fire_shoulder")
	p.poll(1.0 / 60.0)
	assert_false(p.target.vent or p.target.shoulder_pressed, "letting go of a hold fires nothing")
