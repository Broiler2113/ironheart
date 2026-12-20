class_name MapView
extends Control
## The run map in the hangar (spec v2 5.2): rows bottom to top (the Apex
## Hunt at the top), lanes across, links between. The nodes the run can go
## to next are lit, the path taken is marked, the rest dimmed. Pressing a
## node picks it for the preview.

signal picked(i: int)

const SHORT: PackedStringArray = ["HUNT", "ELITE", "", "DEPOT", "MARKET", "EVENT", "APEX"]
const BUTTON := Vector2(96.0, 26.0)
const LIT := Color(1.0, 0.85, 0.35)
const DONE := Color(0.45, 0.85, 0.55)

var selected: int = -1
var _buttons: Array[Button] = []


func _ready() -> void:
	resized.connect(_layout)


func refresh() -> void:
	for b: Button in _buttons:
		b.queue_free()
	_buttons.clear()
	var m: RunMap = RunState.map
	var choices: PackedInt32Array = RunState.choices()
	for i: int in m.nodes.size():
		var n: RunMap.MapNode = m.nodes[i]
		var b := Button.new()
		var is_rival: bool = RunState.rival != null and RunState.rival.is_node(i)
		var base_lbl: String = SHORT[n.type] if n.type != RunMap.Type.CONTRACT else m.label(i).get_slice(" ", 0).to_upper()
		b.text = base_lbl + (" [R]" if is_rival else "")
		b.custom_minimum_size = BUTTON
		b.size = BUTTON
		b.toggle_mode = true
		b.button_pressed = i == selected
		b.add_theme_font_size_override(&"font_size", 12)
		b.tooltip_text = m.label(i) + (" — RIVAL: " + RunState.rival.callsign if is_rival else "")
		if choices.has(i) or (RunState.pending and RunState.path.back() == i):
			var c: Color = Color(1.0, 0.35, 0.25) if is_rival else LIT
			b.add_theme_color_override(&"font_color", c)
			b.add_theme_color_override(&"font_pressed_color", c)
		elif RunState.path.has(i):
			b.add_theme_color_override(&"font_color", DONE)
			b.add_theme_color_override(&"font_pressed_color", DONE)
		else:
			if is_rival:
				b.add_theme_color_override(&"font_color", Color(1.0, 0.42, 0.32))
			b.modulate.a = 0.5
		b.pressed.connect(func() -> void:
			AudioManager.play(&"ui_click")
			selected = i
			picked.emit(i))
		add_child(b)
		_buttons.append(b)
	_layout()


func center(i: int) -> Vector2:
	var m: RunMap = RunState.map
	var n: RunMap.MapNode = m.nodes[i]
	var row_h: float = size.y / maxf(m.rows.size(), 1.0)
	return Vector2(160.0 + (size.x - 160.0) * (n.lane + 0.5) / RunMapConfig.get_config().lanes, size.y - row_h * (n.row + 0.5))


func _layout() -> void:
	for i: int in _buttons.size():
		_buttons[i].position = center(i) - BUTTON * 0.5
	queue_redraw()


func _draw() -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_draw()
	PerfProbe.stop(&"map_view.draw", probe_t0)


func _probed_draw() -> void:
	var m: RunMap = RunState.map
	if m == null or _buttons.size() != m.nodes.size():
		return
	var font: Font = get_theme_default_font()
	var cfg := RunMapConfig.get_config()
	var top: int = -1
	for i: int in m.nodes.size():
		var n: RunMap.MapNode = m.nodes[i]
		if n.region != top and n.type != RunMap.Type.APEX:
			top = n.region
			var y: float = center(i).y
			draw_string(font, Vector2(0.0, y - 2.0), "REGION %d" % (n.region + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.85, 0.9))
			draw_string(font, Vector2(0.0, y + 14.0), cfg.region_names[n.region].to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
				Color(0.6, 0.65, 0.7))
			if n.row > 0:
				var sep: float = y + size.y / m.rows.size() * 0.5
				HudDraw.seg(self, Vector2(0.0, sep), Vector2(size.x, sep), 2.0, Color(1.0, 1.0, 1.0, 0.15))
		var walked: int = RunState.path.find(i)
		for j: int in n.next:
			var on_path: bool = walked >= 0 and (RunState.path.find(j) == walked + 1 or RunState.choices().has(j))
			HudDraw.seg(self, center(i), center(j), 3.0 if on_path else 1.5, Color(LIT, 0.8) if on_path else Color(1.0, 1.0, 1.0, 0.18))
	if RunState.path.is_empty():
		for j: int in RunState.choices():
			HudDraw.seg(self, Vector2(center(j).x, size.y), center(j), 3.0, Color(LIT, 0.8))
