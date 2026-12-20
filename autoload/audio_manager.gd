extends Node
## Named sound events -> players, bus routing (spec 10.3). The events, their
## asset slots and the mix numbers are in data/audio/sound_bank.tres; an
## event without a stream gets a SoundSynth placeholder, loaded from the
## disk cache or baked on worker threads at startup, loops (music) first
## (or on first use if the workers are not there yet).
## Buses come from default_bus_layout.tres: Cockpit and External feed SFX,
## External is muffled by a low-pass that glass and cockpit damage
## open up. Also runs the looping sounds, the music layers and the city
## ambience, and turns Events into sounds.

const BANK_PATH: String = "res://data/audio/sound_bank.tres"
const POOL_2D: int = 16
const POOL_3D: int = 32
const LOOP_FADE: float = 12.0  ## loop volume change per second (0..1 scale)
const MUSIC: Array[StringName] = [&"music_ambient", &"music_percussion", &"music_full"]
const AMBIENT: Array[StringName] = [&"siren", &"distant_boom", &"monster_growl", &"thunder"]
const AMBIENT_LOOPS: Array[StringName] = [&"wind_loop", &"rain_hull"]
const HEAVY_TELEGRAPHS: Array[StringName] = [
	&"charge", &"stomp", &"core_beam", &"fire_breath", &"roar",
	&"tail_sweep", &"grab", &"thrash", &"wounded_rage",
]

var bank: SoundBank = null
var glass_damage: float = 0.0
var music_phase: int = -1  ## -1 silent, 0 calm, 1..4 the fight phases
var ambience: bool = false

var _events: Dictionary = {}  ## id -> SoundEvent
var _streams: Dictionary = {}  ## id -> AudioStream, shared with the bake threads
var _mutex := Mutex.new()
var _to_bake: Array[SoundEvent] = []
var _task: int = -1
var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _loops: Dictionary = {}  ## id -> AudioStreamPlayer (meta level, target)
var _music: Array[AudioStreamPlayer] = []
var _music_level: Vector3 = Vector3.ZERO
var _last: Dictionary = {}  ## id -> msec it last played
var _warned: Dictionary = {}
var _timers: Dictionary = {}  ## ambient id -> seconds left
var _lowpass: AudioEffectLowPassFilter = null
var _rng := RandomNumberGenerator.new()
var _delayed: Array[Dictionary] = []  ## {id, pos, size, left}
var _duck_db: float = 0.0
var _duck_left: float = 0.0
var _contrast_db: float = 0.0
var _contrast_left: float = 0.0
var _concussion_left: float = 0.0
var _concussion_dur: float = 1.5


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	bank = load(BANK_PATH) as SoundBank
	for ev: SoundEvent in bank.events:
		_events[ev.id] = ev
		if not ev.variants.is_empty():
			_streams[ev.id] = _make_randomizer(ev)
		elif ev.stream:
			_streams[ev.id] = ev.stream
		else:
			_to_bake.append(ev)
	_to_bake.sort_custom(func(a: SoundEvent, b: SoundEvent) -> bool: return a.loop and not b.loop)
	DirAccess.make_dir_recursive_absolute(SoundSynth.CACHE_DIR)
	if not _to_bake.is_empty():
		_task = WorkerThreadPool.add_group_task(_bake, _to_bake.size(), -1, false, "sound bank")
	_lowpass = AudioServer.get_bus_effect(AudioServer.get_bus_index(&"External"), 0) as AudioEffectLowPassFilter
	for i: int in POOL_2D:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool_2d.append(p)
	for i: int in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_pool_3d.append(p)
	for id: StringName in MUSIC:
		var p := AudioStreamPlayer.new()
		p.bus = &"Music"
		add_child(p)
		_music.append(p)
	set_glass_damage(0.0)
	_connect_events()


static func _make_randomizer(ev: SoundEvent) -> AudioStreamRandomizer:
	var rand_s := AudioStreamRandomizer.new()
	rand_s.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	rand_s.random_pitch = 1.0 + clampf(ev.pitch_jitter, 0.0, 0.25)
	rand_s.random_volume_offset_db = 0.8
	for idx: int in ev.variants.size():
		if ev.variants[idx] != null:
			rand_s.add_stream(idx, ev.variants[idx], 1.0)
	return rand_s


