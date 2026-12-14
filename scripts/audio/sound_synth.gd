class_name SoundSynth
extends RefCounted
## Bakes a SoundEvent recipe into a mono 16-bit AudioStreamWAV: the
## placeholder audio of spec 10.3. A recipe is a list of layers, summed.
## Every layer key is optional:
##   wave          "sine", "saw", "square", "tri" or "noise"
##   f0, f1        start and end pitch in Hz, swept exponentially
##   sweep         seconds the sweep takes (default: the whole layer)
##   len, at       length and start time in seconds
##   attack, hold  envelope: linear attack, flat hold, then a release to -60 dB
##   gain          peak level of the layer (each voice is normalised first)
##   lp0, lp1      two-pole low-pass in Hz, swept over the layer; hp: high-pass
##   am, am_depth  tremolo rate (Hz) and depth 0..1
##   fm, fm_depth  vibrato rate (Hz) and depth (fraction of the pitch)
##   jitter        random pitch wander 0..1, for rough organic voices
##   crackle       chance per sample of a click (fire, static, sizzle)
##   drive         soft-clip distortion 0..1
##   count, detune unison voices and their spread (fraction of the pitch)
##   notes, every  semitone offsets, one every `every` seconds (REST or lower
##                 is silence); `repeat` plays that many hits through the list

const RATE: int = 22050
## Baked sounds are cached here by recipe, so only the first launch (or a
## changed recipe) pays for the bake. Bump VERSION when the synth's output
## changes.
const CACHE_DIR: String = "user://sound_cache"
const VERSION: int = 1
const REST: float = -48.0
const XFADE: float = 0.15  ## loop crossfade when there is no loop_len
const WAVES: Array[String] = ["sine", "saw", "square", "tri", "noise"]


