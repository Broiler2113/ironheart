class_name SamSynth
extends RefCounted
## Speech in the manner of Software Automatic Mouth (spec v2.6 2), written from
## scratch (docs/LICENSE_EXCEPTIONS.md): for every pulse of the voice two sine
## waves and a square one start anew at the pitches of the mouth's three
## resonances, summed to sixteen levels; the hisses are noise of one bit. It has
## SAM's four knobs, with SAM's scales: `speed` and `pitch` (72 and 64 are
## normal, more is slower and deeper), `mouth` and `throat` (128 is normal: they
## move the first and the second resonance).
##
## Everything here is static and touches nothing shared but constants, so a
## worker may speak. Vowels' resonances are Peterson and Barney's (1952)
## measurements, consonants' and durations' rules Klatt's (1979, 1980), the
## glides out of a stop Sussman's locus equations (1991).
##
## Sounds are written in ARPAbet, a vowel with its stress (0 none, 1 main, 2
## second): "F Y UW1 L / S T EY1 SH AH0 N ." with "/" between words and
## ", . ? !" for pauses and the voice's fall or rise.

const VERSION: int = 1  ## one more whenever it sounds different: rendered lines are made anew
const RATE: int = 22050
const HOP: int = 220  ## samples a frame of the tracks lasts
const LOUD: float = 0.115  ## RMS of speech without its pauses, about -18 LUFS

enum Is { VOWEL, GLIDE, NASAL, STOP, HISS, BREATH }