func _exit_tree() -> void:
	wait_ready()
	# Players leaving the tree only pause. Stop them and give the mixer a few
	# blocks to free their playbacks, or the engine reports them as leaked.
	for p: Node in get_children():
		p.call(&"stop")
	OS.delay_msec(100)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"audio_manager.process", probe_t0)


func _probed_process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_group_task_completed(_task):
		wait_ready()
	var dt: float = minf(delta, 0.1)
	_update_delayed(dt)
	_update_impact_mix(dt)
	_update_loops(dt)
	_update_music(dt)
	_update_ambience(dt)


# --- events and streams -----------------------------------------------------------

func has_event(id: StringName) -> bool:
	return _events.has(id)


func event_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(_events.keys())
	return out


## Blocks until the startup bake is done.
func wait_ready() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1


## The event's stream: its asset, or the placeholder (baked now if needed).
func stream(id: StringName) -> AudioStream:
	_mutex.lock()
	var s: AudioStream = _streams.get(id)
	_mutex.unlock()
	if s == null and _events.has(id):
		s = SoundSynth.cached(_events[id] as SoundEvent)
		_mutex.lock()
		_streams[id] = s
		_mutex.unlock()
	return s


func _bake(i: int) -> void:
	var ev: SoundEvent = _to_bake[i]
	var wav: AudioStreamWAV = SoundSynth.cached(ev)
	_mutex.lock()
	if not _streams.has(ev.id):
		_streams[ev.id] = wav
	_mutex.unlock()


# --- playing ----------------------------------------------------------------------

## Plays an event without position. size: the physical size behind it
## (blast radius, debris cells, damage...) against the event's size_ref;
## 0 means the reference size.
func play(id: StringName, size: float = 0.0) -> AudioStreamPlayer:
	var ev: SoundEvent = _playable(id, size)
	if ev == null:
		return null
	var p: AudioStreamPlayer = _pool_2d[_pick(_pool_2d)]
	_start(p, ev, size)
	return p


## Plays an event in the world (External bus for world sounds).
func play_3d(id: StringName, pos: Vector3, size: float = 0.0) -> AudioStreamPlayer3D:
	var ev: SoundEvent = _playable(id, size)
	if ev == null:
		return null
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam and ev.max_distance > 0.0 and cam.global_position.distance_to(pos) > ev.max_distance:
		return null
	var p: AudioStreamPlayer3D = _pool_3d[_pick(_pool_3d)]
	p.global_position = pos
	p.unit_size = ev.unit_size if ev.unit_size > 0.0 else 10.0
	p.max_distance = ev.max_distance
	_start(p, ev, size)
	return p


## Keeps a looping event playing at `level` (0..1) and `pitch`; level 0
## fades it out and stops it. Call every frame or on change.
func loop(id: StringName, level: float, pitch: float = 1.0) -> void:
	var p: AudioStreamPlayer = _loops.get(id)
	if p == null:
		if level <= 0.0 or not _known(id):
			return
		var ev: SoundEvent = _events[id]
		p = AudioStreamPlayer.new()
		p.bus = ev.bus
		p.stream = stream(id)
		p.set_meta(&"level", 0.0)
		p.set_meta(&"id", id)
		add_child(p)
		_loops[id] = p
	p.set_meta(&"target", clampf(level, 0.0, 1.0))
	p.pitch_scale = clampf(pitch, 0.05, 4.0)
	if level > 0.0 and not p.playing:
		p.play()


func is_looping(id: StringName) -> bool:
	var p: AudioStreamPlayer = _loops.get(id)
	return p != null and p.playing


func loop_level(id: StringName) -> float:
	var p: AudioStreamPlayer = _loops.get(id)
	return float(p.get_meta(&"level")) if p and p.playing else 0.0


func stop_all() -> void:
	for p: AudioStreamPlayer in _loops.values():
		p.set_meta(&"target", 0.0)
	set_music(-1)
	set_ambience(false)


