extends Node
## Every spoken line (spec v2.6 2): one voice at a time, on the Radio bus (its
## filter is in default_bus_layout.tres) or from a speaker in the room. A line
## that was rendered beforehand (tools/sam_render.gd) plays from its file; one
## with names or numbers in it, said again, or said with other urgency than
## the file is spoken by a worker and kept, up to `cache_mb`. Whoever speaks,
## the subtitle does not wait: a line that is not ready within `patience`
## stays unheard.

const STATIC_DB: float = -20.0  ## the bed under a clear signal

## Loudness of what is heard right now (0..1), for S5's waveform.
var level: float = 0.0
## How bad reception is (0..1): EMP, sensors, power, a shattered window.
var trouble: float = 0.0

var _player := AudioStreamPlayer.new()
var _bed := AudioStreamPlayer.new()
var _cfg: VoiceConfig = null
var _profile: VoiceProfile = null
var _mood: ReactionProfile = null
var _kept: Dictionary[int, AudioStreamWAV] = {}  ## the least recently used first
var _bytes: int = 0
var _task: int = -1
var _made: Array[AudioStreamWAV] = [null]  ## the worker's answer
var _key: int = 0
var _waited: float = 0.0
var _gone: float = 0.0  ## s the signal stays away
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_cfg = VoiceConfig.get_config()
	_profile = _cfg.voices[0]
	_mood = _cfg.reactions[0]
	add_child(_player)
	add_child(_bed)
	_bed.bus = &"Radio"
	_player.finished.connect(_over)
	_rng.seed = RunRng.derive(&"fx")


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
	_player.stream = null
	_bed.stream = null


## Says `text` (or its `phonetic` sounds) and returns how many seconds it takes.
## `file` is a rendered take, `variation` other than 0 says it a little differently.
func speak(who: StringName, text: String, mood: StringName = &"calm", urgency: float = 1.0, phonetic: String = "", file: String = "",
		variation: int = 0) -> float:
	stop()
	_profile = _cfg.voice(who)
	_mood = _cfg.reaction(mood)
	var sounds: String = phonetic if phonetic != "" else SamReciter.sounds(text)
	var knobs: Vector4i = _cfg.knobs(_profile, _mood, urgency, variation)
	var bends: Dictionary = _mood.bends(urgency, variation)
	var long: float = SamSynth.length(sounds, knobs, bends)
	if not Settings.comms_voice:
		return long
	if _profile.radio:
		AudioManager.play(&"radio_open")
	if file != "" and variation == 0 and ResourceLoader.exists(file):
		_play(load(file) as AudioStream)
		return long
	_key = SamSynth.key(sounds, knobs, bends)
	if _kept.has(_key):
		var old: AudioStreamWAV = _kept[_key]
		_kept.erase(_key)
		_kept[_key] = old
		_play(old)
		return long
	_waited = 0.0
	_made = [null]
	_task = WorkerThreadPool.add_task(_say.bind(_made, sounds, knobs, bends), true, "SAM")
	return long


static func _say(out: Array[AudioStreamWAV], sounds: String, knobs: Vector4i, bends: Dictionary) -> void:
	out[0] = SamSynth.speak(sounds, knobs, bends)


func speaking() -> bool:
	return _player.playing or _task >= 0


## Cuts the line off.
func stop() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _player.playing:
		_player.stop()
		_over()


func _play(s: AudioStream) -> void:
	_player.bus = &"Radio" if _profile.radio else &"Voice"
	_player.stream = s
	_player.volume_db = 0.0
	_gone = 0.0
	_player.play()
	if _profile.radio:
		_bed.stream = AudioManager.stream(&"radio_bed")
		_bed.play(_rng.randf() * 2.0)


func _over() -> void:
	_bed.stop()
	if _profile.radio:
		AudioManager.play(&"radio_close")


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"voice.process", probe_t0)


func _probed_process(delta: float) -> void:
	if _task >= 0:
		_waited += delta
		if WorkerThreadPool.is_task_completed(_task):
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
			_keep(_made[0])
			if _waited <= _cfg.patience:
				_play(_made[0])
	if not _player.playing:
		level = 0.0
		return
	var bus: int = AudioServer.get_bus_index(_player.bus)
	level = db_to_linear(maxf(AudioServer.get_bus_peak_volume_left_db(bus, 0), AudioServer.get_bus_peak_volume_right_db(bus, 0)))
	if not _profile.radio:
		return
	var bad: float = clampf(_mood.dropouts + trouble * 0.4, 0.0, 0.6)
	_gone -= delta
	if _gone < -0.12 and _rng.randf() < bad * delta * 6.0:
		_gone = _rng.randf_range(0.04, 0.16)
	_player.volume_db = -60.0 if _gone > 0.0 else 0.0
	_bed.volume_db = STATIC_DB + 12.0 * clampf(_mood.crackle * 0.6 + trouble, 0.0, 1.0) + (6.0 if _gone > 0.0 else 0.0)


func _keep(s: AudioStreamWAV) -> void:
	_kept[_key] = s
	_bytes += s.data.size()
	for k: int in _kept.keys():
		if _bytes <= int(_cfg.cache_mb * 1048576.0):
			break
		_bytes -= _kept[k].data.size()
		_kept.erase(k)
