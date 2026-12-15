extends Control
## Main menu: a new run (set up on the New Run screen) or the saved one
## (both open the hangar), the pilot record, a quick fight outside any run,
## roaming the large streamed city, settings, quit. It reads the meta save
## once per session.
## Back from a mission of a run still going, it opens the hangar. `-- --start` on the command line goes straight to the fight
## (smoke-testing exported builds, which cannot be given a scene path).

const ARENA: String = "res://scenes/arena/arena.tscn"
const FREE_ROAM: String = "res://scenes/world/stream_world.tscn"
const UI_THEME: String = "res://data/art/ui_theme.tres"
const BANNER_FONT: String = "res://assets/ui/fonts/BarlowCondensed-ExtraBold.ttf"
const MONO_FONT: String = "res://assets/ui/fonts/ShareTechMono-Regular.ttf"

var _settings: SettingsMenu = null
var _hangar: Hangar = null
var _meta: MetaMenu = null
var _credits: CreditsMenu = null
var _start: Button = null


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--start"):
		get_tree().change_scene_to_file.call_deferred(ARENA)
		return
	if ResourceLoader.exists(UI_THEME):
		theme = load(UI_THEME) as Theme
	if not MetaState.loaded:
		MetaState.loaded = true
		SaveManager.load_meta()
		MetaState.refresh()
	var pal: ArtPalette = ArtPalette.get_palette()
	var bg := ColorRect.new()
	bg.color = pal.ui_near_black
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
	title.add_theme_font_size_override(&"font_size", 92)
	title.add_theme_color_override(&"font_color", pal.ui_amber)
	if ResourceLoader.exists(BANNER_FONT):
		title.add_theme_font_override(&"font", load(BANNER_FONT) as Font)
	box.add_child(title)
	var sub := Label.new()
	sub.text = "30 M OF STEEL AGAINST 60 M OF %s" % GameInfo.MONSTER_NAME
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override(&"font_size", 18)
	sub.add_theme_color_override(&"font_color", pal.ui_green)
	if ResourceLoader.exists(MONO_FONT):
		sub.add_theme_font_override(&"font", load(MONO_FONT) as Font)
	box.add_child(sub)
	box.add_child(Control.new())
	_start = _button(box, "New run", func() -> void: _meta.open_new_run())
	var cont := _button(box, "Continue", func() -> void:
		if SaveManager.load_run():
			_hangar.open())
	cont.disabled = not SaveManager.has_run()
	_button(box, "Quick fight", func() -> void:
		RunState.active = false
		_start_fight(ARENA))
	_button(box, "Free roam (5 km city)", _start_fight.bind(FREE_ROAM))
	_button(box, "Pilot", func() -> void: _meta.open_record())
	_button(box, "Settings", func() -> void: _settings.open())
	_button(box, "Credits", func() -> void: _credits.open())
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
	_meta = MetaMenu.new()
	_meta.visible = false
	_meta.closed.connect(_start.grab_focus)
	_meta.start.connect(func(chassis: StringName, perks: Array[StringName], heat: int, paint: StringName) -> void:
		RunState.new_run(int(Time.get_unix_time_from_system() * 1000.0), chassis, perks, heat, paint)
		SaveManager.save_run()
		_meta.visible = false
		_hangar.open())
	add_child(_meta)
	_credits = CreditsMenu.new()
	_credits.visible = false
	_credits.closed.connect(_start.grab_focus)
	add_child(_credits)
	_start.grab_focus.call_deferred()
	if RunState.active:
		_hangar.open.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause") and (_settings.visible or _hangar.visible or _meta.visible or _credits.visible):
		if _settings.visible:
			_settings.close()
		elif _credits.visible:
			_credits.close()
		elif _meta.visible:
			_meta.close()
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


## Capture tool hook: "map", "hangar", "shop", "repair", "supports" or
## "briefing" opens a new run's hangar on that tab (the map a few nodes in,
## with "node:<type>" the next node of that RunMap.Type pending; the repair
## tab with a damaged mech; "briefing,scouted" with Scout Intel bought).
## "newrun" and "pilot" open those screens for a level 7 pilot.
func debug_capture_setup(setup: String) -> void:
	if setup.begins_with("newrun") or setup.begins_with("pilot"):
		MetaState.pilot_xp = 3000
		MetaState.heat_won = 2
		MetaState.refresh()
		if setup.begins_with("pilot"):
			_meta.open_record()
		else:
			_meta.open_new_run()
		return
	var tab: int = ["map", "hangar", "shop", "repair", "supports", "briefing"].find(setup.split(",")[0])
	if tab < 0:
		return
	RunState.new_run(7)
	RunState.money = 2000
	for k: int in 4 if tab == 0 else 0:
		RunState.choose(RunState.choices()[k % RunState.choices().size()])
		RunState.clear_node()
	var want: String = DebugOverlay.setup_value("node")
	for i: int in RunState.map.nodes.size():
		if want != "" and RunState.map.nodes[i].type == want.to_int() and not RunState.pending:
			RunState.map.nodes[RunState.path.back()].next = PackedInt32Array([i])
			RunState.choose(i)
	if tab == 5:
		RunState.choose(RunState.choices()[0])
	RunState.scouted = setup.contains("scouted")
	if tab == 3:
		var integrity := MechIntegrity.new(load(Mech.STATS_PATH) as MechStats, 3)
		integrity.apply(&"torso", 700.0, DamageInfo.Type.KINETIC)
		integrity.apply(&"left_arm", 450.0, DamageInfo.Type.ACID)
		RunState.mech = integrity.to_dict()
	_hangar.open()
	_hangar.show_tab(tab)