func _known(id: StringName) -> bool:
	if _events.has(id):
		return true
	if not _warned.has(id):
		_warned[id] = true
		push_warning("AudioManager: unknown sound event '%s'" % id)
	return false


func active_sfx_voices() -> int:
	var n: int = 0
	for p: AudioStreamPlayer in _pool_2d:
		if p.playing:
			n += 1
	for p: AudioStreamPlayer3D in _pool_3d:
		if p.playing:
			n += 1
	return n


func active_event_voices(id: StringName) -> int:
	var n: int = 0
	for p: AudioStreamPlayer in _pool_2d:
		if p.playing and p.get_meta(&"ev_id", &"") == id:
			n += 1
	for p: AudioStreamPlayer3D in _pool_3d:
		if p.playing and p.get_meta(&"ev_id", &"") == id:
			n += 1
	return n


func _playable(id: StringName, size: float) -> SoundEvent:
	if not _known(id):
		return null
	var ev: SoundEvent = _events[id]
	if size > 0.0 and size < ev.min_size:
		return null
	if ev.max_voices > 0 and active_event_voices(id) >= ev.max_voices:
		return null
	var now: int = Time.get_ticks_msec()
	if ev.min_interval > 0.0 and now - int(_last.get(id, -1000000)) < int(ev.min_interval * 1000.0):
		return null
	_last[id] = now
	return ev


## A free player, else the one that started longest ago (enforcing global voice cap).
func _pick(pool: Array) -> int:
	var cap: int = bank.max_sfx_voices if bank and bank.max_sfx_voices > 0 else POOL_2D + POOL_3D
	var at_cap: bool = active_sfx_voices() >= cap
	var oldest: int = 0
	for i: int in pool.size():
		if not at_cap and not pool[i].playing:
			return i
		if int(pool[i].get_meta(&"t", 0)) < int(pool[oldest].get_meta(&"t", 0)):
			oldest = i
	return oldest


func _start(p: Variant, ev: SoundEvent, size: float) -> void:
	var rel: float = size / ev.size_ref if ev.size_ref > 0.0 and size > 0.0 else 1.0
	p.stream = stream(ev.id)
	p.bus = ev.bus
	p.volume_db = ev.volume_db + linear_to_db(clampf(rel, 0.05, 4.0))
	p.pitch_scale = (1.0 + _rng.randf_range(-ev.pitch_jitter, ev.pitch_jitter)) * clampf(pow(1.0 / rel, ev.size_pitch), 0.5, 2.0)
	p.set_meta(&"t", Time.get_ticks_msec())
	p.set_meta(&"ev_id", ev.id)
	p.play()


func _update_loops(dt: float) -> void:
	for id: StringName in _loops:
		var p: AudioStreamPlayer = _loops[id]
		if not p.playing:
			continue
		var level: float = move_toward(float(p.get_meta(&"level")), float(p.get_meta(&"target")), dt * LOOP_FADE)
		p.set_meta(&"level", level)
		if level <= 0.0:
			p.stop()
			continue
		var dip: float = _contrast_db if AMBIENT_LOOPS.has(id) else 0.0
		p.volume_db = (_events[p.get_meta(&"id")] as SoundEvent).volume_db + linear_to_db(level) + dip


## Plays an event in 3D after `delay_sec` (spec v2.1 4.6 distance delay).
func play_delayed_3d(id: StringName, pos: Vector3, size: float = 0.0, delay_sec: float = 0.0) -> void:
	if delay_sec <= 0.005:
		play_3d(id, pos, size)
		return
	_delayed.append({"id": id, "pos": pos, "size": size, "left": delay_sec})


## Plays a world 3D sound using ImpactDirector's acoustic distance delay from the active camera/mech.
func play_world_delayed(id: StringName, pos: Vector3, size: float = 0.0) -> float:
	var listener: Vector3 = Vector3.ZERO
	var has_l: bool = false
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() else null
	if cam != null:
		listener = cam.global_position
		has_l = true
	elif is_instance_valid(GameState.mech):
		listener = GameState.mech.global_position
		has_l = true
	var dist: float = listener.distance_to(pos) if has_l else 0.0
	var delay: float = ImpactDirector.compute_distance_delay(dist) if ImpactDirector else 0.0
	play_delayed_3d(id, pos, size, delay)
	return delay


