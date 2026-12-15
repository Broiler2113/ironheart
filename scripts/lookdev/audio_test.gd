class_name AudioTestScene
extends Control
## Interactive audio review harness (Asset Spec 11): lists every named SoundEvent
## in AudioManager.bank with bus, volume, and trigger buttons so a human reviewer
## can audition SFX, music layers, and ambience directly.

var event_count: int = 0
var _status: Label = null


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.06, 0.07)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 24)
	margin.add_theme_constant_override(&"margin_right", 24)
	margin.add_theme_constant_override(&"margin_top", 20)
	margin.add_theme_constant_override(&"margin_bottom", 20)
	add_child(margin)

	var vbox := VBoxContainer.new()
	margin.add_child(vbox)

	var header := Label.new()
	header.text = "IRONHEART AUDIO REVIEW HARNESS"
	header.add_theme_font_size_override(&"font_size", 28)
	vbox.add_child(header)

	_status = Label.new()
	_status.text = "Click any sound event to audition. ESC to quit."
	vbox.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	var ids: Array[StringName] = AudioManager.event_ids()
	ids.sort()
	event_count = ids.size()
	for id: StringName in ids:
		var btn := Button.new()
		btn.text = String(id)
		btn.pressed.connect(_trigger.bind(id))
		grid.add_child(btn)


func _trigger(id: StringName) -> void:
	AudioManager.play(id)
	if _status:
		_status.text = "Playing: %s" % String(id)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		get_tree().quit()
