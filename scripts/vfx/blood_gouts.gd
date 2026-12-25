class_name BloodGouts
extends MultiMeshInstance3D
## What bursts out of a kaiju and what lands is the same blood (user request):
## a gout is a strand that flies here, on the CPU, and comes down exactly where
## it is seen to: a splat or a pool on the ground, runs down a wall, on the
## mech's armor, or on the very spot of the window it crosses. A wound within
## reach throws part of its gouts at the mech. All are one draw call: an
## instance's "transform" holds a flight and gout.gdshader bends the strand
## along it.

const MAX: int = 192
const GRAVITY: float = 24.0  ## m/s2
const WIND: float = 0.3  ## m/s2 of push per m/s of wind
const TAIL: float = 0.2  ## how long (s) a strand trails behind its head
const TAIL_AIMED: float = 0.12
const STEP: float = 0.15  ## its way through the world is looked at in stretches this long (s)
const LONGEST: float = 8.0  ## s: whatever has met nothing by then is gone
const LET_GO: float = 0.3  ## s a burst takes to leave the wound
const BREAKS: int = 3  ## what a gout thrown at the mech sheds on the way, at most
## A wound this near (m) throws at the mech, this fast (m/s), but so that it is
## still seen coming from close by (s).
const REACH: float = 110.0
const HASTE: float = 70.0
const LEAST: float = 0.3
const AROUND := Vector2(1.5, 0.8)  ## how far (m) around the middle of the window it is thrown
const NEAR: float = 30.0  ## m from the cabin within which it may land on the mech
const BOUND: float = 12.0  ## m before the glass from which on it is past the hull

var _time: float = 0.0
var _live: int = 0
var _next: int = 0
var _jets: Array[Dictionary] = []
## Per gout: where, how fast and when it left, its size, the splat it makes on
## the ground, how far (age) the world ahead is known, when it meets it and
## what, when it landed and when it is gone.
var _from := PackedVector3Array()
var _speed := PackedVector3Array()
var _born := PackedFloat32Array()
var _size := PackedFloat32Array()
var _splat := PackedFloat32Array()
var _tail := PackedFloat32Array()
var _known := PackedFloat32Array()
var _meets := PackedFloat32Array()
var _hits: Array[Dictionary] = []
var _landed := PackedFloat32Array()
var _gone := PackedFloat32Array()
var _buffer := PackedFloat32Array()
var _fall := Vector3(0.0, -GRAVITY, 0.0)
var _cabin_was := Transform3D.IDENTITY  ## the world seen from the cabin a frame ago
var _mat := ShaderMaterial.new()


func _init() -> void:
	name = "Gouts"
	_from.resize(MAX)
	_speed.resize(MAX)
	_born.resize(MAX)
	_size.resize(MAX)
	_splat.resize(MAX)
	_tail.resize(MAX)
	_known.resize(MAX)
	_meets.resize(MAX)
	_hits.resize(MAX)
	_landed.resize(MAX)
	_gone.resize(MAX)
	_buffer.resize(MAX * 12)
	var strip := QuadMesh.new()
	strip.subdivide_depth = 12
	_mat.shader = load("res://shaders/gout.gdshader") as Shader
	_mat.set_shader_parameter(&"splat_tex", load(EffectLibrary.BLOOD_DIR + "splats.png"))
	_mat.set_shader_parameter(&"blood", FluidProfile.get_profile(&"blood").fresh)
	strip.material = _mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = strip
	multimesh.instance_count = MAX
	multimesh.custom_aabb = AABB(Vector3.ONE * -2.0e4, Vector3.ONE * 4.0e4)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers |= Layers.RENDER_MIRROR
	visible = false


## A spray's gouts: a burst's at once, a jet's or a shower's (`dur` > 0) as
## long as it lasts, out of `fx` wherever that goes. `ratio`: the share of them
## the gore setting and the effect budget leave.
func pour(prof: SprayProfile, fx: Node3D, scale_by: float, dur: float, ratio: float) -> void:
	if prof.gouts <= 0.0:
		return
	_blow()
	if dur > 0.0:
		_jets.append({"prof": prof, "fx": fx.get_instance_id(), "scale": scale_by, "dur": dur, "ratio": ratio, "t": 0.0, "owed": 0.0})
		return
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	for i: int in ceili(prof.gouts * clampf(sqrt(scale_by), 0.6, 1.6) * ratio):
		_throw(prof, fx, scale_by, rng.randf() * LET_GO)


func _blow() -> void:
	var wind: Vector2 = WeatherManager.wind * WIND
	_fall = Vector3(wind.x, -GRAVITY, wind.y)
	_mat.set_shader_parameter(&"fall", _fall)


