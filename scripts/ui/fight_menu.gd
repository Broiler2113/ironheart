class_name FightMenu
extends CanvasLayer
## In-fight menus: pause (resume, settings, restart, quit to menu) and the
## victory / defeat screens with the fight stats (in a run: the payout, or
## the run's end). FightFlow drives it.

const LOSS_TEXT: Dictionary = {&"reactor": "REACTOR BREACH", &"cockpit": "COCKPIT BREACH", &"structure": "STRUCTURAL FAILURE",
	&"site_destroyed": "THE SITE IS DESTROYED", &"evac_overrun": "THE EVACUATION IS OVERRUN", &"landmark_reached": "THE MONSTER BROKE THROUGH"}

var flow: FightFlow = null
var showing_end: bool = false

var _root: Control = null
var _title: Label = null
var _body: Label = null
var _salvage_box: HBoxContainer = null
var _buttons: VBoxContainer = null
var _settings: SettingsMenu = null


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override(&"separation", 14)
	_root.add_child(box)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override(&"font_size", 44)
	box.add_child(_title)
	_body = Label.new()
	_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_theme_font_size_override(&"font_size", 20)
	box.add_child(_body)
	_salvage_box = HBoxContainer.new()
	_salvage_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_salvage_box.add_theme_constant_override(&"separation", 14)
	_salvage_box.visible = false
	box.add_child(_salvage_box)
	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override(&"separation", 8)
	box.add_child(_buttons)
	_settings = SettingsMenu.new()
	_settings.visible = false
	_settings.closed.connect(func() -> void: _buttons.get_child(0).call(&"grab_focus"))
	_root.add_child(_settings)
	_root.visible = false


func show_pause(on: bool) -> void:
	_root.visible = on
	_settings.visible = false
	_clear_salvage()
	if on:
		var buttons: Array = [["Resume", func() -> void: flow.set_paused(false)], ["Settings", _open_settings],
			["Restart", flow.restart], ["Quit to menu", flow.quit_to_menu]]
		if flow.run:
			buttons.remove_at(2)  # a run's mission cannot be replayed
		_fill("PAUSED", "", buttons)


func show_end(won: bool) -> void:
	showing_end = true
	_root.visible = true
	_settings.visible = false
	_clear_salvage()
	var title: String = "IRONHEART LOST"
	if won:
		if GameState.monster is Monster:
			title = "%s DESTROYED" % GameInfo.monster_name() if (GameState.monster as Monster).dead else "MISSION COMPLETE"
		elif flow.rival_defeated:
			title = "RIVAL DEFEATED"
		else:
			title = "HOSTILE LANCE DESTROYED"
	elif LOSS_TEXT.has(flow.loss_reason) and GameState.mech is Mech and not (GameState.mech as Mech).destroyed:
		title = "MISSION FAILED"
	var reason: String = "" if won else str(LOSS_TEXT.get(flow.loss_reason, "")) + "\n\n"
	var offer: SalvageOffer = flow.salvage if won else null
	if won and offer != null and not offer.is_empty() and not offer.resolved:
		_show_salvage_cards(title, offer)
		return
	if not flow.run:
		_fill(title, reason + stats_text(), [["Fight again" if won else "Retry", flow.restart], ["Quit to menu", flow.quit_to_menu]])
	elif won:
		var extra: String = ""
		if flow.bonus > 0:
			extra += "\nBONUS: %s  +%d cr" % [MissionObjective.bonus_text(flow.arena.mission.bonus).to_upper(), flow.bonus]
		if RunState.last_relic != &"":
			extra += "\nRELIC  %s" % ItemCatalog.get_catalog().relic(RunState.last_relic).display_name
		if flow.rival_defeated and RunState.rival != null:
			extra += "\nRIVAL %s DEFEATED" % RunState.rival.callsign
		elif flow.rival_escaped and RunState.rival != null:
			extra += "\nRIVAL %s ESCAPED — NEXT ENCOUNTER STRONGER" % RunState.rival.callsign
		if offer != null and offer.resolved and offer.kept_index >= 0:
			var kept: ModuleInstance = offer.candidates[offer.kept_index]
			extra += "\nSALVAGE KEPT  %s" % kept.label()
			if offer.credits_earned > 0:
				extra += "  (+%d cr from spare salvage)" % offer.credits_earned
		if RunState.complete:
			_fill("RUN COMPLETE", stats_text() + "\n\nPAYOUT  +%d cr%s\n\nTHE APEX IS DEAD: %d missions won%s" % [flow.payout, extra,
				RunState.missions, meta_text(flow.meta)], [["Quit to menu", flow.quit_to_menu]])
			return
		_fill(title, stats_text() + "\n\nPAYOUT  +%d cr%s\nCREDITS  %d" % [flow.payout, extra, RunState.money],
			[["Return to hangar", flow.quit_to_menu]])
	else:
		_fill(title, reason + stats_text() + "\n\nRUN OVER: %d missions won%s" % [RunState.missions, meta_text(flow.meta)],
			[["Quit to menu", flow.quit_to_menu]])


