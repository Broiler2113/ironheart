extends SceneTree
## Generates turntable/contact-sheet capture commands or renders look-dev review
## images into assets/_review/ (Asset Spec 10, 11).
## Usage:
##   godot --headless --path . --script res://tools/contact_sheets.gd -- --list
## To render an actual GPU/lavapipe PNG frame, invoke tools/capture.sh on
## scenes/lookdev/lookdev_stage.tscn or scenes/lookdev/style_test.tscn.

const REVIEW_DIR: String = "res://assets/_review"
const MODELS_DIR: String = "res://assets/models"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REVIEW_DIR))
	var glbs: Array[String] = []
	_collect_models(MODELS_DIR, glbs)
	print("contact_sheets: %d glb model(s) discovered under %s" % [glbs.size(), MODELS_DIR])
	for m: String in glbs:
		var base_name: String = m.get_file().get_basename()
		print("  tools/capture.sh res://scenes/lookdev/lookdev_stage.tscn res://assets/_review/%s_turntable.png 30 model:%s" % [base_name, m])
	if glbs.is_empty():
		print("  (No real .glb models ingested yet; use scenes/lookdev/style_test.tscn for A1 look-dev captures.)")
	quit(0)


func _collect_models(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f: String in dir.get_files():
		if f.ends_with(".glb") or f.ends_with(".gltf"):
			out.append(dir_path.path_join(f))
	for d: String in dir.get_directories():
		_collect_models(dir_path.path_join(d), out)
