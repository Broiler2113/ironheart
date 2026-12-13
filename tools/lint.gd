extends SceneTree
## Loads every script, scene and resource outside addons/ so that parse
## errors (warnings are elevated to errors in project.godot) and broken
## references are printed. Exit code 1 if anything failed to load.

const ROOTS: Array[String] = ["res://autoload", "res://scripts", "res://scenes", "res://data", "res://tests", "res://tools"]
const EXTS: Array[String] = ["gd", "tscn", "tres"]


# Runs in _initialize (not _init) so autoload names are registered first.
func _initialize() -> void:
	var failed: int = 0
	var count: int = 0
	for base: String in ROOTS:
		for path: String in _collect(base):
			count += 1
			var res: Resource = ResourceLoader.load(path)
			if res == null or (res is Script and not (res as Script).can_instantiate()):
				failed += 1
				printerr("LINT: failed to load ", path)
	print("lint: ", count, " files, ", failed, " failed")
	quit(1 if failed > 0 else 0)


func _collect(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for f: String in dir.get_files():
		if f.get_extension() in EXTS:
			out.append(dir_path.path_join(f))
	for d: String in dir.get_directories():
		out.append_array(_collect(dir_path.path_join(d)))
	return out
