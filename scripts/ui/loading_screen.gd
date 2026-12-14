class_name LoadingScreen
extends CanvasLayer
## Full-screen "LOADING" card over everything: shown from the main menu's
## Start until the fight has drawn a few frames (shaders compile on the
## first ones, and VfxManager.prewarm fires every effect once behind it).


func _ready() -> void:
	layer = 128
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.025, 0.03)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var label := Label.new()
	label.text = "LOADING"
	label.add_theme_font_size_override(&"font_size", 32)
	label.add_theme_color_override(&"font_color", Color(0.55, 1.0, 0.75))
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(label)
