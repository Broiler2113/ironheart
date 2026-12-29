class_name Hangar
extends Control
## Between missions (spec v2 5.2, 5.5, 8.10, 9.2), over the main menu. Map:
## the run map and a node's preview (biome, forecast, monster size and
## intel, objective, bonus, payout); travel to a next node, then use a
## Repair Depot, shop a Black Market, resolve an Event, or launch a
## mission. Loadout:
## pick a slot, install a module from the inventory that fits it (what
## comes out goes back), sell spare modules, pick the mission's ammo, and
## read the result (weight against capacity and class, power draw against
## output, heat, warnings). Shop: the run's five slots with prices and a
## comparison against the equipped module, buy, reroll, lock. Repair Bay:
## restore the damage the mech carries. Supports: the owned supports, the
## first support_slots of them the deck; move one into it or sell it.
## Briefing: the pending mission and Scout Intel. Launch starts it.
## Every change saves the run.

signal closed
signal launch

const SLOT_NAMES: Dictionary[StringName, String] = {&"head": "Head", &"torso": "Torso", &"left_arm": "Left arm",
	&"right_arm": "Right arm", &"shoulder_l": "Left shoulder", &"shoulder_r": "Right shoulder", &"back": "Back",
	&"legs": "Legs", &"utility": "Utility"}
const CLASS_NAMES: PackedStringArray = ["Light", "Medium", "Heavy"]
const PART_NAMES: Dictionary[StringName, String] = {&"cockpit": "Cockpit", &"sensors": "Sensors", &"torso": "Torso",
	&"reactor": "Reactor", &"left_arm": "Left arm", &"right_arm": "Right arm", &"legs": "Legs", &"structure": "Structure", &"glass": "Windshield"}
const WARN: String = "#ff6040"

var slot: StringName = &"right_arm"

var _header: Label = null
var _tabs: TabContainer = null
var _slots: VBoxContainer = null
var _list: ItemList = null
var _fits: Array[ModuleInstance] = []
var _cockpit_ids: Array[StringName] = []
var _sell: Button = null
var _info: RichTextLabel = null
var _stats: RichTextLabel = null
var _ammo: OptionButton = null
var _hud_density: OptionButton = null
var _s7_feed: OptionButton = null
var _cards: HBoxContainer = null
var _reroll: Button = null
var _lock: CheckButton = null
var _owned: RichTextLabel = null
var _repairs: VBoxContainer = null
var _supports: ItemList = null
var _support_info: RichTextLabel = null
var _intel: RichTextLabel = null
var _scout: Button = null
var _launch: Button = null
var _retire: Button = null
var _map: MapView = null
var _node_info: RichTextLabel = null
var _node_actions: VBoxContainer = null
## What the last Event or depot visit did, shown until the next choice.
var _outcome: String = ""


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
	box.offset_top = 30.0
	box.offset_bottom = -30.0
	box.add_theme_constant_override(&"separation", 12)
	add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	var title := Label.new()
	title.text = "HANGAR"
	title.add_theme_font_size_override(&"font_size", 36)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_header = Label.new()
	_header.add_theme_font_size_override(&"font_size", 22)
	top.add_child(_header)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_tabs)
	_build_map()
	_build_loadout()
	_build_shop()
	_build_repair()
	_build_supports()
	_build_briefing()
	_tabs.tab_changed.connect(func(_t: int) -> void: _refresh())
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 12)
	box.add_child(bar)
	_button(bar, "Back", close)
	_launch = _button(bar, "Launch", func() -> void:
		SaveManager.save_run()
		launch.emit())
	_launch.custom_minimum_size.x = 320.0
	# Retiring ends the run (pilot XP still counts); the first press arms it.
	_retire = _button(bar, "Retire run", func() -> void:
		if _retire.text == "Retire run":
			_retire.text = "Retire: press again"
			return
		RunState.record()
		RunState.end_run()
		visible = false
		closed.emit())