## Sound -> [kind, F1, F2, F3 (Hz), loudness of each (0..15), ms long, ms at least].
const SOUNDS: Dictionary = {
	"IY": [Is.VOWEL, 270, 2290, 3010, 13, 9, 7, 155, 55], "IH": [Is.VOWEL, 390, 1990, 2550, 14, 10, 6, 135, 40],
	"EH": [Is.VOWEL, 530, 1840, 2480, 15, 11, 6, 150, 70], "AE": [Is.VOWEL, 660, 1720, 2410, 15, 12, 6, 230, 80],
	"AA": [Is.VOWEL, 730, 1090, 2440, 15, 13, 4, 240, 100], "AH": [Is.VOWEL, 640, 1190, 2390, 15, 11, 4, 140, 60],
	"AX": [Is.VOWEL, 500, 1400, 2400, 12, 8, 4, 110, 50], "AO": [Is.VOWEL, 570, 840, 2410, 15, 12, 3, 240, 100],
	"UH": [Is.VOWEL, 440, 1020, 2240, 14, 9, 3, 160, 60], "UW": [Is.VOWEL, 300, 870, 2240, 14, 7, 2, 210, 70],
	"ER": [Is.VOWEL, 490, 1350, 1690, 14, 10, 8, 180, 80],
	"W": [Is.GLIDE, 290, 610, 2150, 11, 6, 1, 80, 60], "Y": [Is.GLIDE, 260, 2170, 3020, 11, 6, 5, 80, 40],
	"R": [Is.GLIDE, 330, 1060, 1380, 12, 8, 6, 80, 40], "L": [Is.GLIDE, 340, 1050, 2880, 12, 5, 3, 80, 40],
	"M": [Is.NASAL, 270, 1100, 2130, 11, 2, 1, 75, 60], "N": [Is.NASAL, 270, 1500, 2470, 11, 3, 2, 70, 50],
	"NG": [Is.NASAL, 270, 2100, 2700, 11, 3, 2, 95, 60],
	"B": [Is.STOP, 200, 900, 2150, 6, 0, 0, 85, 60], "D": [Is.STOP, 200, 1700, 2600, 6, 0, 0, 75, 50],
	"G": [Is.STOP, 200, 1990, 2450, 6, 0, 0, 80, 60], "P": [Is.STOP, 300, 900, 2150, 0, 0, 0, 90, 60],
	"T": [Is.STOP, 300, 1700, 2600, 0, 0, 0, 80, 55], "K": [Is.STOP, 300, 1990, 2450, 0, 0, 0, 85, 60],
	"V": [Is.HISS, 240, 1100, 2080, 9, 3, 1, 65, 45], "DH": [Is.HISS, 280, 1350, 2540, 9, 4, 2, 55, 35],
	"Z": [Is.HISS, 250, 1600, 2530, 7, 2, 1, 80, 50], "ZH": [Is.HISS, 280, 1840, 2750, 7, 3, 1, 75, 50],
	"F": [Is.HISS, 340, 1100, 2080, 0, 0, 0, 105, 80], "TH": [Is.HISS, 320, 1350, 2540, 0, 0, 0, 95, 65],
	"S": [Is.HISS, 320, 1600, 2530, 0, 0, 0, 115, 70], "SH": [Is.HISS, 300, 1840, 2750, 0, 0, 0, 115, 80],
	"HH": [Is.BREATH, 500, 1500, 2500, 0, 0, 0, 75, 35],
}
## Two vowels run into one: where it starts, where it ends, ms long, ms at least.
const PAIRS: Dictionary = {
	"EY": [480, 1950, 2550, 320, 2250, 2850, 190, 100], "AY": [730, 1200, 2450, 370, 2050, 2650, 250, 140],
	"OY": [540, 880, 2400, 370, 2000, 2600, 280, 150], "AW": [730, 1250, 2450, 400, 920, 2350, 260, 120],
	"OW": [540, 1000, 2350, 370, 850, 2300, 220, 90],
}
## SAM's own names for some sounds, and those that are two.
const ALSO: Dictionary = {"J": "JH", "NX": "NG", "/H": "HH", "OH": "AO", "UX": "UW", "IX": "IH", "AXR": "ER", "WH": "W"}
## Where the second resonance comes from out of a consonant: Hz + share of the vowel's.
const LOCUS: Dictionary = {
	"B": [180, 0.8], "P": [180, 0.8], "M": [180, 0.8], "F": [200, 0.8], "V": [200, 0.8],
	"D": [1080, 0.42], "T": [1080, 0.42], "N": [1080, 0.42], "S": [1080, 0.42], "Z": [1080, 0.42], "TH": [900, 0.46], "DH": [900, 0.46],
	"SH": [1250, 0.4], "ZH": [1250, 0.4], "G": [420, 0.95], "K": [420, 0.95], "NG": [420, 0.95],
}
## Hiss -> [lowest and highest Hz, loudness (0..15)]; the bursts of the stops too.
const HISSES: Dictionary = {
	"S": [4300, 8200, 8.0], "Z": [4300, 8200, 5.0], "SH": [2100, 5200, 5.4], "ZH": [2100, 5200, 6.0],
	"F": [1500, 9000, 1.6], "V": [1500, 9000, 1.6], "TH": [2800, 9000, 1.4], "DH": [2800, 9000, 1.2],
	"HH": [700, 2700, 4.0], "P": [500, 1700, 3.5], "B": [500, 1700, 4.0], "T": [3000, 7500, 10.0], "D": [3000, 7500, 5.0],
	"K": [1500, 3000, 5.0], "G": [1500, 3000, 5.0],
}
const HARD: Array[String] = ["P", "T", "K"]
const VOICED: Array[String] = ["B", "D", "G", "V", "DH", "Z", "ZH", "JH"]

static var _sine := PackedFloat32Array()
static var _noise: Dictionary[String, PackedFloat32Array] = {}
static var _made := Mutex.new()


## What the sounds of one utterance are laid out on, a value a frame.
class Tracks:
	var f1 := PackedFloat32Array()
	var f2 := PackedFloat32Array()
	var f3 := PackedFloat32Array()
	var a1 := PackedFloat32Array()
	var a2 := PackedFloat32Array()
	var a3 := PackedFloat32Array()
	var pitch := PackedFloat32Array()  ## Hz
	var hiss := PackedFloat32Array()  ## its loudness
	var band: Array[String] = []  ## and which