func pending_delayed_count() -> int:
	return _delayed.size()


func duck_music(db: float, duration: float) -> void:
	if db >= 0.0 or duration <= 0.0:
		return
	_duck_db = minf(_duck_db, clampf(db, -24.0, 0.0))
	_duck_left = maxf(_duck_left, duration)


func apply_contrast_dip(db: float, duration: float) -> void:
	if db >= 0.0 or duration <= 0.0:
		return
	_contrast_db = minf(_contrast_db, clampf(db, -18.0, 0.0))
	_contrast_left = maxf(_contrast_left, duration)


func trigger_concussion(duration: float) -> void:
	if duration <= 0.0:
		return
	var scale: float = clampf(Settings.concussion_audio, 0.0, 1.0) if Settings else 1.0
	if Settings and Settings.reduced_effects:
		scale *= 0.25
	if scale <= 0.05:
		return
	var eff_dur: float = duration * scale
	_concussion_dur = maxf(eff_dur, 0.1)
	_concussion_left = maxf(_concussion_left, eff_dur)
	if _events.has(&"concussion_ring"):
		play(&"concussion_ring", scale)


func current_music_duck_db() -> float:
	return _duck_db + _contrast_db


func current_ambient_dip_db() -> float:
	return _contrast_db


func concussion_strength() -> float:
	return clampf(_concussion_left / maxf(_concussion_dur, 0.1), 0.0, 1.0)


func _update_delayed(dt: float) -> void:
	if _delayed.is_empty():
		return
	var kept: Array[Dictionary] = []
	for item: Dictionary in _delayed:
		var left: float = float(item["left"]) - dt
		if left <= 0.0:
			play_3d(item["id"] as StringName, item["pos"] as Vector3, float(item["size"]))
		else:
			item["left"] = left
			kept.append(item)
	_delayed = kept


func _update_impact_mix(dt: float) -> void:
	var rec: float = ImpactDirector.config.duck_recovery_speed if ImpactDirector and ImpactDirector.config else 18.0
	if _duck_left > 0.0:
		_duck_left = maxf(_duck_left - dt, 0.0)
	else:
		_duck_db = move_toward(_duck_db, 0.0, dt * rec)
	if _contrast_left > 0.0:
		_contrast_left = maxf(_contrast_left - dt, 0.0)
	else:
		_contrast_db = move_toward(_contrast_db, 0.0, dt * rec)
	if _concussion_left > 0.0:
		_concussion_left = maxf(_concussion_left - dt, 0.0)
	_apply_external_cutoff()


func _apply_external_cutoff() -> void:
	if _lowpass == null or bank == null:
		return
	var base_hz: float = bank.muffled_cutoff_hz * pow(bank.open_cutoff_hz / maxf(bank.muffled_cutoff_hz, 1.0), glass_damage)
	var conc: float = concussion_strength()
	if conc > 0.0:
		var conc_hz: float = ImpactDirector.config.concussion_cutoff_hz if ImpactDirector and ImpactDirector.config and ImpactDirector.config.concussion_cutoff_hz > 0.0 else 600.0
		_lowpass.cutoff_hz = lerpf(base_hz, minf(base_hz, conc_hz), conc)
	else:
		_lowpass.cutoff_hz = base_hz


# --- mix --------------------------------------------------------------------------

## 0 = intact windshield (outside sound muffled), 1 = shattered (open air).
func set_glass_damage(d: float) -> void:
	glass_damage = clampf(d, 0.0, 1.0)
	_apply_external_cutoff()


func external_cutoff() -> float:
	return _lowpass.cutoff_hz


# --- music ------------------------------------------------------------------------

## Music layers follow the phase: -1 fades out, 0 is calm, 1..4 the fight.
func set_music(phase: int) -> void:
	music_phase = phase
	if phase >= 0 and not _music[0].playing:
		for i: int in MUSIC.size():
			_music[i].stream = stream(MUSIC[i])
			_music[i].volume_db = -80.0
			_music[i].play()