func _throw(prof: SprayProfile, fx: Node3D, by: float, wait: float) -> void:
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var from: Vector3 = fx.global_position
	var b: Basis = fx.global_basis.orthonormalized()
	var grown: float = sqrt(by)
	from += b.x * prof.sheet * grown * (rng.randf() - 0.5)
	if prof.area > 0.0:  # a storm falls from a disc
		var r: float = prof.area * grown * sqrt(rng.randf())
		from += Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * r
	var mech := GameState.mech as Mech
	if is_instance_valid(mech) and mech.cockpit != null and rng.randf() < prof.aimed * _near(mech, from, prof):
		var cab: Cockpit = mech.cockpit
		var to: Vector3 = cab.to_global(Vector3(rng.randfn() * AROUND.x, Cockpit.WINDOW_CENTER_Y + rng.randfn() * AROUND.y, Cockpit.WINDOW_Z))
		var way: Vector3 = to - from
		var there: bool = b.y.dot(way.normalized()) > -0.3
		if prof.area > 0.0:  # over the mech: it drives into the window
			there = true
			from = cab.to_global(Vector3(rng.randfn() * 8.0, 40.0, -rng.randf_range(20.0, 40.0)))
			way = to - from
		if there:
			var t: float = maxf(way.length() / HASTE, LEAST) * rng.randf_range(0.85, 1.35)
			var size: float = lerpf(0.1, 0.42, pow(rng.randf(), 2.0))
			for k: int in 1 + rng.randi() % (BREAKS + 1):
				_add(from, (way + mech.velocity * (t + wait)) / t - _fall * t * 0.5, size, prof.splat_size * 0.5, wait, TAIL_AIMED * (1.0 if k == 0 else 0.6))
				size *= rng.randf_range(0.4, 0.8)
				t *= rng.randf_range(1.02, 1.1)
				way += Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.35
			return
	var out := Vector3.DOWN
	if prof.area <= 0.0:
		var turn: float = rng.randf() * TAU
		var tilt: float = rng.randf() * deg_to_rad(minf(prof.spread * grown, 85.0))
		out = b * Vector3(sin(tilt) * cos(turn), cos(tilt), sin(tilt) * sin(turn)) * prof.speed() * grown * rng.randf_range(0.7, 1.05)
	_add(from, out, rng.randf_range(prof.size_min, prof.size_max) * clampf(by, 0.7, 1.6), prof.splat_size * by * rng.randf_range(0.7, 1.1), wait)


## How likely blood from `from` comes at the mech: less the farther it is, and
## a storm's on a mech under it, and the bloodier its window already is.
func _near(mech: Mech, from: Vector3, prof: SprayProfile) -> float:
	var room: float = 1.0 - float(mech.cockpit.glass_state.splats.size()) / GlassState.MAX_SPLATS
	var way: Vector3 = mech.cockpit.global_position - from
	if prof.area > 0.0:
		return room if Vector2(way.x, way.z).length() < prof.area * 1.5 else 0.0
	return room * maxf(1.0 - way.length() / REACH, 0.0)


func _add(from: Vector3, speed: Vector3, size: float, splat: float, wait: float, tail: float = TAIL) -> void:
	var i: int = _next
	while _gone[i] > _time:  # a free place, or none: the blood in the air is enough
		i = (i + 1) % MAX
		if i == _next:
			return
	_next = (i + 1) % MAX
	_from[i] = from
	_speed[i] = speed
	_born[i] = _time + wait
	_size[i] = size
	_splat[i] = splat
	_tail[i] = tail
	_known[i] = 0.0
	_meets[i] = INF
	_landed[i] = INF
	_gone[i] = _born[i] + LONGEST
	_live += 1


## One in the air for a moment, so that its shader is compiled (VfxManager.prewarm).
func warm(at: Vector3) -> void:
	_add(at, Vector3.UP, 1.0, 0.0, 0.0)
	var i: int = posmod(_next - 1, MAX)
	_known[i] = INF
	_gone[i] = _time + 0.5


## The gouts in the air (some not yet let go).
func alive() -> int:
	return _live


func clear() -> void:
	_gone.fill(0.0)
	_jets.clear()
	_live = 0
	visible = false


## The streaming world moved everything by -by.
func shift(by: Vector3) -> void:
	_cabin_was = _cabin_was.translated_local(by)
	for i: int in MAX:
		_from[i] -= by
		if not _hits[i].is_empty():
			_hits[i]["position"] = (_hits[i]["position"] as Vector3) - by


func _at(i: int, age: float) -> Vector3:
	return _from[i] + _speed[i] * age + _fall * (age * age * 0.5)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"blood_gouts.process", probe_t0)