class Part:
	var id: String = ""
	var kind: int = Is.VOWEL
	var from := Vector3.ZERO  ## Hz
	var to := Vector3.ZERO
	var loud := Vector3.ZERO
	var hiss: float = 0.0
	var band: String = ""
	var ms: float = 0.0
	var stress: int = 0  ## of a vowel: 0 none, 1 main, 2 second
	var end: String = ""  ## the pause's sign

	func frames() -> int:
		return maxi(roundi(ms * 0.001 * float(RATE) / float(HOP)), 1)


## Speaks `sounds` with SAM's knobs `v` (speed, pitch, mouth, throat), each kept
## within 1 to 255; `bends` are ReactionProfile.bends().
## Two takes with one key sound the same.
static func key(sounds: String, v: Vector4i, bends: Dictionary) -> int:
	return hash([VERSION, sounds, v, bends])


static func speak(sounds: String, v: Vector4i, bends: Dictionary = {}) -> AudioStreamWAV:
	v = v.clampi(1, 255)
	var out := AudioStreamWAV.new()
	out.format = AudioStreamWAV.FORMAT_16_BITS
	out.mix_rate = RATE
	out.data = _finish(_render(_tracks(_parts(sounds, float(v.x) / 72.0, bends), v, bends)), bends)
	return out


## How many seconds that takes to say.
static func length(sounds: String, v: Vector4i, bends: Dictionary = {}) -> float:
	var n: int = 0
	for p: Part in _parts(sounds, float(clampi(v.x, 1, 255)) / 72.0, bends):
		n += p.frames()
	return float(n * HOP) / float(RATE)


static func _parts(sounds: String, slow: float, bends: Dictionary) -> Array[Part]:
	var words: Array = []  # of [PackedStringArray of sounds, the sign after it]
	var word := PackedStringArray()
	for t: String in sounds.split(" ", false):
		if t in ["/", ",", ".", "?", "!", "-"]:
			if not word.is_empty():
				words.append([word, "" if t == "/" else t])
				word = PackedStringArray()
			elif not words.is_empty() and t != "/":
				words[-1][1] = t
		else:
			word.append(t)
	if not word.is_empty():
		words.append([word, "."])
	elif not words.is_empty() and words[-1][1] == "":
		words[-1][1] = "."
	var out: Array[Part] = []
	for w: Array in words:
		_word(out, w[0], w[1], slow, float(bends.get("vowels", 1.0)))
		if w[1] != "":
			var p := Part.new()
			p.kind = -1
			p.end = w[1]
			p.ms = {",": 170.0, "-": 90.0}.get(w[1], 330.0) * slow * float(bends.get("pauses", 1.0))
			out.append(p)
	return out