func _build_map() -> void:
	var cols := HBoxContainer.new()
	cols.name = "Map"
	cols.add_theme_constant_override(&"separation", 24)
	_tabs.add_child(cols)
	_map = MapView.new()
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.picked.connect(func(_i: int) -> void: _refresh())
	cols.add_child(_map)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560.0, 0.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cols.add_child(scroll)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override(&"separation", 12)
	scroll.add_child(side)
	_node_info = RichTextLabel.new()
	_node_info.bbcode_enabled = true
	_node_info.fit_content = true
	side.add_child(_node_info)
	_node_actions = VBoxContainer.new()
	_node_actions.add_theme_constant_override(&"separation", 8)
	side.add_child(_node_actions)


## A node's preview (spec v2 5.2): its type and region, then for a mission
## the objective, forecast, monster (partial intel unless scouted), bonus
## and payout estimate.
func node_text(i: int) -> String:
	var m: RunMap = RunState.map
	var n: RunMap.MapNode = m.nodes[i]
	var cfg := RunMapConfig.get_config()
	var lines: PackedStringArray = ["[b]%s[/b]" % m.label(i).to_upper(), "Region %d: %s" % [n.region + 1, cfg.region_names[n.region]]]
	match n.type:
		RunMap.Type.DEPOT:
			lines.append("Free repairs: every part gets back %d%% of its HP." % roundi(cfg.depot_heal * 100.0))
		RunMap.Type.MARKET:
			lines.append("A shop with a sixth, cursed slot at a discount. No rerolls.")
		RunMap.Type.EVENT:
			lines.append(cfg.event(n.event).title + ".")
	if not n.combat():
		return "\n".join(lines)
	var mdef: MissionDef = cfg.mission(n.mission)
	lines.append(mdef.description)
	var biome := BiomeDef.get_def(n.biome)
	WeatherManager.roll(RunState.node_rng(n, &"weather"), biome)
	lines.append("Biome: %s. %s" % [biome.display_name, biome.description])
	lines.append("Forecast: %s." % WeatherManager.forecast())
	lines.append("")
	var is_scouted: bool = RunState.scouted and RunState.current() == n
	var is_rival: bool = RunState.rival != null and RunState.rival.is_node(i)
	if mdef.is_mech_mission():
		var specs: Array[Dictionary] = SquadBuilder.plan_mission(n.node_seed, n.region, mdef.kind,
			RunState.rival, is_rival, false)
		lines.append_array(SquadBuilder.intel_lines(specs, is_scouted, RunState.rival))
		lines.append("")
		var m_cons: Dictionary = BriefingConsensus.evaluate(n.node_seed, null, is_scouted)
		lines.append_array(m_cons["summary_lines"] as PackedStringArray)
	else:
		var mon_stats: MonsterStats = MonsterGenerator.for_node(n)
		lines.append_array(MonsterGenerator.intel(mon_stats, is_scouted))
		if is_rival:
			lines.append("")
			lines.append_array(RunState.rival.intel_lines(is_scouted))
		elif n.ambush and is_scouted:
			lines.append("[color=%s]SCOUT WARNING: Hostile mech lance ambush staging in sector.[/color]" % WARN)
		lines.append("")
		var consensus: Dictionary = BriefingConsensus.evaluate(n.node_seed, mon_stats, is_scouted)
		lines.append_array(consensus["summary_lines"] as PackedStringArray)
	lines.append("")
	if n.bonus != &"":
		lines.append("Bonus: %s (+%d cr)" % [MissionObjective.bonus_text(n.bonus), RunState.bonus_pay()])
	lines.append("Payout: about %d cr" % RunState.payout_estimate(i))
	return "\n".join(lines)