func _clear_salvage() -> void:
	if _salvage_box == null:
		return
	for c: Node in _salvage_box.get_children():
		c.queue_free()
	_salvage_box.visible = false


func _show_salvage_cards(title: String, offer: SalvageOffer) -> void:
	_title.text = title + " — SALVAGE SELECTION"
	_body.text = "Keep ONE recovered enemy mech module. Unchosen modules convert to credits at sell value."
	_body.visible = true
	for c: Node in _buttons.get_children():
		c.queue_free()
	_salvage_box.visible = true
	var depth_val: int = RunState.depth if flow.run else 0
	for i: int in offer.size():
		var mod: ModuleInstance = offer.candidates[i]
		var md: ModuleDef = mod.def()
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(260.0, 190.0)
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 8)
		panel.add_child(col)
		var src_lbl := Label.new()
		src_lbl.text = offer.sources[i]
		src_lbl.add_theme_font_size_override(&"font_size", 13)
		src_lbl.add_theme_color_override(&"font_color", Color(1.0, 0.78, 0.25) if offer.guaranteed[i] else Color(0.7, 0.85, 0.95))
		col.add_child(src_lbl)
		var name_lbl := Label.new()
		name_lbl.text = mod.label()
		name_lbl.add_theme_font_size_override(&"font_size", 18)
		name_lbl.add_theme_color_override(&"font_color", ItemCatalog.RARITY_COLORS[clampi(mod.rarity, 0, ItemCatalog.RARITY_COLORS.size() - 1)])
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(name_lbl)
		var desc_lbl := Label.new()
		desc_lbl.text = "%s\nSell value if skipped: +%d cr" % [md.description if md else "", offer.candidate_sell_value(i, depth_val)]
		desc_lbl.add_theme_font_size_override(&"font_size", 14)
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(desc_lbl)
		var pick_btn := Button.new()
		pick_btn.text = "Keep module"
		pick_btn.custom_minimum_size = Vector2(200.0, 40.0)
		var idx: int = i
		pick_btn.pressed.connect(func() -> void:
			AudioManager.play(&"ui_click")
			flow.claim_salvage(idx)
			show_end(true))
		col.add_child(pick_btn)
		_salvage_box.add_child(panel)
		if i == 0:
			pick_btn.grab_focus.call_deferred()


## Closes the settings if open. Returns true if it did.
func back() -> bool:
	if _settings.visible:
		_settings.close()
		return true
	return false


## The run summary's pilot lines: XP earned, a level reached, unlocks.
static func meta_text(m: Dictionary) -> String:
	if m.is_empty():
		return ""
	var t: String = "\nPILOT XP  +%d" % int(m["xp"])
	if int(m["level"]) > int(m["before"]):
		t += "   LEVEL %d" % int(m["level"])
	for u: MetaUnlock in m["new"]:
		t += "\nUNLOCKED  %s" % u.display_name
	return t


static func stats_text() -> String:
	var s: Dictionary = GameState.stats
	var t: int = int(GameState.fight_time)
	var accuracy: float = float(s["shots_hit"]) / maxf(float(s["shots_fired"]), 1.0)
	return "TIME  %d:%02d\nDAMAGE TAKEN  %d\nBUILDINGS DESTROYED  %d\nPARTS SEVERED  %d\nACCURACY  %d%%" % [
		int(t / 60.0), t % 60, int(s["damage_taken"]), int(s["buildings_destroyed"]), int(s["parts_severed"]), int(accuracy * 100.0)]


func _fill(title: String, body: String, buttons: Array) -> void:
	_title.text = title
	_body.text = body
	_body.visible = body != ""
	for c: Node in _buttons.get_children():
		c.queue_free()
	for b: Array in buttons:
		var button := Button.new()
		button.text = b[0] as String
		button.custom_minimum_size = Vector2(260.0, 44.0)
		button.add_theme_font_size_override(&"font_size", 20)
		var action: Callable = b[1] as Callable
		button.pressed.connect(func() -> void:
			AudioManager.play(&"ui_click")
			action.call())
		_buttons.add_child(button)
	(_buttons.get_child(_buttons.get_child_count() - buttons.size()) as Button).grab_focus.call_deferred()


func _open_settings() -> void:
	_settings.open()
