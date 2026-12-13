extends Control
## Main menu. (Stub until M11.)


func _ready() -> void:
	var title := Label.new()
	title.text = GameInfo.TITLE
	add_child(title)