func _refresh_map() -> void:
	if RunState.pending:
		_map.selected = RunState.path.back()
	elif not RunState.choices().has(_map.selected):
		_map.selected = RunState.choices()[0] if not RunState.choices().is_empty() else -1
	_map.refresh()
	for c: Node in _node_actions.get_children():
		c.queue_free()
	var i: int = _map.selected
	_node_info.text = (_outcome + "\n\n" if _outcome != "" else "") + (node_text(i) if i >= 0 else "")
	var n: RunMap.MapNode = RunState.current()
	if n == null:
		if RunState.choices().has(i):
			_button(_node_actions, "Travel here", func() -> void:
				_outcome = ""
				RunState.choose(i)
				_changed())
		return
	match n.type:
		RunMap.Type.DEPOT:
			_button(_node_actions, "Repair and move on", func() -> void:
				RunState.use_depot()
				_outcome = "[i]The depot crews patch the mech up.[/i]"
				_changed())
		RunMap.Type.MARKET:
			for k: int in RunState.market.stock.size():
				_node_actions.add_child(_card(k, RunState.market.stock[k], RunState.market))
			_button(_node_actions, "Leave the market", func() -> void:
				RunState.clear_node()
				_changed())
		RunMap.Type.EVENT:
			var e: EventDef = RunMapConfig.get_config().event(n.event)
			_node_info.text += "\n\n" + e.text
			for k: int in e.choices.size():
				var ch: EventChoice = e.choices[k]
				var b := _button(_node_actions, ch.label, func() -> void:
					_outcome = "[b]%s[/b]: %s" % [e.title, RunState.resolve_event(k)]
					_changed())
				b.disabled = RunState.money < ch.cost
		_:
			_node_actions.add_child(_note("Get ready, then launch."))


func _note(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func _build_loadout() -> void:
	var cols := HBoxContainer.new()
	cols.name = "Loadout"
	cols.add_theme_constant_override(&"separation", 24)
	_tabs.add_child(cols)
	_slots = VBoxContainer.new()
	_slots.custom_minimum_size = Vector2(380.0, 0.0)
	cols.add_child(_slots)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(mid)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i: int) -> void:
		if slot == &"cockpit":
			var cid: StringName = _cockpit_ids[i]
			_info.text = cockpit_text(cid)
			var can_sell: bool = cid != RunState.cockpit_id and RunState.owned_cockpits.size() > 1
			_sell.text = "Sell (%d cr)" % RunState.cockpit_sell_value(cid)
			_sell.disabled = not can_sell
			return
		_describe(_fits[i])
		_sell.text = "Sell (%d cr)" % RunState.sell_value(_fits[i])
		_sell.disabled = false)
	_list.item_activated.connect(func(i: int) -> void:
		if slot == &"cockpit":
			if RunState.install_cockpit(_cockpit_ids[i]):
				_changed()
			return
		_install(_fits[i]))
	mid.add_child(_list)
	var row := HBoxContainer.new()
	mid.add_child(row)
	_button(row, "Install", func() -> void:
		if not _list.get_selected_items().is_empty():
			var idx: int = _list.get_selected_items()[0]
			if slot == &"cockpit":
				if RunState.install_cockpit(_cockpit_ids[idx]):
					_changed()
				return
			_install(_fits[idx]))
	_button(row, "Remove", func() -> void:
		if slot == &"cockpit":
			return
		_install(null))
	_sell = _button(row, "Sell", func() -> void:
		if not _list.get_selected_items().is_empty():
			var idx: int = _list.get_selected_items()[0]
			if slot == &"cockpit":
				if RunState.sell_cockpit(_cockpit_ids[idx]):
					_changed()
				return
			RunState.sell(_fits[idx])
			_changed())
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
	var hud_row := HBoxContainer.new()
	right.add_child(hud_row)
	var hud_label := Label.new()
	hud_label.text = "HUD Density"
	hud_row.add_child(hud_label)
	_hud_density = OptionButton.new()
	for d_name: String in ["Minimal", "Standard", "Full Analysis", "Adaptive"]:
		_hud_density.add_item(d_name)
	_hud_density.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_density.item_selected.connect(func(i: int) -> void:
		Settings.hud_density = i
		Settings.save()
		Settings.changed.emit())
	hud_row.add_child(_hud_density)
	var feed_row := HBoxContainer.new()
	right.add_child(feed_row)
	var feed_label := Label.new()
	feed_label.text = "S7 Feed"
	feed_row.add_child(feed_label)
	_s7_feed = OptionButton.new()
	for f_name: String in ["Pilot Vitals", "Rear Camera", "Drone Feed"]:
		_s7_feed.add_item(f_name)
	_s7_feed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_s7_feed.item_selected.connect(func(i: int) -> void:
		Settings.s7_feed_mode = i
		Settings.save()
		Settings.changed.emit())
	feed_row.add_child(_s7_feed)


