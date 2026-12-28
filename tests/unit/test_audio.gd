extends GutTest
## AudioManager (spec 10.3, M10): the buses exist and route as specified,
## every named event has a non-silent sound and plays without errors, the
## names the game asks for exist, glass damage opens the External low-pass,
## the music layers follow the phases, size scales volume and pitch, and
## the weather drives rain on the hull and thunder (spec v2 M10).

const BUSES: Dictionary = {"Music": "Master", "SFX": "Master", "Cockpit": "SFX", "External": "SFX", "Voice": "Master", "UI": "Master"}


func after_each() -> void:
	AudioManager.stop_all()
	for p: AudioStreamPlayer3D in AudioManager._pool_3d:
		p.stop()
	AudioManager.set_glass_damage(0.0)
	GameState.reset_fight()
	WeatherManager.rain = 0.0
	WeatherManager.storm = 0.0


func test_buses_route_as_specified() -> void:
	for bus: String in BUSES:
		var idx: int = AudioServer.get_bus_index(bus)
		assert_gt(idx, 0, bus)
		assert_eq(String(AudioServer.get_bus_send(idx)), BUSES[bus], "%s sends to %s" % [bus, BUSES[bus]])
	assert_true(AudioServer.get_bus_effect(AudioServer.get_bus_index(&"External"), 0) is AudioEffectLowPassFilter)
	assert_true(AudioServer.get_bus_effect(AudioServer.get_bus_index(&"External"), 1) is AudioEffectReverb)


func test_every_event_plays() -> void:
	AudioManager._last.clear()  # what other tests played a moment ago
	var ids: Array[StringName] = AudioManager.event_ids()
	assert_gt(ids.size(), 60)
	for id: StringName in ids:
		var ev: SoundEvent = _event(id)
		var s: AudioStream = AudioManager.stream(id)
		assert_not_null(s, String(id))
		if s is AudioStreamWAV:
			var data: PackedByteArray = (s as AudioStreamWAV).data
			var peak: int = 0
			for i: int in range(0, data.size(), 2):
				peak = maxi(peak, absi(data.decode_s16(i)))
			assert_gt(peak, 20000, "%s is not silent" % id)
		if ev.loop:
			assert_true(s.loop if s is AudioStreamOggVorbis else (s as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "%s loops" % id)
			AudioManager.loop(id, 1.0)
			assert_true(AudioManager.is_looping(id), "%s looping" % id)
			AudioManager.loop(id, 0.0)
			continue
		var p: Node = null
		if ev.bus == &"External":
			p = AudioManager.play_3d(id, Vector3(0.0, 0.0, -20.0))
		else:
			p = AudioManager.play(id)
		assert_not_null(p, String(id))
		if p:
			assert_true(bool(p.get(&"playing")), "%s playing" % id)
			assert_eq(p.get(&"stream"), s, "%s stream" % id)
			assert_eq(p.get(&"bus"), ev.bus, "%s bus" % id)
			p.call(&"stop")  # filler gets no player once all are taken


func test_glass_and_rubble_never_cut_a_roar_off() -> void:
	# User report: the roar was gone. In one fight 1,638 of 2,480 sounds were
	# thrown out for the next pane or stone.
	var flood := func() -> void:
		for i: int in 200:
			for id: StringName in [&"glass_burst", &"debris_impact", &"building_crack", &"hit_building", &"debris_small"]:
				AudioManager._last.clear()
				AudioManager.play_3d(id, Vector3(i, 0.0, -40.0))
	flood.call()
	for id: StringName in [&"roar", &"stomp", &"explosion", &"monster_footstep"]:
		var p: AudioStreamPlayer3D = AudioManager.play_3d(id, Vector3(0.0, 0.0, -60.0))
		assert_not_null(p, "%s finds a voice" % id)
		flood.call()
		assert_true(p.playing and StringName(p.get_meta(&"ev_id")) == id, "%s is still heard" % id)


func test_every_arm_weapon_is_heard() -> void:
	for f: String in DirAccess.get_files_at("res://data/mech"):
		if not f.begins_with("weapon_stats_"):
			continue
		var w := load("res://data/mech/" + f) as WeaponStats
		if w.projectile_speed > 0.0 and w.salvo_max == 0:
			assert_true(AudioManager.has_event(StringName("weapon_%s" % w.id)) or w.spin_up > 0.0, "%s is silent" % w.id)


func test_what_lands_or_goes_off_hits_at_once() -> void:
	for id: StringName in [&"stomp", &"monster_footstep", &"monster_landed", &"explosion", &"hazard_explosion", &"weapon_siege_cannon", &"air_slam"]:
		for s: AudioStreamWAV in _event(id).variants if not _event(id).variants.is_empty() else [AudioManager.stream(id)]:
			var data: PackedByteArray = s.data
			var step: int = roundi(s.mix_rate * 0.02) * (4 if s.stereo else 2)  # bytes in 20 ms
			var loud: Array[float] = []
			for at: int in range(0, data.size() - step, step):
				var sum: float = 0.0
				for i: int in range(at, at + step, 8):
					sum += pow(float(data.decode_s16(i)), 2.0)
				loud.append(sum)
			var top: float = loud.max()
			assert_lt(loud.find_custom(func(v: float) -> bool: return v > top * 0.4), 6, "%s hits within .12 s" % s.resource_path.get_file())


func test_game_names_exist() -> void:
	var dir: String = "res://data/monster/attacks/"
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".tres"):
			var a: AttackStats = load(dir + f) as AttackStats
			assert_true(AudioManager.has_event(a.id), "attack sound %s" % a.id)
			assert_true(AudioManager.has_event(a.telegraph_sfx), "telegraph sound %s" % a.telegraph_sfx)
	for id: StringName in [&"weapon_missile", &"weapon_plasma", &"weapon_melee", &"weapon_punch", &"hit_armor", &"hit_flesh",
			&"hit_weak", &"hit_building", &"monster_roar", &"building_collapse", &"debris_whistle", &"debris_impact",
			&"debris_small", &"hazard_explosion", &"wiper", &"wind_loop"]:
		assert_true(AudioManager.has_event(id), String(id))
	for id: StringName in MechAudio.LOOPS + AudioManager.MUSIC + AudioManager.AMBIENT:
		assert_true(AudioManager.has_event(id), String(id))