## Lays one word's sounds down with Klatt's rules for how long each lasts.
static func _word(out: Array[Part], word: PackedStringArray, sign_: String, slow: float, stretch: float) -> void:
	var ids := PackedStringArray()
	var stress := PackedInt32Array()
	for t: String in word:
		var id: String = t.rstrip("0123456789")
		var s: int = t.substr(id.length()).to_int()
		id = ALSO.get(id, id)
		if id == "AH" and s == 0:
			id = "AX"
		if id == "CH" or id == "JH":
			ids.append_array(["T", "SH"] if id == "CH" else ["D", "ZH"])
			stress.append_array([0, 0])
		elif SOUNDS.has(id) or PAIRS.has(id):
			ids.append(id)
			stress.append(s)
	var vowels: int = 0
	for id: String in ids:
		vowels += int(_vowel(id))
	var seen: int = 0
	for i: int in ids.size():
		var id: String = ids[i]
		var before: String = ids[i - 1] if i > 0 else ""
		var after: String = ids[i + 1] if i + 1 < ids.size() else ""
		var p := Part.new()
		p.id = id
		p.stress = stress[i]
		var row: Array = PAIRS[id] if PAIRS.has(id) else SOUNDS[id]
		var long: float = row[6] if PAIRS.has(id) else row[7]
		var least: float = row[7] if PAIRS.has(id) else row[8]
		var k: float = 1.0
		if _vowel(id):
			seen += 1
			k *= 1.0 if seen == vowels and sign_ != "" else (0.72 if seen == vowels else 0.62)
			if vowels > 2:
				k *= 0.85
			if p.stress == 0:
				k *= 0.8
				least *= 0.8
			elif p.stress == 2:
				k *= 0.85
			if after in HARD:
				k *= 0.75
			elif after in VOICED and seen == vowels:
				k *= 1.25
			p.ms = (least + (long - least) * k) * stretch
		else:
			if _still(before) or _still(after):
				k *= 0.65
			if sign_ != "" and seen == vowels:
				k *= 1.2
			p.ms = maxf(long * k, least * 0.7)
		p.ms *= slow
		if PAIRS.has(id):
			p.from = Vector3(row[0], row[1], row[2])
			p.to = Vector3(row[3], row[4], row[5])
			p.loud = Vector3(15, 11, 5)
		else:
			p.kind = row[0]
			p.from = Vector3(row[1], row[2], row[3])
			p.to = p.from
			p.loud = Vector3(row[4], row[5], row[6]) * float({Is.NASAL: 1.3, Is.GLIDE: 1.2, Is.HISS: 0.4}.get(row[0], 1.0))
			if p.kind == Is.HISS or p.kind == Is.BREATH:
				p.band = id
				p.hiss = HISSES[id][2]
		if p.kind != Is.STOP:
			out.append(p)
			continue
		# A stop: shut, a burst, and after a hard one a breath into the vowel.
		var hard: bool = id in HARD
		if id in ["T", "D"] and _vowel(before) and _vowel(after) and stress[i + 1] == 0:
			p.ms = 28.0 * slow  # a flap, as in "water"
			p.loud = Vector3(8, 2, 1)
			p.from = Vector3(300, 1650, 2550)
			p.to = p.from
			out.append(p)
			continue
		p.ms = maxf(p.ms - 15.0, 25.0)
		out.append(p)
		var b := Part.new()
		b.id = id
		b.kind = Is.STOP
		b.from = p.from
		b.to = p.to
		b.band = id
		b.hiss = HISSES[id][2] * 0.7
		b.ms = (12.0 if not hard else 16.0) * 1.3
		if after == "SH" or after == "ZH":
			continue  # it bursts into the hiss
		out.append(b)
		if hard and (_vowel(after) or (after != "" and SOUNDS[after][0] == Is.GLIDE)) and before != "S":
			var h := Part.new()
			h.id = "HH"
			h.kind = Is.BREATH
			h.from = p.from
			h.to = p.to
			h.band = "HH"
			h.hiss = 2.5
			h.ms = (42.0 if stress[i + 1] > 0 or i == 0 else 24.0) * slow * 1.4
			out.append(h)


static func _vowel(id: String) -> bool:
	return PAIRS.has(id) or (SOUNDS.has(id) and SOUNDS[id][0] == Is.VOWEL)


static func _still(id: String) -> bool:
	return id != "" and not _vowel(id)


