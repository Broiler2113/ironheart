extends Control
## Main menu: start the fight, the hangar (loadout), roam the large
## streamed city, settings, quit. `-- --start` on the command line goes straight to the fight
## (smoke-testing exported builds, which cannot be given a scene path).

const ARENA: String = "res://scenes/arena/arena.tscn"
const FREE_ROAM: String = "res://scenes/world/stream_world.tscn"

var _settings: SettingsMenu = null
var _hangar: Hangar = null
var _start: Button = null


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--start"):
		get_tree().change_scene_to_file.call_deferred(ARENA)
		return
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override(&"separation", 12)
	add_child(box)
	var title := Label.new()
	title.text = GameInfo.TITLE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override(&"font_size", 84)
	box.add_child(title)
	var sub := Label.new()
	sub.text = "30 m of steel against 60 m of %s" % GameInfo.MONSTER_NAME
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override(&"font_size", 20)
	box.add_child(sub)
	box.add_child(Control.new())
	_start = _button(box, "Start", _start_fight.bind(ARENA))
	_button(box, "Hangar", func() -> void: _hangar.open())
	_button(box, "Free roam (5 km city)", _start_fight.bind(FREE_ROAM))
	_button(box, "Settings", func() -> void: _settings.open())
	_button(box, "Quit", func() -> void: get_tree().quit())
	var version := Label.new()
	version.text = "v" + GameInfo.VERSION
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(version)
	_settings = SettingsMenu.new()
	_settings.visible = false
	_settings.closed.connect(_start.grab_focus)
	add_child(_settings)
	_hangar = Hangar.new()
	_hangar.visible = false
	_hangar.closed.connect(_start.grab_focus)
	_hangar.launch.connect(_start_fight.bind(ARENA))
	add_child(_hangar)
	_start.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause") and (_settings.visible or _hangar.visible):
		if _settings.visible:
			_settings.close()
		else:
			_hangar.close()
		get_viewport().set_input_as_handled()


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(280.0, 48.0)
	b.add_theme_font_size_override(&"font_size", 22)
	b.pressed.connect(func() -> void:
		AudioManager.play(&"ui_click")
		action.call())
	parent.add_child(b)
	return b


## Shows the loading card first: building the fight and its first frame
## freeze the window for a moment.
func _start_fight(scene: String) -> void:
	add_child(LoadingScreen.new())
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file(scene)


## Capture tool hook: "hangar" opens the hangar.
func debug_capture_setup(setup: String) -> void:
	if setup.split(",").has("hangar"):
		_hangar.open()