func test_glass_damage_opens_low_pass() -> void:
	var bank: SoundBank = AudioManager.bank
	AudioManager._concussion_left = 0.0  # of a blast in an earlier test
	AudioManager.set_glass_damage(0.0)
	assert_almost_eq(AudioManager.external_cutoff(), bank.muffled_cutoff_hz, 1.0)
	var glass := GlassState.new()
	glass.impact(Vector2(0.3, 0.4), 0.6)
	glass.impact(Vector2(0.7, 0.5), 0.8)
	assert_gt(glass.damage(), 0.0)
	AudioManager.set_glass_damage(glass.damage())
	var cracked: float = AudioManager.external_cutoff()
	assert_gt(cracked, bank.muffled_cutoff_hz)
	assert_lt(cracked, bank.open_cutoff_hz)
	for i: int in GlassState.MAX_CRACKS:
		glass.impact(Vector2(0.1 + 0.1 * i, 0.5), 1.0)
	AudioManager.set_glass_damage(glass.damage())
	assert_almost_eq(AudioManager.external_cutoff(), bank.open_cutoff_hz, 1.0)


func test_music_follows_phases() -> void:
	var levels: Array[Vector3] = AudioManager.bank.music_levels
	AudioManager.set_music(0)
	assert_eq(AudioManager.music_target(), levels[0])
	assert_eq(AudioManager.music_target().y, 0.0, "calm: no percussion")
	for phase: int in range(1, 5):
		AudioManager.set_music(phase)
		assert_eq(AudioManager.music_target(), levels[phase])
	AudioManager.set_music(1)
	var early: Vector3 = AudioManager.music_target()
	AudioManager.set_music(4)
	assert_gt(AudioManager.music_target().z, early.z, "full layer comes in late")
	await wait_seconds(0.5)
	assert_gt(AudioManager.music_levels().length(), 0.0, "fading in")
	AudioManager.set_music(-1)
	assert_eq(AudioManager.music_target(), Vector3.ZERO)


func test_size_scales_volume_and_pitch() -> void:
	var big: AudioStreamPlayer3D = AudioManager.play_3d(&"debris_impact", Vector3.ZERO, 80.0)
	var small: AudioStreamPlayer3D = AudioManager.play_3d(&"debris_impact", Vector3.ZERO, 20.0)
	assert_gt(big.volume_db, small.volume_db)
	assert_lt(big.pitch_scale, small.pitch_scale)
	assert_null(AudioManager.play_3d(&"monster_pain", Vector3.ZERO, 5.0), "chip damage stays silent")


func test_what_repeats_never_sounds_the_same() -> void:
	for id: StringName in [&"mech_footstep", &"monster_footstep", &"weapon_autocannon", &"weapon_burst_rifle", &"weapon_punch",
			&"hit_flesh", &"hit_armor", &"mech_hit", &"glass_splat", &"shield_block", &"explosion", &"debris_impact"]:
		var takes := AudioManager.stream(id) as AudioStreamRandomizer
		assert_gte(takes.streams_count, 6, "%s takes" % id)
		assert_eq(takes.playback_mode, AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS, String(id))
		assert_gt(_event(id).pitch_jitter * _event(id).volume_jitter, 0.0, String(id))
	var a: AudioStreamPlayer3D = AudioManager.play_3d(&"debris_impact", Vector3.ZERO, 40.0)
	var b: AudioStreamPlayer3D = AudioManager.play_3d(&"debris_impact", Vector3.ZERO, 40.0)
	assert_ne(a.volume_db, b.volume_db)
	assert_ne(a.pitch_scale, b.pitch_scale)


func _event(id: StringName) -> SoundEvent:
	for ev: SoundEvent in AudioManager.bank.events:
		if ev.id == id:
			return ev
	return null


func test_weather_drives_rain_and_thunder() -> void:
	AudioManager.set_ambience(true)
	AudioManager._timers[&"thunder"] = 0.5
	AudioManager._last.erase(&"thunder")
	AudioManager._update_ambience(10.0)
	assert_false(AudioManager.is_looping(&"rain_hull"), "dry: no rain")
	assert_false(AudioManager._last.has(&"thunder"), "calm: no thunder however long")
	WeatherManager.rain = 0.8
	WeatherManager.storm = 1.0
	AudioManager._update_ambience(1.0)
	assert_true(AudioManager.is_looping(&"rain_hull"))
	assert_true(AudioManager._last.has(&"thunder"), "storm: thunder")
	var r: Vector2 = AudioManager.bank.thunder_interval
	assert_between(float(AudioManager._timers[&"thunder"]), r.x, r.y)
