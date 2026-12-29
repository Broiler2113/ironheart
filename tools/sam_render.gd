extends SceneTree
## Speaks beforehand every radio line that may not come late (CommsEvent.file), and writes the reader's dictionary (spec v2.6 2.5):
##
##   godot --headless --path . --script tools/sam_render.gd            what changed
##   godot --headless --path . --script tools/sam_render.gd -- --all   everything anew
##
## Writes data/voice/lexicon.txt (the words the lines use, out of
## assets/_source/voice/cmudict.dict), assets/audio/voice/lines/*.ogg (by
## ffmpeg) and assets/audio/voice/lines.json: each file's text, sounds, knobs
## and length. Import afterwards. Fails on a line that comes out empty or
## longer than MOST seconds.

const DICT: String = "res://assets/_source/voice/cmudict.dict"
const REPORT: String = "res://assets/audio/voice/lines.json"
const MOST: float = 12.0
const HEAD: String = """; The words of the radio lines and their sounds, out of the CMU Pronouncing Dictionary
; (BSD-2-Clause, copyright 1993-2015 Carnegie Mellon University; notice in docs/LICENSE_EXCEPTIONS.md).
; Written by tools/sam_render.gd.
"""
## What the game fills into lines, beside what the .tres files hold.
const MORE: String = """zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen
nineteen twenty thirty forty fifty sixty seventy eighty ninety hundred thousand percent point minus
a b c d e f g h i j k l m n o p q r s t u v w x y z left right arm leg legs head jaw tail core plate armor wing wings neck claw horn back chest
torso reactor cockpit sensors kinetic explosives plasma fire shock rounds acid your fists falcon hammer battery wasp"""


func _initialize() -> void:
	var cfg := load(CommsConfig.PATH) as CommsConfig
	_lexicon(cfg)
	var all: bool = "--all" in OS.get_cmdline_user_args()
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REPORT)) if FileAccess.file_exists(REPORT) else {}
	var report: Dictionary = {}
	var bad: int = 0
	var made: int = 0
	var sum: float = 0.0
	for b: CommsBank in cfg.banks:
		for e: CommsEvent in b.events:
			for l: CommsLine in e.lines:
				var path: String = e.file(l)
				if path == "":
					continue
				var v: VoiceConfig = VoiceConfig.get_config()
				var mood: ReactionProfile = v.reaction(e.mood(l))
				var sounds: String = l.phonetic if l.phonetic != "" else SamReciter.sounds(l.text)
				var knobs: Vector4i = v.knobs(v.voice(e.who(l)), mood, e.urgency_min)
				var bends: Dictionary = mood.bends(e.urgency_min)
				var row: Dictionary = {"key": SamSynth.key(sounds, knobs, bends), "text": l.text, "sounds": sounds, "voice": e.who(l), "reaction": mood.id,
					"knobs": [knobs.x, knobs.y, knobs.z, knobs.w], "seconds": snappedf(SamSynth.length(sounds, knobs, bends), 0.01), "synth": SamSynth.VERSION}
				report[path.get_file()] = row
				sum += float(row["seconds"])
				if not all and FileAccess.file_exists(path) and int((old.get(path.get_file(), {}) as Dictionary).get("key", 0)) == int(row["key"]):
					continue
				made += 1
				if not _write(SamSynth.speak(sounds, knobs, bends), path) or float(row["seconds"]) > MOST:
					bad += 1
					printerr("%s: %.1f s, \"%s\"" % [path.get_file(), row["seconds"], l.text])
	for f: String in DirAccess.get_files_at(CommsEvent.FILES):
		if not report.has(f.trim_suffix(".import")):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(CommsEvent.FILES.path_join(f)))
	var out := FileAccess.open(REPORT, FileAccess.WRITE)
	out.store_string(JSON.stringify(report, "  ", true) + "\n")
	print("%d lines, %.0f s of speech, %d spoken anew, %d failed" % [report.size(), sum, made, bad])
	quit(1 if bad else 0)


func _write(take: AudioStreamWAV, path: String) -> bool:
	if take.get_length() < 0.2:
		return false
	var wav: String = OS.get_cache_dir().path_join("sam_take.wav")
	take.save_to_wav(wav)
	return OS.execute("ffmpeg", ["-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "3", "-bitexact", ProjectSettings.globalize_path(path)]) == 0


## The words of every line and of what may be filled in, with their sounds.
func _lexicon(cfg: CommsConfig) -> void:
	var words: Dictionary[String, bool] = {}
	var token := RegEx.create_from_string("[a-z][a-z']*")
	var texts: PackedStringArray = [MORE]
	for b: CommsBank in cfg.banks:
		for e: CommsEvent in b.events:
			for l: CommsLine in e.lines:
				texts.append_array([l.text, l.short])
	texts.append("dawn day dusk night spring summer autumn winter")
	# Not by class name: those scripts want the autoloads, which this one is compiled before.
	for w: Resource in load("res://data/weather/weather_table.tres").get("weathers"):
		texts.append(str(w.get("display_name")))
	for s: Resource in load("res://data/items/item_catalog.tres").get("supports"):
		texts.append(str(s.get("display_name")))
	texts.append(" ".join(load("res://scripts/enemy_mech/rival_state.gd").get("CALLSIGNS")))
	for f: String in DirAccess.get_files_at("res://data/monster/apex"):
		var a: Resource = load("res://data/monster/apex/" + f)
		texts.append(str(a.get("intro_line")))
		texts.append_array(a.get("phase_lines"))
	for t: String in texts:
		for m: RegExMatch in token.search_all(t.to_lower()):
			words[m.get_string()] = true
	var found: PackedStringArray = []
	for l: String in FileAccess.get_file_as_string(DICT).split("\n", false):
		var gap: int = l.find(" ")
		if words.has(l.left(gap)):
			found.append(l.get_slice("#", 0).strip_edges())
			words.erase(l.left(gap))
	found.sort()
	var out := FileAccess.open(SamReciter.LEXICON, FileAccess.WRITE)
	out.store_string(HEAD + "\n".join(found) + "\n")
	out.close()
	var ours: Dictionary = VoiceConfig.get_config().words
	print("%d words; not in the dictionary: %s" % [found.size(), ", ".join(words.keys().filter(func(w: String) -> bool: return not ours.has(w)))])
