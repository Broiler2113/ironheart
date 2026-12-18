extends GutTest
## Project rules from spec v2: no time scaling anywhere in game code (section
## 1: no slow motion, bullet time or hit-stop), and no global random calls
## (section 2: gameplay draws from RunRng's seeded streams).

const DIRS: Array[String] = ["res://scripts", "res://autoload"]


func _files(dir: String, out: Array[String]) -> void:
	for f: String in DirAccess.get_files_at(dir):
		out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		_files(dir.path_join(d), out)


func _all_files() -> Array[String]:
	var out: Array[String] = []
	for d: String in DIRS:
		_files(d, out)
	return out


func test_no_time_scale() -> void:
	var hits: Array[String] = []
	var hitstop_re := RegEx.create_from_string("(?i)(func\\s+hit_?stop|class_name\\s+HitStop|hit_?stop\\s*\\()")
	for f: String in _all_files():
		var txt: String = FileAccess.get_file_as_string(f)
		if txt.contains("time_scale"):
			hits.append(f)
		if f.ends_with(".gd") and hitstop_re.search(txt):
			hits.append("hitstop:" + f)
	assert_gt(_all_files().size(), 100, "the scan sees the project")
	assert_eq(hits.size(), 0, "forbidden time_scale or hit-stop in: " + ", ".join(hits))


func test_no_global_random_calls() -> void:
	var re := RegEx.create_from_string("(?<![\\w.])(randf|randi|randf_range|randi_range|randfn|randomize|seed)\\(")
	var hits: Array[String] = []
	for f: String in _all_files():
		if not f.ends_with(".gd"):
			continue
		var lines: PackedStringArray = FileAccess.get_file_as_string(f).split("\n")
		for i: int in lines.size():
			if re.search(lines[i]):
				hits.append("%s:%d" % [f, i + 1])
	assert_eq(hits.size(), 0, "global random calls (use RunRng): " + ", ".join(hits))