## The baked sound from the disk cache, or baked now and cached. Safe on
## worker threads (each event has its own file).
static func cached(ev: SoundEvent) -> AudioStreamWAV:
	var key: int = hash(var_to_str([VERSION, ev.layers, ev.loop, ev.loop_len]))
	var path: String = "%s/%s_%08x.res" % [CACHE_DIR, ev.id, key & 0xffffffff]
	if FileAccess.file_exists(path):
		var hit := ResourceLoader.load(path, "AudioStreamWAV", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
		if hit:
			return hit
	var wav: AudioStreamWAV = bake(ev)
	ResourceSaver.save(wav, path)
	return wav


static func bake(ev: SoundEvent) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(ev.id)
	var buf := PackedFloat32Array()
	buf.resize(int(maxf(duration(ev), ev.loop_len) * RATE) + 1)
	for l: Dictionary in ev.layers:
		_layer(buf, l, rng)
	var n: int = buf.size()
	if ev.loop:
		n = _fold_loop(buf, ev.loop_len)
	var peak: float = 0.0
	for i: int in n:
		peak = maxf(peak, absf(buf[i]))
	var scale: float = 32767.0 * 0.9 / peak if peak > 0.0 else 0.0
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i: int in n:
		bytes.encode_s16(i * 2, int(buf[i] * scale))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = bytes
	if ev.loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = n
	return wav


static func duration(ev: SoundEvent) -> float:
	var end: float = 0.0
	for l: Dictionary in ev.layers:
		end = maxf(end, float(l.get("at", 0.0)) + float(_hits(l) - 1) * float(l.get("every", 0.0)) + float(l.get("len", 0.5)))
	return end


static func _hits(l: Dictionary) -> int:
	return int(l.get("repeat", (l.get("notes", [0.0]) as Array).size()))


## With loop_len the tail past it wraps onto the start (music); otherwise
## the last XFADE seconds crossfade into the start.
static func _fold_loop(buf: PackedFloat32Array, loop_len: float) -> int:
	if loop_len > 0.0:
		var m: int = mini(int(loop_len * RATE), buf.size())
		for i: int in range(m, buf.size()):
			buf[i % m] += buf[i]
		return m
	var x: int = mini(int(XFADE * RATE), buf.size() >> 1)
	var n: int = buf.size() - x
	for i: int in x:
		var w: float = float(i) / float(x)
		buf[i] = buf[i] * w + buf[n + i] * (1.0 - w)
	return n


static func _layer(buf: PackedFloat32Array, l: Dictionary, rng: RandomNumberGenerator) -> void:
	var notes: Array = l.get("notes", [0.0])
	var count: int = int(l.get("count", 1))
	var detune: float = float(l.get("detune", 0.0))
	var gain: float = float(l.get("gain", 1.0)) / sqrt(float(count))
	for i: int in _hits(l):
		var semis: float = float(notes[i % notes.size()])
		if semis <= REST:
			continue
		var start: float = float(l.get("at", 0.0)) + float(i) * float(l.get("every", 0.0))
		for v: int in count:
			var spread: float = (float(v) - float(count - 1) * 0.5) * detune
			_voice(buf, l, start, pow(2.0, semis / 12.0) * (1.0 + spread), gain, rng)


static func _voice(buf: PackedFloat32Array, l: Dictionary, start: float, mul: float, gain: float, rng: RandomNumberGenerator) -> void:
	var s0: int = int(start * RATE)
	var n: int = mini(int(float(l.get("len", 0.5)) * RATE), buf.size() - s0)
	if n <= 0:
		return
	var kind: int = WAVES.find(String(l.get("wave", "sine")))
	var f: float = float(l.get("f0", 220.0)) * mul
	var sweep_n: int = maxi(int(float(l.get("sweep", float(n) / RATE)) * RATE), 1)
	var f_step: float = pow(float(l.get("f1", l.get("f0", 220.0))) * mul / f, 1.0 / float(sweep_n))
	var attack_n: int = maxi(int(float(l.get("attack", 0.004)) * RATE), 1)
	var release_at: int = attack_n + int(float(l.get("hold", 0.0)) * RATE)
	var decay: float = pow(0.001, 1.0 / float(maxi(n - release_at, 1)))
	var lp0: float = float(l.get("lp0", 0.0))
	var lp_k: float = pow(float(l.get("lp1", lp0)) / lp0, 32.0 / float(n)) if lp0 > 0.0 else 1.0
	var lp_f: float = lp0
	var hp: float = float(l.get("hp", 0.0))
	var hp_a: float = 1.0 / (1.0 + TAU * hp / RATE)
	var am: float = TAU * float(l.get("am", 0.0)) / RATE
	var am_depth: float = float(l.get("am_depth", 0.0))
	var fm: float = TAU * float(l.get("fm", 0.0)) / RATE
	var fm_depth: float = float(l.get("fm_depth", 0.0))
	var jitter: float = float(l.get("jitter", 0.0)) * 0.3
	var crackle: float = float(l.get("crackle", 0.0))
	var drive: float = 1.0 + float(l.get("drive", 0.0)) * 6.0
	var dt: float = 1.0 / RATE
	var tmp := PackedFloat32Array()
	tmp.resize(n)
	var phase: float = rng.randf()
	var env: float = 0.0
	var lp_a: float = 1.0
	var y1: float = 0.0
	var y2: float = 0.0
	var hp_y: float = 0.0
	var hp_x: float = 0.0
	var wander: float = 0.0
	var wander_to: float = 0.0
	var peak: float = 0.0
	for j: int in n:
		if j < attack_n:
			env = float(j + 1) / float(attack_n)
		elif j >= release_at:
			env *= decay
		var freq: float = f
		if fm_depth > 0.0:
			freq *= 1.0 + fm_depth * sin(fm * float(j))
		if jitter > 0.0:
			if j % 600 == 0:
				wander_to = rng.randf_range(-1.0, 1.0)
			wander += (wander_to - wander) * 0.01
			freq *= 1.0 + jitter * wander
		if j < sweep_n:
			f *= f_step
		phase += freq * dt
		phase -= floorf(phase)
		var x: float
		if kind == 0:
			x = sin(TAU * phase)
		elif kind == 1:
			x = 2.0 * phase - 1.0
		elif kind == 2:
			x = 1.0 if phase < 0.5 else -1.0
		elif kind == 3:
			x = 4.0 * absf(phase - 0.5) - 1.0
		else:
			x = rng.randf() * 2.0 - 1.0
		if crackle > 0.0 and rng.randf() < crackle:
			x += rng.randf_range(-4.0, 4.0)
		if lp0 > 0.0:
			if j % 32 == 0:
				lp_a = 1.0 - exp(-TAU * minf(lp_f, RATE * 0.45) / RATE)
				lp_f *= lp_k
			y1 += lp_a * (x - y1)
			y2 += lp_a * (y1 - y2)
			x = y2
		if hp > 0.0:
			hp_y = hp_a * (hp_y + x - hp_x)
			hp_x = x
			x = hp_y
		if am_depth > 0.0:
			x *= 1.0 - am_depth * (0.5 + 0.5 * sin(am * float(j)))
		if drive > 1.0:
			x *= drive
			x /= 1.0 + absf(x)
		x *= env
		tmp[j] = x
		peak = maxf(peak, absf(x))
	if peak <= 0.0:
		return
	var g: float = gain / peak
	for j: int in n:
		buf[s0 + j] += tmp[j] * g