func _build_shop() -> void:
	var col := VBoxContainer.new()
	col.name = "Shop"
	col.add_theme_constant_override(&"separation", 12)
	_tabs.add_child(col)
	_cards = HBoxContainer.new()
	_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override(&"separation", 12)
	col.add_child(_cards)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	col.add_child(row)
	_reroll = _button(row, "Reroll", func() -> void:
		if RunState.reroll():
			_changed())
	_reroll.custom_minimum_size.x = 260.0
	_lock = CheckButton.new()
	_lock.text = "Lock shop"
	_lock.toggled.connect(func(on: bool) -> void:
		RunState.shop.locked = on
		_changed())
	row.add_child(_lock)
	_owned = RichTextLabel.new()
	_owned.bbcode_enabled = true
	_owned.fit_content = true
	_owned.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_owned)


func _build_repair() -> void:
	var col := VBoxContainer.new()
	col.name = "Repair Bay"
	_tabs.add_child(col)
	_repairs = VBoxContainer.new()
	_repairs.add_theme_constant_override(&"separation", 8)
	col.add_child(_repairs)


func _build_supports() -> void:
	var col := VBoxContainer.new()
	col.name = "Supports"
	col.add_theme_constant_override(&"separation", 12)
	_tabs.add_child(col)
	_supports = ItemList.new()
	_supports.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_supports.item_selected.connect(func(i: int) -> void:
		var d: SupportDef = ItemCatalog.get_catalog().support(RunState.supports[i])
		_support_info.text = "[b]%s[/b]\n%s\nCooldown %ds%s   Sells for %d cr" % [d.display_name, d.description, roundi(d.cooldown),
			"   %d per mission" % d.charges if d.charges > 0 else "", RunState.support_sell_value(d.id)])
	col.add_child(_supports)
	_support_info = RichTextLabel.new()
	_support_info.bbcode_enabled = true
	_support_info.fit_content = true
	col.add_child(_support_info)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	col.add_child(row)
	_button(row, "Move to deck", func() -> void:
		if not _supports.get_selected_items().is_empty():
			RunState.deck_first(_supports.get_selected_items()[0])
			_changed())
	_button(row, "Sell", func() -> void:
		if not _supports.get_selected_items().is_empty():
			RunState.sell_support(_supports.get_selected_items()[0])
			_changed())


## The next monster's intel (spec v2 5.5); Scout Intel reveals all of it.
func _build_briefing() -> void:
	var col := VBoxContainer.new()
	col.name = "Briefing"
	col.add_theme_constant_override(&"separation", 12)
	_tabs.add_child(col)
	_intel = RichTextLabel.new()
	_intel.bbcode_enabled = true
	_intel.fit_content = true
	col.add_child(_intel)
	_scout = _button(col, "", func() -> void:
		if RunState.buy_intel():
			_changed())
	_scout.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _refresh_briefing() -> void:
	var n: RunMap.MapNode = RunState.current()
	var mission: bool = n != null and n.combat()
	_intel.text = node_text(RunState.path.back()) if mission else "[i]Choose a mission on the map.[/i]"
	_scout.text = "Scout intel: bought" if RunState.scouted else "Buy Scout Intel (%d cr)" % RunState.scout_price()
	_scout.disabled = not mission or RunState.scouted or RunState.money < RunState.scout_price()


