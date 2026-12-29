class_name SettingsMenu
extends Control
## Settings screen for the main and pause menus (spec 5): quality,
## resolution / fullscreen, difficulty, sensitivity, invert Y, FOV, head-bob,
## shake, weather, gore, volumes, and key remapping (click a binding, press
## the new key, mouse button or pad button; the other device's binding is
## kept). Changes apply at once; Back saves them.

signal closed

const REMAP_ACTIONS: Array[StringName] = [
	&"move_forward", &"move_back", &"strafe_left", &"strafe_right", &"fire_left", &"fire_right",
	&"alt_fire_left", &"alt_fire_right", &"fire_shoulder", &"sprint", &"boost", &"slide", &"shield",
	&"melee", &"vent", &"overdrive", &"support_1", &"support_2", &"support_3", &"support_4", &"cycle_target",
	&"panel_mode", &"repair", &"wiper_mode", &"wipe", &"washer", &"defrost", &"peek", &"free_look", &"preset_weapons", &"preset_shield",
	&"preset_mobility", &"preset_balanced", &"pause",
]

var _grid: GridContainer = null
var _back: Button = null
var _remap: Dictionary = {}  ## action -> Button
var _capture: StringName = &""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.04, 0.92)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 80.0
	box.offset_right = -80.0
	box.offset_top = 40.0
	box.offset_bottom = -40.0
	add_child(box)
	var title := Label.new()
	title.text = "SETTINGS"
	title.add_theme_font_size_override(&"font_size", 36)
	box.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override(&"h_separation", 30)
	scroll.add_child(_grid)
	var bar := HBoxContainer.new()
	box.add_child(bar)
	var reset := Button.new()
	reset.text = "Reset controls"
	reset.pressed.connect(func() -> void:
		Settings.reset_input()
		_refresh_remap())
	bar.add_child(reset)
	_back = Button.new()
	_back.text = "Back"
	_back.custom_minimum_size = Vector2(160.0, 0.0)
	_back.pressed.connect(close)
	bar.add_child(_back)
	_build_rows()


func open() -> void:
	visible = true
	_refresh_remap()
	_back.grab_focus.call_deferred()


func close() -> void:
	_capture = &""
	Settings.save_settings()
	visible = false
	AudioManager.play(&"ui_click")
	closed.emit()