func music_target() -> Vector3:
	if music_phase < 0 or bank.music_levels.is_empty():
		return Vector3.ZERO
	return bank.music_levels[mini(music_phase, bank.music_levels.size() - 1)]


func music_levels() -> Vector3:
	return _music_level


func _update_music(dt: float) -> void:
	if not _music[0].playing:
		return
	var target: Vector3 = music_target()
	_music_level = _music_level.move_toward(target, dt / maxf(bank.music_fade_time, 0.01))
	if music_phase < 0 and _music_level.is_zero_approx():
		for p: AudioStreamPlayer in _music:
			p.stop()
		return
	var duck: float = current_music_duck_db()
	for i: int in MUSIC.size():
		_music[i].volume_db = (_events[MUSIC[i]] as SoundEvent).volume_db + linear_to_db(maxf(_music_level[i], 0.0001)) + duck


# --- ambience ---------------------------------------------------------------------

## Wind, rain on the hull, far sirens and explosions, thunder in a storm,
## and monster growls during the fight.
func set_ambience(on: bool) -> void:
	ambience = on
	for id: StringName in AMBIENT:
		_timers[id] = _interval(id) * _rng.randf()


func _update_ambience(dt: float) -> void:
	loop(&"wind_loop", clampf(0.5 + WeatherManager.wind.length() / 8.0, 0.5, 2.5) if ambience else 0.0)
	loop(&"rain_hull", WeatherManager.rain if ambience else 0.0)
	if not ambience:
		return
	for id: StringName in AMBIENT:
		_timers[id] = float(_timers.get(id, 0.0)) - dt * (WeatherManager.storm if id == &"thunder" else 1.0)
		if float(_timers[id]) <= 0.0:
			_timers[id] = _interval(id)
			_ambient_sound(id)


func _interval(id: StringName) -> float:
	var r: Vector2 = bank.boom_interval
	match id:
		&"monster_growl":
			r = bank.growl_interval
		&"siren":
			r = bank.siren_interval
		&"thunder":
			r = bank.thunder_interval
	return _rng.randf_range(r.x, r.y)


func _ambient_sound(id: StringName) -> void:
	if id == &"monster_growl":
		var m: Monster = GameState.monster as Monster
		if m and not m.dead:
			play_3d(id, m.body.head.global_position)
		return
	if id == &"thunder":
		play(id)
		return
	var mech: Node3D = GameState.mech
	var center: Vector3 = mech.global_position if is_instance_valid(mech) else Vector3.ZERO
	var dir: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU)
	play_3d(id, center + dir * _rng.randf_range(bank.ambient_distance.x, bank.ambient_distance.y) + Vector3(0.0, 20.0, 0.0))


func _monster_sound(id: StringName, size: float = 0.0) -> void:
	var m: Node3D = GameState.monster
	if not is_instance_valid(m):
		return
	play_3d(id, (m as Monster).body.head.global_position if m is Monster else m.global_position, size)


# --- what the game sounds like ----------------------------------------------------

