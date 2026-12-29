extends GutTest
## SAM's voice (spec v2.6 2.7): knobs, reactions, the reader, the rendered takes, the device.

const REPORT: String = "res://assets/audio/voice/lines.json"

var _cfg: VoiceConfig


func before_each() -> void:
	_cfg = VoiceConfig.get_config()
	Settings.comms_voice = true


func after_each() -> void:
	Voice.stop()
	Settings.comms_voice = true


func test_knobs_add_up_clamp_and_vary_alike() -> void:
	var v: VoiceProfile = _cfg.voice(&"operator")
	var r := ReactionProfile.new()
	r.knobs = Vector4i(10, -8, 4, 400)
	assert_eq(_cfg.knobs(v, r, 0.0), v.knobs, "no urgency, no reaction")
	var full: Vector4i = _cfg.knobs(v, r, 1.0)
	assert_eq(full.x, v.knobs.x + 10)
	assert_eq(full.w, 255, "a knob stays within 1 to 255")
	assert_between(_cfg.knobs(v, r, 0.5).x, v.knobs.x, full.x, "half the urgency is part of the way")
	assert_eq(_cfg.knobs(v, r, 1.0, 3), _cfg.knobs(v, r, 1.0, 3), "a variation is always the same one")
	var differs: bool = false
	for i: int in range(1, 6):
		var k: Vector4i = _cfg.knobs(v, r, 1.0, i)
		differs = differs or k != full
		assert_lte(absi(k.x - full.x), _cfg.vary.x)
		assert_lte(absi(k.y - full.y), _cfg.vary.y)
	assert_true(differs, "a line said again sounds a little different")


func test_a_take_is_the_same_every_time_and_on_any_thread() -> void:
	var said: String = SamReciter.sounds("Ironheart, it is charging. Get out of the way!")
	var knobs := Vector4i(72, 64, 128, 128)
	var bends: Dictionary = _cfg.reaction(&"alert").bends(1.0)
	var one: AudioStreamWAV = SamSynth.speak(said, knobs, bends)
	assert_eq(SamSynth.key(said, knobs, bends), SamSynth.key(said, knobs, _cfg.reaction(&"alert").bends(1.0)))
	assert_ne(SamSynth.key(said, knobs, bends), SamSynth.key(said, knobs + Vector4i(1, 0, 0, 0), bends))
	var out: Array[AudioStreamWAV] = []
	out.resize(8)
	var group: int = WorkerThreadPool.add_group_task(func(i: int) -> void: out[i] = SamSynth.speak(said, knobs, bends), out.size())
	WorkerThreadPool.wait_for_group_task_completion(group)
	for w: AudioStreamWAV in out:
		assert_true(w.data == one.data, "same words, same take")
	assert_almost_eq(one.get_length(), SamSynth.length(said, knobs, bends), 0.05, "its length is known beforehand")


func test_numbers_and_codes_are_read_out() -> void:
	assert_eq(" ".join(SamReciter.number("409")), "four hundred nine")
	assert_eq(" ".join(SamReciter.number("1250")), "one thousand two hundred fifty")
	assert_eq(" ".join(SamReciter.number("09")), "zero nine")
	assert_eq(SamReciter.sounds("in 350 meters"), SamReciter.sounds("in three hundred fifty meters"))
	assert_ne(SamReciter.sounds("Vorghuul"), "", "a word nobody wrote down is spelled out")


func test_every_mood_of_every_voice_speaks_fast_enough() -> void:
	var said: String = SamReciter.sounds("Warning. Hostile contact in four hundred meters. Brace for impact, Ironheart.")
	var most: float = 0.0
	for v: VoiceProfile in _cfg.voices:
		for r: ReactionProfile in _cfg.reactions:
			var t0: int = Time.get_ticks_usec()
			var w: AudioStreamWAV = SamSynth.speak(said, _cfg.knobs(v, r, 1.0), r.bends(1.0))
			most = maxf(most, (Time.get_ticks_usec() - t0) / 1000.0)
			assert_between(w.get_length(), 1.0, 14.0, "%s, %s" % [v.id, r.id])
	assert_lt(most, 150.0, "ms for one line (spec 2.5)")


func test_rendered_takes_are_what_the_lines_say_now() -> void:
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REPORT))
	var n: int = 0
	for b: CommsBank in (load(CommsConfig.PATH) as CommsConfig).banks:
		for e: CommsEvent in b.events:
			for l: CommsLine in e.lines:
				var file: String = e.file(l)
				if file == "":
					continue
				n += 1
				assert_true(ResourceLoader.exists(file), file)
				var mood: ReactionProfile = _cfg.reaction(e.mood(l))
				var sounds: String = l.phonetic if l.phonetic != "" else SamReciter.sounds(l.text)
				var key: int = SamSynth.key(sounds, _cfg.knobs(_cfg.voice(e.who(l)), mood, e.urgency_min), mood.bends(e.urgency_min))
				assert_eq(int((report.get(file.get_file(), {}) as Dictionary).get("key", 0)), key, "%s is old: run tools/sam_render.gd" % file.get_file())
	assert_eq(report.size(), n, "no take without a line")


func test_the_device_speaks_keeps_and_can_be_switched_off() -> void:
	var long: float = Voice.speak(&"operator", "Contact, bearing two seven zero.", &"info")
	assert_gt(long, 1.0)
	assert_true(Voice.speaking())
	await wait_until(func() -> bool: return Voice._player.playing, 2.0)
	assert_true(Voice._player.playing, "the worker's line is heard")
	assert_eq(Voice._player.bus, &"Radio")
	assert_eq(Voice._kept.size() > 0, true, "and kept")
	Voice.stop()
	assert_false(Voice.speaking())
	Settings.comms_voice = false
	assert_almost_eq(Voice.speak(&"operator", "Contact, bearing two seven zero.", &"info"), long, 0.01, "the subtitle still knows how long to stay")
	assert_false(Voice.speaking(), "voices off: nobody speaks")