func _build_rows() -> void:
	_header("VIDEO")
	_option("Quality", ["Low", "Medium", "High", "Ultra"], Settings.quality, func(i: int) -> void: Settings.quality = i)
	var res: Array[String] = []
	for r: Vector2i in Settings.RESOLUTIONS:
		res.append("%d x %d" % [r.x, r.y])
	_option("Resolution", res, maxi(Settings.RESOLUTIONS.find(Settings.resolution), 0),
		func(i: int) -> void: Settings.resolution = Settings.RESOLUTIONS[i])
	_check("Fullscreen", Settings.fullscreen, func(on: bool) -> void: Settings.fullscreen = on)
	_check("Performance governor", Settings.governor, func(on: bool) -> void: Settings.governor = on)
	_option("Target frame rate", ["30", "45", "60"], maxi(Settings.TARGET_FPS.find(Settings.target_fps), 0),
		func(i: int) -> void: Settings.target_fps = Settings.TARGET_FPS[i])
	_slider("Field of view (horizontal)", 60.0, 120.0, 1.0, Settings.fov, func(v: float) -> void: Settings.fov = v)
	_check("Motion blur", Settings.motion_blur, func(on: bool) -> void: Settings.motion_blur = on)
	_check("Pixel filter", Settings.pixelate, func(on: bool) -> void: Settings.pixelate = on)
	_check("Ash and weather", Settings.weather, func(on: bool) -> void: Settings.weather = on)
	_header("GAME")
	_option("Difficulty", ["Easy", "Normal", "Hard"], Settings.difficulty, func(i: int) -> void: Settings.difficulty = i)
	_option("Gore", ["Off", "Reduced", "Full"], Settings.gore, func(i: int) -> void: Settings.gore = i)
	_header("CAMERA AND CONTROLS")
	_slider("Mouse sensitivity", 0.1, 3.0, 0.05, Settings.mouse_sensitivity, func(v: float) -> void: Settings.mouse_sensitivity = v)
	_slider("Stick sensitivity", 0.1, 3.0, 0.05, Settings.stick_sensitivity, func(v: float) -> void: Settings.stick_sensitivity = v)
	# Aim assist bends a shot at most a degree or two toward a target near the
	# reticle when it fires (not homing) and slows aim slightly on a target.
	_option("Aim assist (mouse)", ["Off", "Low", "Medium", "High"], Settings.aim_assist_mouse, func(i: int) -> void: Settings.aim_assist_mouse = i)
	_option("Aim assist (gamepad)", ["Off", "Low", "Medium", "High"], Settings.aim_assist_pad, func(i: int) -> void: Settings.aim_assist_pad = i)
	_check("Invert Y", Settings.invert_y, func(on: bool) -> void: Settings.invert_y = on)
	_check("Hotkeys only (no panel mode)", Settings.hotkeys_only, func(on: bool) -> void: Settings.hotkeys_only = on)
	_check("Assisted glass care", Settings.glass_assist, func(on: bool) -> void: Settings.glass_assist = on)
	_slider("Head bob", 0.0, 1.0, 0.05, Settings.head_bob, func(v: float) -> void: Settings.head_bob = v)
	_slider("Camera shake", 0.0, 1.0, 0.05, Settings.camera_shake, func(v: float) -> void: Settings.camera_shake = v)
	_slider("Flash intensity", 0.0, 1.0, 0.05, Settings.flash_intensity, func(v: float) -> void: Settings.flash_intensity = v)
	_slider("Flicker and glitch", 0.0, 1.0, 0.05, Settings.flicker, func(v: float) -> void: Settings.flicker = v)
	_slider("Haptics", 0.0, 1.0, 0.05, Settings.haptics, func(v: float) -> void: Settings.haptics = v)
	_slider("Concussion audio", 0.0, 1.0, 0.05, Settings.concussion_audio, func(v: float) -> void: Settings.concussion_audio = v)
	_check("Reduced effects preset", Settings.reduced_effects, func(on: bool) -> void: Settings.reduced_effects = on)
	_header("DIEGETIC HUD")
	_option("HUD density", ["Minimal", "Standard", "Full Analysis", "Adaptive"], Settings.hud_density, func(i: int) -> void: Settings.hud_density = i)
	_option("HUD adapts", ["Slowly", "Normal", "Fast"], Settings.hud_adapt_speed, func(i: int) -> void: Settings.hud_adapt_speed = i)
	for w: HudWidgetDef in HudWidgetRegistry.release_widgets():
		if w.min_density > 0 and not w.critical:
			_check("Always show: " + w.display_name, Settings.hud_pins.has(w.id), _pin.bind(w.id))
	_option("HUD palette", ["Amber Phosphor", "Deuteranopia Safe", "Protanopia Safe", "Tritanopia Safe"], Settings.colorblind_palette,
		func(i: int) -> void: Settings.colorblind_palette = i)
	_option("S7 Feed readout", ["Pilot Vitals", "Rear Camera", "Drone Camera"], Settings.s7_feed_mode,
		func(i: int) -> void: Settings.s7_feed_mode = i)
	_slider("HUD brightness", 0.5, 1.6, 0.05, Settings.hud_brightness, func(v: float) -> void: Settings.hud_brightness = v)
	_slider("HUD scale", 0.8, 1.5, 0.05, Settings.hud_scale, func(v: float) -> void: Settings.hud_scale = v)
	_slider("HUD contrast", 0.6, 1.6, 0.05, Settings.hud_contrast, func(v: float) -> void: Settings.hud_contrast = v)
	_slider("HUD outline thickness", 0.5, 2.0, 0.1, Settings.hud_outline, func(v: float) -> void: Settings.hud_outline = v)
	_slider("HUD stabilisation", 0.0, 1.0, 0.05, Settings.hud_stabilisation, func(v: float) -> void: Settings.hud_stabilisation = v)
	_check("Mirror subtitles on glass", Settings.mirror_subtitles_on_glass, func(on: bool) -> void: Settings.mirror_subtitles_on_glass = on)
	_check("Reduced HUD flicker/glitch", Settings.reduced_flicker, func(on: bool) -> void: Settings.reduced_flicker = on)
	_slider("Subtitle size", 0.8, 1.4, 0.05, Settings.subtitle_scale, func(v: float) -> void: Settings.subtitle_scale = v)
	_header("AUDIO")
	_check("Radio voices", Settings.comms_voice, func(on: bool) -> void: Settings.comms_voice = on)
	_option("Radio chatter", ["Low", "Normal", "High"], Settings.chatter, func(i: int) -> void: Settings.chatter = i)
	for bus: String in Settings.VOLUME_BUSES:
		_slider(bus + " volume", 0.0, 1.0, 0.05, float(Settings.volumes.get(bus, 1.0)),
			func(v: float) -> void: Settings.volumes[bus] = v)
	_header("KEY BINDINGS")
	for action: StringName in REMAP_ACTIONS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(260.0, 0.0)
		b.pressed.connect(func() -> void:
			_capture = action
			b.text = "press a key or button...")
		_row(String(action).capitalize(), b)
		_remap[action] = b