func _refresh_supports() -> void:
	_supports.clear()
	_support_info.text = ""
	var n: int = _resolved().support_slots
	for i: int in RunState.supports.size():
		var d: SupportDef = ItemCatalog.get_catalog().support(RunState.supports[i])
		var key: String = "Deck %d" % (i + 1) if i < n else "Reserve"
		_supports.add_item("%s:  %s" % [key, d.display_name])
		_supports.set_item_custom_fg_color(i, ItemCatalog.RARITY_COLORS[d.rarity])


func open() -> void:
	visible = true
	_retire.text = "Retire run"
	_ammo.select(RunState.loadout.ammo)
	_hud_density.select(clampi(Settings.hud_density, 0, 3))
	_s7_feed.select(clampi(Settings.s7_feed_mode, 0, 2))
	_tabs.current_tab = 0
	_refresh()
	_launch.grab_focus.call_deferred()


## 0 Map, 1 Loadout, 2 Shop, 3 Repair Bay, 4 Supports, 5 Briefing.
func show_tab(i: int) -> void:
	_tabs.current_tab = i
	_refresh()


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


func _resolved(l: Loadout = RunState.loadout) -> MechStats:
	return StatResolver.resolve(load(Mech.STATS_PATH) as MechStats, l, RunState.relics, RunState.consumables)


func _refresh() -> void:
	_header.text = "%d cr     Depth %d     Region %d" % [RunState.money, RunState.depth, RunState.region() + 1]
	var n: RunMap.MapNode = RunState.current()
	_launch.disabled = n == null or not n.combat()
	_launch.text = "Launch: %s" % RunState.map.label(RunState.path.back()) if not _launch.disabled else "Launch"
	match _tabs.current_tab:
		0:
			_refresh_map()
		1:
			_refresh_loadout()
		2:
			_refresh_shop()
		3:
			_refresh_repair()
		4:
			_refresh_supports()
		5:
			_refresh_briefing()


func _refresh_loadout() -> void:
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
	var cur_cp: CockpitDef = CockpitBank.get_bank().get_def(RunState.cockpit_id)
	var cp_btn := _button(_slots, "Cockpit: %s" % (cur_cp.display_name if cur_cp else String(RunState.cockpit_id)), func() -> void:
		slot = &"cockpit"
		_refresh())
	cp_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	cp_btn.toggle_mode = true
	cp_btn.button_pressed = slot == &"cockpit"
	_fits.clear()
	_cockpit_ids.clear()
	_list.clear()
	_sell.text = "Sell"
	_sell.disabled = true
	if slot == &"cockpit":
		for cid: StringName in RunState.owned_cockpits:
			var cdef: CockpitDef = CockpitBank.get_bank().get_def(cid)
			_cockpit_ids.append(cid)
			var tag: String = "  [Installed]" if cid == RunState.cockpit_id else ""
			var cname: String = cdef.display_name if cdef else String(cid)
			_list.add_item("%s%s" % [cname, tag])
		_info.text = cockpit_text(RunState.cockpit_id)
	else:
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
	_stats.text = stats_text(_resolved()) + ("\n[b]Cockpit[/b]  %s (%.2fx exp)" % [cur_cp.display_name, cur_cp.exposure_multiplier()] if cur_cp else "")


static func cockpit_text(cid: StringName) -> String:
	var cdef: CockpitDef = CockpitBank.get_bank().get_def(cid)
	if cdef == null:
		return "[i]Unknown cockpit[/i]"
	var cov: Vector2 = cdef.view_coverage()
	return "[b]%s[/b]\n%s\nView: %.0f° H × %.0f° V   Glass area: %.1f m²   Exposure: %.2fx" % [
		cdef.display_name, cdef.description, cov.x, cov.y, cdef.total_glass_area(), cdef.exposure_multiplier()]


func _describe(m: ModuleInstance) -> void:
	_info.text = module_text(m, RunState.loadout.ammo)


