class_name CreditsMenu
extends Control
## In-game Credits & Third-Party Attributions overlay (Asset Spec 4.3, 13 A1/A12).
## Reads data/art/credits.json generated from assets/ASSET_MANIFEST.json by
## tools/gen_credits.py and displays required attributions (SIL OFL, CC-BY) and
## CC0 acknowledgments in the retro-industrial UI theme.

signal closed

const CREDITS_PATH: String = "res://data/art/credits.json"

var _text: RichTextLabel = null
var _close_btn: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.024, 0.028, 0.94)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(880.0, 620.0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 28)
	margin.add_theme_constant_override(&"margin_right", 28)
	margin.add_theme_constant_override(&"margin_top", 22)
	margin.add_theme_constant_override(&"margin_bottom", 22)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 12)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "CREDITS & ASSET ATTRIBUTIONS"
	title.add_theme_font_size_override(&"font_size", 32)
	vbox.add_child(title)

	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = false
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_text)

	_close_btn = Button.new()
	_close_btn.text = "CLOSE [ESC]"
	_close_btn.custom_minimum_size = Vector2(200.0, 42.0)
	_close_btn.pressed.connect(close)
	vbox.add_child(_close_btn)

	refresh()


func open() -> void:
	refresh()
	visible = true
	if _close_btn:
		_close_btn.grab_focus.call_deferred()


func close() -> void:
	visible = false
	closed.emit()


func refresh() -> void:
	if _text == null:
		return
	var lines: PackedStringArray = [
		"[color=#ffb000][b]IRONHEART[/b][/color] — Built with Godot 4.8 (GDScript).",
		"Third-party assets below are generated directly from [code]assets/ASSET_MANIFEST.json[/code].",
		"",
	]
	if FileAccess.file_exists(CREDITS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CREDITS_PATH))
		if parsed is Dictionary:
			var d: Dictionary = parsed as Dictionary
			var attr: Array = d.get("attributed", []) as Array
			var cc0: Array = d.get("cc0", []) as Array
			lines.append("[color=#ffb000][b]REQUIRED ATTRIBUTIONS (SIL OFL / CC-BY)[/b][/color]")
			if attr.is_empty():
				lines.append("  (None)")
			else:
				for item: Variant in attr:
					var e: Dictionary = item as Dictionary
					lines.append("  • [b]%s[/b] (%s) — %s | %s | %s" % [
						str(e.get("name", "")), str(e.get("type", "")),
						str(e.get("author", "")), str(e.get("license", "")),
						str(e.get("source_name", ""))])
			lines.append("")
			lines.append("[color=#6beea0][b]PUBLIC DOMAIN / CC0 ACKNOWLEDGMENTS[/b][/color]")
			if cc0.is_empty():
				lines.append("  (None)")
			else:
				for item: Variant in cc0:
					var e: Dictionary = item as Dictionary
					lines.append("  • [b]%s[/b] (%s) — %s | %s | %s" % [
						str(e.get("name", "")), str(e.get("type", "")),
						str(e.get("author", "")), str(e.get("license", "")),
						str(e.get("source_name", ""))])
	_text.text = "\n".join(lines)