## The resonances glide from sound to sound, the voice rises on the stressed
## vowels and falls (or, for a question, climbs) toward the pause.
static func _tracks(parts: Array[Part], v: Vector4i, bends: Dictionary) -> Tracks:
	for i: int in parts.size():  # where each consonant's resonances lie depends on its vowel
		var p: Part = parts[i]
		if p.kind == -1 or p.kind == Is.VOWEL or p.kind == Is.GLIDE:
			continue
		var by: Part = null
		for j: int in [i + 1, i + 2, i + 3, i - 1, i - 2]:
			if j >= 0 and j < parts.size() and parts[j].kind in [Is.VOWEL, Is.GLIDE]:
				by = parts[j]
				break
			if j < i and by == null and (j < 0 or parts[j].kind == -1):
				break
		if by == null:
			continue
		var vowel: Vector3 = by.from if parts.find(by) > i else by.to
		if p.kind == Is.BREATH:
			p.from = vowel
			p.to = vowel
		elif LOCUS.has(p.id):
			p.from.y = float(LOCUS[p.id][0]) + float(LOCUS[p.id][1]) * vowel.y
			p.to = p.from
	var way := Tracks.new()
	var hz: float = 7650.0 / float(v.y)
	var flat: bool = bends.get("monotone", false)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(bends.get("seed", 0))
	var wobble: float = bends.get("wobble", 0.0)
	var tremble: float = bends.get("tremble", 0.0)
	var phrase: float = 0.0  # ms since the last pause
	var clock: float = 0.0
	for i: int in parts.size():
		var p: Part = parts[i]
		var n: int = p.frames()
		var prev: Part = parts[i - 1] if i > 0 else null
		var next: Part = parts[i + 1] if i + 1 < parts.size() else null
		var mark: String = _sign_after(parts, i)
		for k: int in n:
			var x: float = (float(k) + 0.5) / float(n)
			var f: Vector3 = p.from.lerp(p.to, smoothstep(0.25, 0.9, x))
			var a: Vector3 = p.loud
			var h: float = p.hiss
			if p.kind in [Is.VOWEL, Is.GLIDE, Is.NASAL]:
				f = _glide(f, prev, float(k) * 10.0, p, true)
				f = _glide(f, next, float(n - 1 - k) * 10.0, p, false)
				if prev == null or prev.kind == -1 or not prev.kind in [Is.VOWEL, Is.GLIDE, Is.NASAL]:
					a *= minf(0.55 + 0.45 * float(k), 1.0)
				if next == null or next.kind == -1:
					a *= minf(0.25 * float(n - k), 1.0)
			elif p.kind == Is.HISS or p.kind == Is.BREATH:
				h *= minf(0.5 + 0.5 * float(k), 1.0) * minf(0.4 + 0.3 * float(n - 1 - k), 1.0)
			way.f1.append(f.x * float(v.z) / 128.0)
			way.f2.append(f.y * float(v.w) / 128.0)
			way.f3.append(f.z)
			way.a1.append(a.x)
			way.a2.append(a.y)
			way.a3.append(a.z)
			way.hiss.append(h)
			way.band.append(p.band)
			var high: float = 1.0
			if not flat:
				high = 1.06 - 0.10 * minf(phrase / 2200.0, 1.0)
				if p.kind == Is.VOWEL and p.stress > 0:
					high += 1.0 * (0.13 if p.stress == 1 else 0.06) * sin(PI * x) * (1.4 if mark == "!" else 1.0)
				if next != null and (next.kind == -1 or (i + 2 < parts.size() and parts[i + 2].kind == -1 and p.kind == Is.VOWEL)):
					high += {"?": 0.35, ",": 0.06, "!": -0.12}.get(mark, -0.2) * x
			high += wobble * 0.16 * sin(clock * 0.031) + tremble * rng.randf_range(-0.09, 0.09)
			way.pitch.append(hz * maxf(high, 0.3))
			phrase += 10.0
			clock += 10.0
		if p.kind == -1:
			phrase = 0.0
	return way


static func _sign_after(parts: Array[Part], i: int) -> String:
	for j: int in range(i, parts.size()):
		if parts[j].kind == -1:
			return parts[j].end
	return "."


## `f` near the border to `by`, `ms` away from it: toward a consonant's place, or
## halfway to another open sound's.
static func _glide(f: Vector3, by: Part, ms: float, me: Part, before: bool) -> Vector3:
	if by == null or by.kind == -1:
		return f
	var open: bool = by.kind in [Is.VOWEL, Is.GLIDE]
	var wide: float = 30.0 if me.kind == Is.VOWEL else 20.0
	if ms >= wide:
		return f
	var other: Vector3 = by.to if before else by.from
	if by.kind == Is.BREATH:
		return f
	if me.kind == Is.NASAL:
		return f
	var share: float = (0.5 if open else 0.8) * (1.0 - ms / wide)
	return f.lerp(other, share)


static func _tables() -> void:
	_made.lock()
	if _sine.is_empty():
		var s := PackedFloat32Array()
		s.resize(256)
		for i: int in 256:
			s[i] = sin(TAU * float(i) / 256.0)
		for id: String in HISSES:
			_noise[id] = _hiss(HISSES[id][0], HISSES[id][1])
		_sine = s
	_made.unlock()


