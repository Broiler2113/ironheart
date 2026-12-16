extends SceneTree
## Binds mastered A3 SFX WAV files from assets/_review/a3_sfx_index.json into
## data/audio/sound_bank.tres (setting SoundEvent.stream and SoundEvent.variants)
## and updates data/content_slots.json to mark all bound SFX slots as "real".

const BANK_PATH: String = "res://data/audio/sound_bank.tres"
const INDEX_PATH: String = "res://assets/_review/a3_sfx_index.json"
const SLOTS_PATH: String = "res://data/content_slots.json"


func _initialize() -> void:
	var bank: SoundBank = load(BANK_PATH) as SoundBank
	if bank == null:
		printerr("bind_a3_audio: failed to load ", BANK_PATH)
		quit(1)
		return
	var idx_raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(INDEX_PATH))
	if not (idx_raw is Dictionary):
		printerr("bind_a3_audio: failed to parse ", INDEX_PATH)
		quit(1)
		return
	var idx: Dictionary = idx_raw as Dictionary
	var bound_events: int = 0
	var multi_events: int = 0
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
				if st is AudioStreamWAV:
					var wav: AudioStreamWAV = st as AudioStreamWAV
					if ev.loop:
						wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				loaded.append(st)
		if loaded.is_empty():
			printerr("bind_a3_audio: no AudioStream loaded for ", eid)
			continue
		ev.stream = loaded[0]
		if loaded.size() >= 2:
			ev.variants = loaded
			multi_events += 1
		else:
			ev.variants = []
		primary_paths["sfx." + eid] = "res://" + str(paths[0])
		# Derive category pack manifest id from path assets/audio/sfx/<cat>/...
		var parts: PackedStringArray = str(paths[0]).split("/")
		if parts.size() >= 5:
			manifest_map["sfx." + eid] = "authored_sfx_" + parts[3]
		bound_events += 1

	bank.max_sfx_voices = 48
	var err: Error = ResourceSaver.save(bank, BANK_PATH)
	if err != OK:
		printerr("bind_a3_audio: failed to save sound_bank.tres err=", err)
		quit(1)
		return

	# Update data/content_slots.json
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SLOTS_PATH)) as Dictionary
	var slots: Array = doc.get("slots", []) as Array
	for s_v: Variant in slots:
		var s: Dictionary = s_v as Dictionary
		var sid: String = str(s.get("slot_id", ""))
		if primary_paths.has(sid):
			s["status"] = "real"
			s["path"] = str(primary_paths[sid])
			var mid: String = str(manifest_map.get(sid, ""))
			if mid != "":
				s["manifest_ids"] = [mid]
	var f: FileAccess = FileAccess.open(SLOTS_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc, "  ") + "\n")
	f.close()

	print("bind_a3_audio: bound %d SFX events (%d multi-variant) into sound_bank.tres" % [bound_events, multi_events])
	quit(0)