func _refresh_remap() -> void:
	for action: StringName in _remap:
		(_remap[action] as Button).text = Bindings.text(action)


## While waiting for a binding, the next key, mouse or pad button press
## replaces the action's binding on that device.
func _input(event: InputEvent) -> void:
	if _capture == &"" or not visible or not event.is_pressed() or event.is_echo():
		return
	var ev: InputEvent = null
	if event is InputEventKey:
		var k := InputEventKey.new()
		k.physical_keycode = (event as InputEventKey).physical_keycode
		ev = k
	elif event is InputEventMouseButton:
		var m := InputEventMouseButton.new()
		m.button_index = (event as InputEventMouseButton).button_index
		ev = m
	elif event is InputEventJoypadButton:
		var j := InputEventJoypadButton.new()
		j.button_index = (event as InputEventJoypadButton).button_index
		ev = j
	if ev == null:
		return
	ev.device = -1
	var pad: bool = ev is InputEventJoypadButton
	var events: Array[InputEvent] = [ev]
	for old: InputEvent in InputMap.action_get_events(_capture):
		if (old is InputEventJoypadButton or old is InputEventJoypadMotion) != pad:
			events.append(old)
	Settings.set_action_events(_capture, events)
	_capture = &""
	_refresh_remap()
	get_viewport().set_input_as_handled()


func _header(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", 22)
	l.add_theme_color_override(&"font_color", Color(0.55, 1.0, 0.75))
	_grid.add_child(l)
	_grid.add_child(Control.new())


func _row(label: String, control: Control) -> void:
	var l := Label.new()
	l.text = label
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_child(l)
	_grid.add_child(control)


func _option(label: String, items: Array, value: int, set_value: Callable) -> void:
	var o := OptionButton.new()
	for it: Variant in items:
		o.add_item(str(it))
	o.selected = value
	o.item_selected.connect(func(i: int) -> void:
		set_value.call(i)
		Settings.apply())
	_row(label, o)


func _check(label: String, value: bool, set_value: Callable) -> void:
	var c := CheckBox.new()
	c.button_pressed = value
	c.toggled.connect(func(on: bool) -> void:
		set_value.call(on)
		Settings.apply())
	_row(label, c)


func _slider(label: String, lo: float, hi: float, step: float, value: float, set_value: Callable) -> void:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(260.0, 24.0)
	s.value_changed.connect(func(v: float) -> void:
		set_value.call(v)
		Settings.apply())
	_row(label, s)


func _pin(on: bool, id: StringName) -> void:
	Settings.hud_pins.erase(id)
	if on:
		Settings.hud_pins.append(id)
