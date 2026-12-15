class_name MetaMenu
extends Control
## Meta-progression screens (spec v2 5.7, 17): New Run (chassis, pilot
## perks, Heat level, paint) and the Pilot record (level, XP, runs, every
## unlock and the level that opens it).

signal closed
signal start(chassis: StringName, perks: Array[StringName], heat: int, paint: StringName)

var _title: Label = null
var _body: VBoxContainer = null
var _go: Button = null
var _back: Button = null
var _chassis: OptionButton = null
var _paint: OptionButton = null
var _heat: OptionButton = null
var _heat_note: Label = null
var _perks: Dictionary = {}  ## perk id -> CheckBox
var _perk_note: Label = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.04)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 80.0
	box.offset_right = -80.0
	box.offset_top = 40.0
	box.offset_bottom = -40.0
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override(&"font_size", 36)
	box.add_child(_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override(&"separation", 8)
	scroll.add_child(_body)
	var bar := HBoxContainer.new()
	box.add_child(bar)
	_back = Button.new()
	_back.text = "Back"
	_back.custom_minimum_size = Vector2(200.0, 44.0)
	_back.pressed.connect(close)
	bar.add_child(_back)
	_go = Button.new()
	_go.text = "Start run"
	_go.custom_minimum_size = Vector2(320.0, 44.0)
	_go.pressed.connect(func() -> void:
		AudioManager.play(&"ui_click")
		var picked: Array[StringName] = []
		for id: StringName in _perks:
			if (_perks[id] as CheckBox).button_pressed:
				picked.append(id)
		start.emit(_chassis.get_selected_metadata() as StringName, picked, _heat.selected,
			_paint.get_selected_metadata() as StringName))
	bar.add_child(_go)


func open_new_run() -> void:
	_clear("NEW RUN")
	var cfg := MetaConfig.get_config()
	_body.add_child(_label(_pilot_line(), 20))
	_chassis = _options("Chassis", MetaUnlock.Kind.CHASSIS)
	_section("Pilot perks (pick up to %d)" % cfg.perk_slots)
	_perks.clear()
	for u: MetaUnlock in cfg.of(MetaUnlock.Kind.PERK):
		if not MetaState.has(u):
			continue
		var c := CheckBox.new()
		c.text = "%s: %s" % [u.display_name, u.description]
		c.toggled.connect(func(_on: bool) -> void: _limit_perks())
		_body.add_child(c)
		_perks[u.id] = c
	_perk_note = _label("" if not _perks.is_empty() else "Perks unlock from pilot level 1.", 16)
	_body.add_child(_perk_note)
	_section("Heat")
	_heat = OptionButton.new()
	_heat.add_item("Heat 0: no modifiers")
	for u: MetaUnlock in cfg.of(MetaUnlock.Kind.HEAT).slice(0, MetaState.max_heat()):
		_heat.add_item(u.display_name)
	_heat.item_selected.connect(func(_i: int) -> void: _show_heat())
	_body.add_child(_heat)
	_heat_note = _label("", 16)
	_body.add_child(_heat_note)
	_show_heat()
	_paint = _options("Paint", MetaUnlock.Kind.PAINT)
	_go.visible = true
	_open()


func open_record() -> void:
	_clear("PILOT")
	_body.add_child(_label(_pilot_line(), 20))
	_body.add_child(_label("Runs %d   Won %d   Highest Heat won %s" % [MetaState.runs, MetaState.wins,
		str(MetaState.heat_won) if MetaState.heat_won >= 0 else "-"], 18))
	for k: int in MetaUnlock.Kind.size():
		_section(["Chassis", "Pilot perks", "Paints", "Modules", "Heat levels"][k])
		for u: MetaUnlock in MetaConfig.get_config().of(k as MetaUnlock.Kind):
			var lock: String = "" if MetaState.has(u) else ("  [win a run at Heat %d]" % (u.level - 1) if k == MetaUnlock.Kind.HEAT
				else "  [level %d]" % u.level)
			var l := _label("%s: %s%s" % [u.display_name, u.description, lock], 16)
			l.modulate.a = 1.0 if lock == "" else 0.5
			_body.add_child(l)
	_go.visible = false
	_open()


func close() -> void:
	visible = false
	closed.emit()


func _open() -> void:
	visible = true
	(_go if _go.visible else _back).grab_focus.call_deferred()


func _clear(title: String) -> void:
	_title.text = title
	for c: Node in _body.get_children():
		_body.remove_child(c)
		c.queue_free()


static func _pilot_line() -> String:
	var cfg := MetaConfig.get_config()
	var lv: int = MetaState.level()
	var into: int = MetaState.pilot_xp
	for n: int in lv:
		into -= cfg.level_xp * (n + 1)
	return "Pilot level %d   XP %d / %d" % [lv, into, cfg.level_xp * (lv + 1)]


func _section(text: String) -> void:
	var l := _label(text, 22)
	l.add_theme_color_override(&"font_color", Color(1.0, 0.75, 0.4))
	_body.add_child(l)


func _label(text: String, font: int) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override(&"font_size", font)
	return l


## A picker of the unlocked entries of a kind, each item's metadata its id.
func _options(title: String, kind: MetaUnlock.Kind) -> OptionButton:
	_section(title)
	var o := OptionButton.new()
	var note := _label("", 16)
	var descs: Array[String] = []
	for u: MetaUnlock in MetaConfig.get_config().of(kind):
		if MetaState.has(u):
			o.add_item(u.display_name)
			o.set_item_metadata(o.item_count - 1, u.id)
			descs.append(u.description)
	o.item_selected.connect(func(i: int) -> void: note.text = descs[i])
	note.text = descs[0]
	_body.add_child(o)
	_body.add_child(note)
	return o


func _limit_perks() -> void:
	var n: int = 0
	for id: StringName in _perks:
		n += int((_perks[id] as CheckBox).button_pressed)
	for id: StringName in _perks:
		var c: CheckBox = _perks[id]
		c.disabled = not c.button_pressed and n >= MetaConfig.get_config().perk_slots


func _show_heat() -> void:
	var lines: Array[String] = []
	for u: MetaUnlock in MetaConfig.get_config().of(MetaUnlock.Kind.HEAT).slice(0, _heat.selected):
		lines.append(u.description)
	_heat_note.text = ("\n".join(lines) + "\nPilot XP +%d%%." % roundi(MetaConfig.get_config().xp_heat * 100.0 * _heat.selected)) \
		if not lines.is_empty() else "Win a run to open Heat 1." if MetaState.max_heat() == 0 else "No modifiers."
