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


## Spec v2.3 2.2: every per-frame callback reports to PerfProbe, so the perf
## scenes and the F3 budget view see every system (dev tools excepted).
func test_per_frame_callbacks_report_to_perf_probe() -> void:
	var re := RegEx.create_from_string("\\nfunc (_process|_physics_process|_draw)\\(.*\\n\\tvar probe_t0: int = PerfProbe.start\\(\\)|\\nfunc (_process|_physics_process|_draw)\\(")
	var bad: Array[String] = []
	for f: String in _all_files():
		if not f.ends_with(".gd") or f.contains("/dev/") or f.contains("/lookdev/") or f.ends_with("debug_overlay.gd") or f.ends_with("target_dummy.gd"):
			continue
		for m: RegExMatch in re.search_all(FileAccess.get_file_as_string(f)):
			if not m.get_string().contains("PerfProbe"):
				bad.append("%s %s" % [f.get_file(), m.get_string(2)])
	assert_eq(bad.size(), 0, "per-frame callbacks without PerfProbe: " + ", ".join(bad))


## Spec v2.3 1 / 3.4: the Small class, the hive plan and its brood swarm
## (the minion and swarm primitives) are gone from code, data and tests.
func test_no_removed_size_classes_or_swarms() -> void:
	var re := RegEx.create_from_string("(?i)\\bhive\\b|brood|&\"small\"|&\"medium\"|size_small|size_medium|evade_interval")
	var hits: Array[String] = []
	var files: Array[String] = _all_files()
	_files("res://data", files)
	_files("res://tests", files)
	for f: String in files:
		if f.get_extension() not in ["gd", "tres", "tscn", "json"] or f.ends_with("test_rules.gd"):
			continue
		var lines: PackedStringArray = FileAccess.get_file_as_string(f).split("\n")
		for i: int in lines.size():
			if re.search(lines[i]):
				hits.append("%s:%d" % [f, i + 1])
	assert_false(BodyPlan.Style.has("HIVE"))
	assert_eq(hits.size(), 0, "removed size class or swarm content: " + ", ".join(hits.slice(0, 20)))
