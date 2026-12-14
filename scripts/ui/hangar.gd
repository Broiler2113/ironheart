class_name Hangar
extends Control
## The hangar (spec v2 9.2): pick a slot, install a module from the
## inventory that fits it (what comes out goes back), pick the mission's
## ammo, and read the result: weight against capacity and class, power
## draw against output, passive heat, warnings. Opens over the main menu;
## Launch starts the fight with this loadout. Changes save the run.

signal closed
signal launch

const SLOT_NAMES: Dictionary[StringName, String] = {&"head": "Head", &"torso": "Torso", &"left_arm": "Left arm",
	&"right_arm": "Right arm", &"shoulder_l": "Left shoulder", &"shoulder_r": "Right shoulder", &"back": "Back",
	&"legs": "Legs", &"utility": "Utility"}
const CLASS_NAMES: PackedStringArray = ["Light", "Medium", "Heavy"]

var slot: StringName = &"right_arm"

var _slots: VBoxContainer = null
var _list: ItemList = null
var _fits: Array[ModuleInstance] = []
var _info: RichTextLabel = null
var _stats: RichTextLabel = null
var _ammo: OptionButton = null
var _launch: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.045)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 60.0
	box.offset_right = -60.0
	box.offset_top = 36.0
	box.offset_bottom = -36.0
	box.add_theme_constant_override(&"separation", 14)
	add_child(box)
	var title := Label.new()
	title.text = "HANGAR"
	title.add_theme_font_size_override(&"font_size", 36)
	box.add_child(title)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override(&"separation", 24)
	box.add_child(cols)
	_slots = VBoxContainer.new()
	_slots.custom_minimum_size = Vector2(380.0, 0.0)
	cols.add_child(_slots)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(mid)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i: int) -> void: _describe(_fits[i]))
	_list.item_activated.connect(func(i: int) -> void: _install(_fits[i]))
	mid.add_child(_list)
	var row := HBoxContainer.new()
	mid.add_child(row)
	_button(row, "Install", func() -> void:
		if not _list.get_selected_items().is_empty():
			_install(_fits[_list.get_selected_items()[0]]))
	_button(row, "Remove", func() -> void: _install(null))
	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.fit_content = true
	_info.custom_minimum_size = Vector2(0.0, 130.0)
	mid.add_child(_info)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(360.0, 0.0)
	cols.add_child(right)
	_stats = RichTextLabel.new()
	_stats.bbcode_enabled = true
	_stats.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_stats)
	var ammo_row := HBoxContainer.new()
	right.add_child(ammo_row)
	var ammo_label := Label.new()
	ammo_label.text = "Ammo"
	ammo_row.add_child(ammo_label)
	_ammo = OptionButton.new()
	for n: String in Loadout.AMMO_NAMES:
		_ammo.add_item(n)
	_ammo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ammo.item_selected.connect(func(i: int) -> void:
		RunState.loadout.ammo = i
		_changed())
	ammo_row.add_child(_ammo)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 12)
	box.add_child(bar)
	_button(bar, "Back", close)
	_launch = _button(bar, "Launch", func() -> void:
		SaveManager.save_run()
		launch.emit())


func open() -> void:
	if not RunState.active:
		RunState.new_run(int(Time.get_unix_time_from_system() * 1000.0))
	visible = true
	_ammo.select(RunState.loadout.ammo)
	_refresh()
	_launch.grab_focus.call_deferred()


func close() -> void:
	SaveManager.save_run()
	visible = false
	closed.emit()


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(160.0, 44.0)
	b.pressed.connect(func() -> void:
		AudioManager.play(&"ui_click")
		action.call())
	parent.add_child(b)
	return b


func _install(m: ModuleInstance) -> void:
	RunState.install(slot, m)
	_changed()


func _changed() -> void:
	SaveManager.save_run()
	_refresh()


func _refresh() -> void:
	for c: Node in _slots.get_children():
		c.queue_free()
	for s: StringName in Loadout.SLOTS:
		var m: ModuleInstance = RunState.loadout.get_module(s)
		var text: String = "%s: %s" % [SLOT_NAMES[s], m.label() if m else "-"]
		if s == &"left_arm" and RunState.loadout.two_handed():
			text = "%s: (two-handed)" % SLOT_NAMES[s]
		var b := _button(_slots, text, func() -> void:
			slot = s
			_refresh())
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.button_pressed = s == slot
		if m:
			b.add_theme_color_override(&"font_color", ItemCatalog.RARITY_COLORS[m.rarity])
	_fits.clear()
	_list.clear()
	for m: ModuleInstance in RunState.inventory:
		if RunState.loadout.fits(slot, m):
			_fits.append(m)
			var i: int = _list.add_item("%s  (%s)" % [m.label(), ItemCatalog.RARITY_NAMES[m.rarity]])
			_list.set_item_custom_fg_color(i, ItemCatalog.RARITY_COLORS[m.rarity])
	var cur: ModuleInstance = RunState.loadout.get_module(slot)
	if cur:
		_describe(cur)
	else:
		_info.text = "[i]%s is empty.[/i]" % SLOT_NAMES[slot]
	_stats.text = stats_text(StatResolver.resolve(load(Mech.STATS_PATH) as MechStats, RunState.loadout, RunState.relics))


func _describe(m: ModuleInstance) -> void:
	var d: ModuleDef = m.def()
	var lines: PackedStringArray = ["[b][color=#%s]%s[/color][/b]  %s" % [ItemCatalog.RARITY_COLORS[m.rarity].to_html(false),
		m.label(), ItemCatalog.RARITY_NAMES[m.rarity]], d.description,
		"%.0f t   %.0f power   %s" % [d.weight_total(), d.power_total(), ("%.1f heat/s" % d.heat_cost) if d.heat_cost > 0.0 else ""]]
	if d.set_id != &"":
		lines.append("Set: " + ItemCatalog.get_catalog().set_def(d.set_id).display_name)
	var w: WeaponStats = StatResolver.weapon(m, RunState.loadout.ammo)
	if w and d.slot == ModuleDef.Slot.ARM:
		lines.append("Damage %.0f %s" % [w.damage, DamageInfo.Type.keys()[w.damage_type].capitalize()])
	_info.text = "\n".join(lines)


## The loadout's numbers for the stats panel (spec v2 9.2).
static func stats_text(s: MechStats) -> String:
	var lines: PackedStringArray = [
		"[b]Weight[/b]  %.0f / %.0f t  (%s)" % [s.loadout_weight, s.weight_capacity, CLASS_NAMES[s.weight_class]],
		"[b]Power[/b]  %.0f / %.0f" % [s.power_draw, s.reactor_output],
		"[b]Heat[/b]  %.1f/s passive, %.0f/s cooling, %.0f max" % [s.passive_heat, s.heat_dissipation, s.heat_max],
		"[b]Speed[/b]  %.0f / %.0f m/s   dashes %d" % [s.cruise_speed, s.sprint_speed, s.boost_charges],
		"[b]Shield[/b]  %.0f" % s.shield_capacity]
	if s.loadout_weight > s.weight_capacity:
		lines.append("[color=#ff6040]OVERWEIGHT: %.0f%% speed lost[/color]" % (StatResolver.overweight_strain(
			s.loadout_weight / s.weight_capacity, s.overweight_penalty) * 100.0))
	if s.power_supply < 1.0:
		lines.append("[color=#ff6040]OVER-DRAW: every system at %.0f%%[/color]" % (s.power_supply * 100.0))
	return "\n".join(lines)
