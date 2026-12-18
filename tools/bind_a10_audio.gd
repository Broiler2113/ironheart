extends SceneTree
## Binds mastered A10 music, stingers, ambience, and retro radio comms from
## assets/_review/a10_audio_index.json into data/audio/sound_bank.tres and
## marks all 13 A10 slots as "real" in data/content_slots.json.

const BANK_PATH: String = "res://data/audio/sound_bank.tres"
const INDEX_PATH: String = "res://assets/_review/a10_audio_index.json"
const SLOTS_PATH: String = "res://data/content_slots.json"


func _manifest_for(eid: String) -> String:
	if eid.begins_with("music_") or eid.begins_with("stinger_"):
		return "authored_music_stems"
	if eid == "radio_static":
		return "authored_radio_comms"
	return "authored_ambience_beds"


func _initialize() -> void:
	var bank: SoundBank = load(BANK_PATH) as SoundBank
	if bank == null:
		printerr("bind_a10_audio: failed to load ", BANK_PATH)
		quit(1)
		return
	var idx_raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(INDEX_PATH))
	if not (idx_raw is Dictionary):
		printerr("bind_a10_audio: failed to parse ", INDEX_PATH)
		quit(1)
		return
	var idx: Dictionary = idx_raw as Dictionary
	var bound_events: int = 0
	var primary_paths: Dictionary = {}
	var manifest_map: Dictionary = {}

	for ev: SoundEvent in bank.events:
		var eid: String = String(ev.id)
		if not idx.has(eid):
			continue
		var paths: Array = idx[eid] as Array
		var loaded: Array[AudioStream] = []
		for rp: Variant in paths:
			var full: String = "res://" + str(rp)
			var st: AudioStream = load(full) as AudioStream
			if st != null:
				if st is AudioStreamOggVorbis and ev.loop:
					(st as AudioStreamOggVorbis).loop = true
				elif st is AudioStreamWAV and ev.loop:
					(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
				loaded.append(st)
		if loaded.is_empty():
			printerr("bind_a10_audio: no AudioStream loaded for ", eid)
			continue
		ev.stream = loaded[0]
		if loaded.size() >= 2:
			ev.variants = loaded
		else:
			ev.variants = []
		if eid.begins_with("music_"):
			ev.loop_len = 16.0
		primary_paths["sfx." + eid] = "res://" + str(paths[0])
		manifest_map["sfx." + eid] = _manifest_for(eid)
		bound_events += 1

	var err: Error = ResourceSaver.save(bank, BANK_PATH)
	if err != OK:
		printerr("bind_a10_audio: failed to save sound_bank.tres err=", err)
		quit(1)
		return

	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SLOTS_PATH)) as Dictionary
	var slots: Array = doc.get("slots", []) as Array
	for s_v: Variant in slots:
		var s: Dictionary = s_v as Dictionary
		var sid: String = str(s.get("slot_id", ""))
		if primary_paths.has(sid):
			s["status"] = "real"
			s["path"] = str(primary_paths[sid])
			s["manifest_ids"] = [str(manifest_map[sid])]
	var f: FileAccess = FileAccess.open(SLOTS_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc, "  ") + "\n")
	f.close()

	print("bind_a10_audio: bound %d A10 audio events into sound_bank.tres" % bound_events)
	quit(0)