## Noise between two pitches, -1 to 1.
static func _hiss(low: float, high: float) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(low * 31.0 + high)
	var out := PackedFloat32Array()
	out.resize(4096)
	var w: float = TAU * sqrt(low * high) / float(RATE)
	var r: float = exp(-PI * (high - low) * 0.3 / float(RATE))
	var b := Vector2(2.0 * r * cos(w), -r * r)
	var y := Vector2.ZERO
	var z := Vector2.ZERO
	var sum: float = 0.0
	for i: int in 4300:  # twice through the same filter: steeper sides
		y = Vector2(rng.randfn() + b.x * y.x + b.y * y.y, y.x)
		z = Vector2(y.x - y.y * 0.5 + b.x * z.x + b.y * z.y, z.x)
		if i >= 204:
			out[i - 204] = z.x
			sum += z.x * z.x
	var k: float = 0.5 / sqrt(sum / 4096.0)
	for i: int in 4096:
		out[i] = clampf(out[i] * k, -1.0, 1.0)
	return out


static func _render(way: Tracks) -> PackedFloat32Array:
	_tables()
	var frames: int = way.f1.size()
	var total: int = frames * HOP
	var out := PackedFloat32Array()
	out.resize(total)
	var sine: PackedFloat32Array = _sine
	var fade := PackedFloat32Array()
	fade.resize(roundi(RATE * 0.05))
	for i: int in fade.size():
		fade[i] = exp(-PI * 140.0 * float(i) / float(RATE)) * 0.25
	var step: float = 256.0 / float(RATE)
	var at: int = 0
	while at < total:
		var k: int = floori(at / float(HOP))
		var n: int = mini(mini(int(float(RATE) / way.pitch[k]), fade.size()), total - at)
		var a1: float = way.a1[k]
		var a2: float = way.a2[k] * 1.15
		var a3: float = way.a3[k] * 0.6
		var h: float = way.hiss[k]
		if h > 0.0 or a1 == 0.0:
			n = mini(HOP - at % HOP, total - at) if a1 == 0.0 else n
		if a1 > 0.0:
			var w1: float = way.f1[k] * step
			var w2: float = way.f2[k] * step
			var w3: float = way.f3[k] * step
			for i: int in n:
				out[at + i] = roundf((a1 * sine[int(w1 * i) & 255] + a2 * sine[int(w2 * i) & 255] + (a3 if int(w3 * i) & 128 else -a3)) * fade[i])
		if h > 0.0:
			var bits: PackedFloat32Array = _noise[way.band[k]]
			var from: int = n >> 1 if a1 > 0.0 else 0
			h *= 0.4
			for i: int in range(from, n):
				out[at + i] += roundf(h * bits[(at + i) & 4095])
		at += n
	return out


## Evens the loudness and lays the mood's effects on: drive, echo, an end cut off.
static func _finish(wave: PackedFloat32Array, bends: Dictionary) -> PackedByteArray:
	var sum: float = 0.0
	var heard: int = 0
	for i: int in range(0, wave.size(), 3):
		var x: float = wave[i]
		if x != 0.0:
			sum += x * x
			heard += 1
	var gain: float = LOUD / maxf(sqrt(sum / maxf(float(heard), 1.0)), 0.001)
	var drive: float = bends.get("drive", 0.0)
	var echo: float = bends.get("echo", 0.0)
	var n: int = maxi(wave.size() - roundi(float(bends.get("cut", 0.0)) * RATE), 0)
	var late: int = roundi(0.13 * RATE)
	if drive > 0.0:
		for i: int in n:
			wave[i] = lerpf(wave[i], clampf(wave[i] * gain * 5.0, -0.2, 0.2) / gain, drive)
	if echo > 0.0:
		for i: int in range(late, n):
			wave[i] += wave[i - late] * echo
	var out := PackedByteArray()
	out.resize(n * 2)
	for i: int in n:
		out.encode_s16(i * 2, roundi(clampf(wave[i] * gain, -0.95, 0.95) * 32767.0))
	return out