func _probed_process(delta: float) -> void:
	_time += delta
	var mech := GameState.mech as Mech
	var cab: Cockpit = mech.cockpit if is_instance_valid(mech) else null
	var cabin: Transform3D = cab.global_transform.affine_inverse() if cab else Transform3D.IDENTITY
	if _live == 0 and _jets.is_empty():
		_cabin_was = cabin
		return
	_blow()
	for k: int in range(_jets.size() - 1, -1, -1):
		_feed(k, delta)
	_live = 0
	for i: int in MAX:
		var o: int = i * 12
		_buffer[o + 1] = 0.0
		if _gone[i] <= _time:
			continue
		_live += 1
		var age: float = _time - _born[i]
		if age < 0.0:
			continue
		var at: Vector3 = _at(i, age)
		var speed: Vector3 = _speed[i] + _fall * age
		if _landed[i] == INF:
			_fly(i, age, speed)
			if _landed[i] == INF and cab and cab.global_position.distance_squared_to(at) < NEAR * NEAR:
				_meet_mech(i, mech, _at(i, maxf(age - delta, 0.0)), at, cabin)
		_buffer[o] = speed.x
		_buffer[o + 4] = speed.y
		_buffer[o + 8] = speed.z
		_buffer[o + 1] = _size[i]
		_buffer[o + 5] = maxf(_time - _landed[i], 0.0)  # its tail still comes in
		_buffer[o + 9] = minf(age, _tail[i])
		_buffer[o + 2] = fposmod(_born[i] * 7.31 + float(i) * 0.137, 1.0)
		_buffer[o + 6] = age
		_buffer[o + 3] = at.x
		_buffer[o + 7] = at.y
		_buffer[o + 11] = at.z
	_cabin_was = cabin
	visible = _live > 0
	if visible:
		multimesh.buffer = _buffer


## A jet's surges, a storm's shower.
func _feed(k: int, delta: float) -> void:
	var j: Dictionary = _jets[k]
	var fx: Node3D = instance_from_id(int(j["fx"])) as Node3D if is_instance_id_valid(int(j["fx"])) else null
	var prof: SprayProfile = j["prof"]
	j["t"] = float(j["t"]) + delta
	if fx == null or float(j["t"]) >= float(j["dur"]):
		_jets.remove_at(k)
		return
	j["owed"] = float(j["owed"]) + prof.gouts * float(j["ratio"]) * delta \
		* EffectLibrary.pulse_pressure(float(j["t"]), float(j["dur"]), prof.pulse_hz, prof.decay)
	while float(j["owed"]) >= 1.0:
		j["owed"] = float(j["owed"]) - 1.0
		_throw(prof, fx, float(j["scale"]), 0.0)


## Looks at the next stretch of its way once it gets there, and comes down
## where that meets the world.
func _fly(i: int, age: float, speed: Vector3) -> void:
	while age >= _known[i]:
		var a: Vector3 = _at(i, _known[i])
		var b: Vector3 = _at(i, _known[i] + STEP)
		var hit: Dictionary = VfxManager.ray(a, b)
		if hit.is_empty():
			_known[i] += STEP
			continue
		_meets[i] = _known[i] + STEP * a.distance_to(hit["position"] as Vector3) / maxf(a.distance_to(b), 0.01)
		_hits[i] = hit
		_known[i] = INF
	if age >= _meets[i]:
		VfxManager.blood_lands(_hits[i]["position"] as Vector3, _hits[i]["normal"] as Vector3, speed, _splat[i])
		_end(i)


## Its way over the last frame, `a` to `b`: across a pane it lands there,
## else on whatever of the hull it meets.
func _meet_mech(i: int, mech: Mech, a: Vector3, b: Vector3, cabin: Transform3D) -> void:
	var from: Vector3 = _cabin_was * a
	var to: Vector3 = cabin * b
	for k: int in mech.cockpit.glass_regions.size():
		var pane: GlassRegion = mech.cockpit.glass_regions[k]
		var at: Vector3 = pane.crossing(from, to)
		if at.z <= 1.0:
			if not pane.shattered:
				mech.cockpit.splash(k, Vector2(at.x, at.y), (to - from) * pane.local_basis, _size[i])
			_end(i)
			return
		if (at.z - 1.0) * from.distance_to(to) < BOUND:
			return
	var hit: Dictionary = VfxManager.ray(a, b, Layers.MECH_HITBOX)
	if not hit.is_empty() and (hit["collider"] as Node).get_meta(&"damage_target", null) == mech:
		mech.splash_blood(hit["position"] as Vector3, _size[i] * 2.2)
		_end(i)


func _end(i: int) -> void:
	_landed[i] = _time
	_gone[i] = _time + _tail[i]