func _connect_events() -> void:
	Events.mech_footstep.connect(func(_p: Vector3, _s: int) -> void: play(&"mech_footstep"))
	Events.weapon_fired.connect(func(w: StringName) -> void: _play_if(StringName("weapon_%s" % w)))
	Events.hit_confirmed.connect(func(kind: StringName, _p: Vector3, dmg: float) -> void: _play_if(StringName("hit_%s" % kind), dmg))
	Events.explosion.connect(func(p: Vector3, r: float, _d: float) -> void: play_3d(&"explosion", p, r))
	Events.mech_damaged.connect(_on_mech_damaged)
	Events.mech_component_destroyed.connect(func(_c: StringName) -> void: play(&"component_destroyed"); play(&"alarm_damage"))
	Events.mech_repair_started.connect(func(_c: StringName) -> void: play(&"repair_start"))
	Events.mech_repaired.connect(func(_c: StringName) -> void: play(&"repair_done"))
	Events.mech_overheated.connect(func() -> void: play(&"overheat"))
	Events.mech_shield_blocked.connect(func(perfect: bool) -> void: play(&"shield_perfect" if perfect else &"shield_block"))
	Events.mech_shield_broken.connect(func() -> void: play(&"shield_break"))
	Events.mech_boosted.connect(func() -> void: play(&"boost"))
	Events.emp_hit.connect(func(_d: float) -> void: play(&"emp_hit"))
	Events.glass_impact.connect(func(_uv: Vector2, s: float) -> void: play(&"glass_crack", s))
	Events.glass_splatter.connect(func(kind: StringName, a: float) -> void: play(&"acid_sizzle" if kind == &"acid" else &"glass_splat", a))
	Events.monster_part_damaged.connect(func(_id: StringName, amount: float, _f: float) -> void: _monster_sound(&"monster_pain", amount))
	Events.monster_part_broken.connect(func(_id: StringName) -> void: _monster_sound(&"monster_pain", 1000.0))
	Events.monster_part_severed.connect(func(_id: StringName, p: Vector3) -> void: play_3d(&"monster_sever", p); _monster_sound(&"monster_pain", 2000.0))
	Events.monster_staggered.connect(func(collapsed: bool) -> void: _monster_sound(&"monster_pain" if collapsed else &"monster_growl", 1000.0))
	Events.monster_footstep.connect(func(p: Vector3, s: float) -> void: play_3d(&"monster_footstep", p, s))
	Events.monster_died.connect(func() -> void: _monster_sound(&"monster_death"))
	Events.monster_adapted.connect(func(_c: int, _l: float) -> void: _monster_sound(&"monster_adapt", 1000.0))
	Events.monster_landed.connect(func(p: Vector3) -> void: play_3d(&"monster_landed", p))
	Events.monster_telegraph.connect(_on_telegraph)
	Events.phase_changed.connect(_on_phase)
	Events.fight_started.connect(func() -> void: set_music(GameState.phase); set_ambience(true); play(&"stinger_start"))
	Events.fight_won.connect(func() -> void: set_music(-1); play(&"stinger_victory"))
	Events.fight_lost.connect(func(_r: StringName) -> void: set_music(-1); play(&"mech_destroyed"); play(&"stinger_defeat"))
	Events.comms.connect(func(_t: String, _d: float) -> void: play(&"radio_static"))
	Events.building_damaged.connect(_on_building_damaged)
	Events.power_failure.connect(func(p: Vector3, _r: float) -> void: play_3d(&"power_down", p))


## For events derived from a name (weapon_*, hit_*) that need not all exist.
func _play_if(id: StringName, size: float = 0.0) -> void:
	if _events.has(id):
		play(id, size)


func _on_mech_damaged(_c: StringName, amount: float, type: int, _p: Vector3) -> void:
	play(&"mech_hit", amount)
	if type == DamageInfo.Type.ACID:
		play(&"acid_sizzle")
	elif type == DamageInfo.Type.SHOCK:
		play(&"shock_zap")


func _on_telegraph(id: StringName, at: Vector3) -> void:
	var mech: Node3D = GameState.mech
	if is_instance_valid(mech) and mech.global_position.distance_to(at) < bank.proximity_alarm_range:
		play(&"alarm_proximity")
	if HEAVY_TELEGRAPHS.has(id) or String(id).contains("beam") or String(id).contains("stomp") or String(id).contains("charge"):
		var dip_db: float = ImpactDirector.config.contrast_dip_db if ImpactDirector and ImpactDirector.config else -6.0
		var dip_dur: float = ImpactDirector.config.contrast_dip_duration if ImpactDirector and ImpactDirector.config else 0.7
		apply_contrast_dip(dip_db, dip_dur)


func _on_phase(_old: int, phase: int) -> void:
	set_music(phase)
	play(&"stinger_phase")
	_timers[&"siren"] = 0.0  # the city panics with the monster


func _on_building_damaged(b: Node, cells: int) -> void:
	if b is Node3D:
		play_3d(&"building_crack", (b as Node3D).global_position + Vector3(0.0, 10.0, 0.0), float(cells))