## A module's name, rarity, description, cost and weapon damage.
static func module_text(m: ModuleInstance, ammo: int) -> String:
	var d: ModuleDef = m.def()
	var lines: PackedStringArray = ["[b][color=#%s]%s[/color][/b]  %s" % [ItemCatalog.RARITY_COLORS[m.rarity].to_html(false),
		m.label(), ItemCatalog.RARITY_NAMES[m.rarity]], d.description,
		"%.0f t   %.0f power   %s" % [d.weight_total(), d.power_total(), ("%.1f heat/s" % d.heat_cost) if d.heat_cost > 0.0 else ""]]
	if d.set_id != &"":
		lines.append("Set: " + ItemCatalog.get_catalog().set_def(d.set_id).display_name)
	var w: WeaponStats = StatResolver.weapon(m, ammo)
	if w and d.slot == ModuleDef.Slot.ARM:
		lines.append("Damage %.0f %s   DPS %.0f" % [w.damage, DamageInfo.Type.keys()[w.damage_type].capitalize(), dps(w)])
	return "\n".join(lines)


## Sustained damage per second of a weapon, for comparisons.
static func dps(w: WeaponStats) -> float:
	match w.behavior:
		WeaponStats.Behavior.AUTO:
			return w.damage * w.fire_rate
		WeaponStats.Behavior.BURST:
			return w.damage * maxi(w.burst_count, 1) * w.fire_rate
		WeaponStats.Behavior.SHOTGUN:
			return w.damage * w.pellets * w.magazine / maxf(w.magazine / maxf(w.fire_rate, 0.01) + w.reload_time, 0.01)
		WeaponStats.Behavior.CHARGE:
			return w.damage / maxf(w.charge_time + w.cooldown, 0.01)
	return w.damage / w.ammo_regen_time if w.ammo_regen_time > 0.0 else 0.0


## The loadout's numbers for the stats panel (spec v2 9.2).
static func stats_text(s: MechStats) -> String:
	var lines: PackedStringArray = [
		"[b]Weight[/b]  %.0f / %.0f t  (%s)" % [s.loadout_weight, s.weight_capacity, CLASS_NAMES[s.weight_class]],
		"[b]Power[/b]  %.0f / %.0f" % [s.power_draw, s.reactor_output],
		"[b]Heat[/b]  %.1f/s passive, %.0f/s cooling, %.0f max" % [s.passive_heat, s.heat_dissipation, s.heat_max],
		"[b]Speed[/b]  %.0f / %.0f m/s   dashes %d" % [s.cruise_speed, s.sprint_speed, s.boost_charges],
		"[b]Shield[/b]  %.0f" % s.shield_capacity]
	lines.append_array(warnings(s))
	return "\n".join(lines)


static func warnings(s: MechStats) -> PackedStringArray:
	var out: PackedStringArray = []
	if s.loadout_weight > s.weight_capacity:
		out.append("[color=%s]OVERWEIGHT: %.0f%% speed lost[/color]" % [WARN, StatResolver.overweight_strain(
			s.loadout_weight / s.weight_capacity, s.overweight_penalty) * 100.0])
	if s.power_supply < 1.0:
		out.append("[color=%s]OVER-DRAW: every system at %.0f%%[/color]" % [WARN, s.power_supply * 100.0])
	return out


# --- shop ---------------------------------------------------------------------

func _refresh_shop() -> void:
	for c: Node in _cards.get_children():
		c.queue_free()
	for i: int in RunState.shop.stock.size():
		_cards.add_child(_card(i, RunState.shop.stock[i]))
	_lock.set_pressed_no_signal(RunState.shop.locked)
	_reroll.text = "Unlock to reroll" if RunState.shop.locked else "Reroll (%d cr)" % RunState.reroll_cost()
	_reroll.disabled = RunState.shop.locked or RunState.money < RunState.reroll_cost()
	var owned: PackedStringArray = []
	for r: StringName in RunState.relics:
		owned.append(ItemCatalog.get_catalog().relic(r).display_name)
	for x: StringName in RunState.consumables:
		owned.append(ItemCatalog.get_catalog().consumable(x).display_name + " (next mission)")
	_owned.text = "Relics and consumables: " + (", ".join(owned) if not owned.is_empty() else "none")


