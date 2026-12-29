extends GutTest
## Spec v2 7.3 / M8: every cockpit panel control mirrors a hotkey and does
## exactly what that hotkey does; a broken control leaves its hotkey
## working; "hotkeys only" turns panel mode off.

var cockpit: Cockpit


func before_each() -> void:
	cockpit = Cockpit.new()
	add_child_autofree(cockpit)
	cockpit.build()


func after_each() -> void:
	Settings.hotkeys_only = false
	for a: StringName in InputMap.get_actions():
		Input.action_release(a)


func _snap(c: MechInput) -> Array:
	return [c.overdrive_pressed, c.repair_pressed, c.wiper_mode_pressed, c.washer_pressed, c.defrost_pressed, c.vent, c.preset_pressed, c.support_pressed]


func _player() -> PlayerInput:
	var p := PlayerInput.new()
	p.stats = load(Mech.STATS_PATH) as MechStats
	p.target = MechInput.new()
	add_child_autofree(p)
	return p


func _hotkey(action: StringName) -> Array:
	var p: PlayerInput = _player()
	# Pressed inside a physics frame, an action only reads "just pressed" from
	# the next one; real presses arrive between frames.
	await get_tree().process_frame
	Input.action_press(action)
	p.poll(1.0 / 60.0)
	Input.action_release(action)
	await get_tree().process_frame  # a press stays "just pressed" for its frame
	return _snap(p.target)


func _click(c: PanelControl) -> Array:
	var input := MechInput.new()
	cockpit.click(c, input)
	cockpit.update_panel(input, null)
	return _snap(input)


func test_every_control_mirrors_a_hotkey() -> void:
	assert_eq(cockpit.controls.size(), Cockpit.PANEL.size())
	for c: PanelControl in cockpit.controls:
		var keyed: bool = InputMap.action_get_events(c.action).any(func(e: InputEvent) -> bool: return e is InputEventKey)
		assert_true(keyed, "%s has a keyboard hotkey" % c.action)
		assert_true(MechInput.new().press(c.action), "%s does something" % c.action)


func test_a_click_does_what_the_hotkey_does() -> void:
	for c: PanelControl in cockpit.controls:
		var want: Array = await _hotkey(c.action)
		assert_ne(want, _snap(MechInput.new()), "%s's hotkey does something" % c.action)
		assert_eq(_click(c), want, "%s on the panel = its hotkey" % c.action)
		if c.on:
			c.activate()  # pull the lever back


func test_lever_latches_until_pulled_back() -> void:
	var vent: PanelControl = cockpit.controls.filter(func(c: PanelControl) -> bool: return c.action == &"vent")[0]
	assert_eq(vent.kind, PanelControl.Kind.LEVER)
	_click(vent)
	var input := MechInput.new()
	cockpit.update_panel(input, null)
	assert_true(input.vent, "still venting next frame")
	assert_eq(_click(vent)[3], false, "pulled back")


func test_broken_control_leaves_the_hotkey() -> void:
	var c: PanelControl = cockpit.controls[0]
	c.break_off()
	assert_eq(_click(c), _snap(MechInput.new()), "a broken control does nothing")
	assert_eq((await _hotkey(c.action))[6], 0, "its hotkey still picks the preset")


func test_panel_mode_moves_the_hand_not_the_guns() -> void:
	var p: PlayerInput = _player()
	Input.action_press(&"panel_mode")
	Input.action_press(&"fire_left")
	p.poll(1.0 / 60.0)
	assert_true(p.target.panel and p.target.panel_click, "LMB clicks in panel mode")
	assert_false(p.target.fire_left, "and does not fire")
	Input.action_release(&"fire_left")
	Settings.hotkeys_only = true
	p.poll(1.0 / 60.0)
	assert_false(p.target.panel, "hotkeys only: no panel mode")