func _card(i: int, it: Shop.Item, from: Shop = RunState.shop) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	panel.add_child(col)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.fit_content = from != RunState.shop
	col.add_child(text)
	if it == null:
		text.text = "[i]Sold[/i]"
		return panel
	text.text = card_text(it)
	var cost: int = RunState.price(it)
	var buy := _button(col, "Buy (%d cr)" % cost, func() -> void:
		if RunState.buy(i, from):
			_changed())
	buy.disabled = RunState.money < cost
	return panel


## A shop card: the item, and for a module what changes against the one
## installed in its slot (the right arm for arm weapons), with a warning
## when it would overweight or over-draw the mech.
func card_text(it: Shop.Item) -> String:
	var kinds: PackedStringArray = ["Module", "Relic", "Consumable", "Support", "Cockpit"]
	if it.kind != Shop.Kind.MODULE:
		return "[b]%s[/b]\n%s\n\n%s" % [it.label(), kinds[it.kind], it.description()]
	var m: ModuleInstance = it.module
	var lines: PackedStringArray = [module_text(m, RunState.loadout.ammo)]
	if it.cursed:
		lines.append("[color=%s]Cursed[/color]" % WARN)
	var target: StringName = &""
	for s: StringName in Loadout.SLOTS:
		if RunState.loadout.fits(s, m) and target == &"":
			target = &"right_arm" if Loadout.SLOTS[s] == ModuleDef.Slot.ARM else s
	var cur: ModuleInstance = RunState.loadout.get_module(target)
	var after: Loadout = Loadout.from_dict(RunState.loadout.to_dict())
	after.equip(target, m)
	var s0: MechStats = _resolved()
	var s1: MechStats = _resolved(after)
	lines.append("\n[b]vs %s[/b]" % (cur.label() if cur else "empty " + SLOT_NAMES[target].to_lower()))
	lines.append("Weight %+.0f t   Power %+.0f   Heat %+.1f/s" % [s1.loadout_weight - s0.loadout_weight,
		s1.power_draw - s0.power_draw, s1.passive_heat - s0.passive_heat])
	var w1: WeaponStats = StatResolver.weapon(m, RunState.loadout.ammo)
	if w1 and m.def().slot == ModuleDef.Slot.ARM:
		var w0: WeaponStats = StatResolver.weapon(cur, RunState.loadout.ammo) if cur else null
		lines.append("DPS %+.0f" % (dps(w1) - (dps(w0) if w0 else 0.0)))
	lines.append_array(warnings(s1))
	return "\n".join(lines)


# --- repair bay ---------------------------------------------------------------

func _refresh_repair() -> void:
	for c: Node in _repairs.get_children():
		c.queue_free()
	var s: MechStats = _resolved()
	var mech: Dictionary = RunState.mech
	for part: StringName in RepairBay.parts(s):
		var row := HBoxContainer.new()
		_repairs.add_child(row)
		var label := Label.new()
		label.custom_minimum_size = Vector2(420.0, 0.0)
		label.text = "%s   %.0f / %.0f" % [PART_NAMES.get(part, String(part)), RepairBay.hp(s, mech, part), RepairBay.max_hp(s, part)]
		row.add_child(label)
		var cost: int = RepairBay.cost(s, mech, part, RunState.depth)
		var b := _button(row, "Repair (%d cr)" % cost if cost > 0 else "Intact", func() -> void: _repair(part, cost))
		b.disabled = cost == 0 or RunState.money < cost
	var full: int = RepairBay.full_cost(s, mech, RunState.depth)
	var all := _button(_repairs, "Full repair (%d cr)" % full, func() -> void:
		if RunState.money >= full:
			RunState.money -= full
			RepairBay.repair_all(s, RunState.mech)
			_changed())
	all.disabled = full == 0 or RunState.money < full


func _repair(part: StringName, cost: int) -> void:
	if RunState.money < cost:
		return
	RunState.money -= cost
	RepairBay.repair(_resolved(), RunState.mech, part)
	_changed()
