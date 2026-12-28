class_name BloodGouts
extends MultiMeshInstance3D
## Blood in the air (spec v2.9 2.3 to 2.6): what bursts out of a wound is what
## lands. A parcel is so many cubic metres of it that left together: it flies
## here, on the CPU, with drag, wind and gravity, and its way is looked at a
## stretch ahead. blood_drops.gdshader draws the BLOOD_DROPS drops it breaks up
## into along that very way, down to the plane it lands on, and where each of
## them comes down BloodField paints it (all three take the drops from
## blood_shapes.gdshaderinc). What does not stay on the surface goes on to
## BloodFlow. A wound within reach throws part of it at the mech.

const MAX: int = 320  ## parcels at once: 15,000 drops in the air in a storm that never ends (spec v2.9 7.1)
const DROPS: int = 48  ## blood_shapes.gdshaderinc's
const STRANDS: int = 6
const SEEDS: int = 256  ## as many ways to break up are worked out, each once
const GRAVITY: float = 24.0  ## m/s2
const STEP: float = 0.15  ## its way through the world is looked at in stretches this long (s)
const LONGEST: float = 9.0  ## s: whatever has met nothing by then is over the map's edge
## A wound this near (m) throws at the mech, this fast (m/s), but so that it is
## still seen coming from close by (s).
const REACH: float = 110.0
const HASTE: float = 70.0
const LEAST: float = 0.3
const AROUND := Vector2(1.3, 0.7)  ## how far (m) around the middle of the window it is thrown
const SPRAY: float = 0.0035  ## m3 of a parcel that reaches it
const NEAR: float = 30.0  ## m from the cabin within which it may land on the mech
const BOUND: float = 12.0  ## m before the glass from which on it is past the hull
const KEPT: int = 80  ## places only what bursts out of a kaiju gets: a crowd dying took them all, and none reached the window
const QUEUE: int = 128  ## parcels that may wait; past it one joins the waiting one nearest to it
const FILM: float = 0.004  ## m of blood a surface holds before the rest runs

var flow: BloodFlow = null
## Where all of it went (m3), for the mass balance: `poured` is the sum of the rest.
var poured: float = 0.0
var airborne: float = 0.0
var on_mech: float = 0.0
var lost: float = 0.0  ## off the map
var flying: int = 0  ## parcels in the air right now: neither still in the wound nor down
var _time: float = 0.0
var _live: int = 0
var _next: int = 0
var _waiting: Array[Array] = []  ## parcels for which there was no place: they leave a moment later
## Per parcel: where, how fast and when it left, its drops' size (m), how fast
## they stray (m/s), its seed, how long it takes to leave the wound, its drag,
## its volume; how far (age) the world ahead is known, when it meets it, what.
var _from := PackedVector3Array()
var _speed := PackedVector3Array()
var _born := PackedFloat32Array()
var _size := PackedFloat32Array()
var _stray := PackedFloat32Array()
var _seed := PackedInt32Array()
var _leave := PackedFloat32Array()
var _drag := PackedFloat32Array()
var _volume := PackedFloat32Array()
var _known := PackedFloat32Array()
var _meets := PackedFloat32Array()
var _hits: Array[Dictionary] = []
var _gone := PackedFloat32Array()
var _down := PackedByteArray()  ## it has landed: its last drops still come in
var _rows := PackedFloat32Array()  ## what the shader reads, 16 floats each
var _changed: bool = false
var _table: Image = null
var _table_tex: ImageTexture = null
var _wind := Vector3.ZERO
var _cabin_was := Transform3D.IDENTITY  ## the world seen from the cabin a frame ago
var _mat := ShaderMaterial.new()
static var _patterns: Array[PackedVector4Array] = []


func _init() -> void:
	name = "Gouts"
	_from.resize(MAX)
	_speed.resize(MAX)
	_born.resize(MAX)
	_size.resize(MAX)
	_stray.resize(MAX)
	_seed.resize(MAX)
	_leave.resize(MAX)
	_drag.resize(MAX)
	_volume.resize(MAX)
	_known.resize(MAX)
	_meets.resize(MAX)
	_hits.resize(MAX)
	_gone.resize(MAX)
	_down.resize(MAX)
	_rows.resize(MAX * 16)
	_patterns.resize(SEEDS)
	_table = Image.create_empty(4, MAX, false, Image.FORMAT_RGBAF)
	_table_tex = ImageTexture.create_from_image(_table)
	_mat.shader = load("res://shaders/blood_drops.gdshader") as Shader
	_mat.set_shader_parameter(&"flights", _table_tex)
	_mat.set_shader_parameter(&"gravity", GRAVITY)
	_mat.set_shader_parameter(&"blood", FluidProfile.get_profile(&"blood").fresh)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _drops_mesh()
	multimesh.instance_count = MAX
	multimesh.custom_aabb = AABB(Vector3.ONE * -2.0e4, Vector3.ONE * 4.0e4)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers |= Layers.RENDER_MIRROR
	visible = false


func _drops_mesh() -> ArrayMesh:
	var at := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	at.resize(DROPS * 4)
	for k: int in DROPS:
		uv.append_array([Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)])
		for c: int in [0, 1, 2, 0, 2, 3] as Array[int]:
			idx.append(k * 4 + c)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = at
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, _mat)
	return m


## blood_shapes.gdshaderinc's blood_drop for each drop of a parcel: which way
## it strays, its radius over the parcel's.
static func pattern(s: int) -> PackedVector4Array:
	if _patterns.is_empty():
		_patterns.resize(SEEDS)
	if _patterns[s].is_empty():
		for k: int in DROPS:
			var a: int = BloodField.scramble(s * 64 + k)
			var g: int = BloodField.scramble(s * 64 + 56 + k % STRANDS)
			var size: float = minf(exp((_rand(a, 4) + _rand(a, 5) - 1.0) * 2.1), 2.4)
			var own := Vector3(_rand(a, 1), _rand(a, 2), _rand(a, 3)) - Vector3.ONE * 0.5
			var strand := Vector3(_rand(g, 1), _rand(g, 2), _rand(g, 3)) - Vector3.ONE * 0.5
			var way: Vector3 = strand * 1.5 + own * 1.1 / maxf(size, 0.5)
			_patterns[s].append(Vector4(way.x, way.y, way.z, size))
	return _patterns[s]


static func _rand(s: int, k: int) -> float:
	return float(BloodField.scramble((s + k) & 0xFFFFFFFF) >> 8) / 16777216.0


## The radius drops have so that all of a parcel's together hold `volume`.
static func drop_size(s: int, volume: float) -> float:
	var sum: float = 0.0
	for d: Vector4 in pattern(s):
		sum += d.w * d.w * d.w
	return pow(volume / (4.18879 * sum), 1.0 / 3.0)


static func reach(drag: float, t: float) -> float:
	return (1.0 - exp(-drag * t)) / drag


static func apart(drag: float, t: float) -> float:
	return reach(drag, t) * lerpf(0.15, 1.0, smoothstep(0.0, 0.9, t))


## A burst of `volume` m3 out of `from`, whose y axis is the way out:
## `prof` says how many parcels, how fast, how wide. `carry`: how fast what it
## comes out of moves. `wait`: s until it starts. It goes before what only dribbles.
## Only a kaiju's is aimed at the pilot's window, a person's falls where it falls.
func burst(prof: BloodEmissionProfile, from: Transform3D, scale_by: float, volume: float, carry: Vector3, wait: float = 0.0) -> void:
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var grown: float = sqrt(scale_by)
	var aimed: float = prof.aimed / VfxManager.governor_particles if scale_by > 0.2 else 0.0  # as much on the glass, however few there are
	var n: int = maxi(ceili(prof.parcels * clampf(grown, 0.6, 1.6) * VfxManager.governor_particles), 1)
	var parts := PackedFloat32Array()
	var sum: float = 0.0
	for i: int in n:  # log-normal: a few hold most of it
		parts.append(exp(rng.randfn() * 0.8))
		sum += parts[i]
	var b: Basis = from.basis
	for i: int in n:
		var out: Vector3 = b * cone(rng, minf(prof.spread * grown, 85.0)) * prof.speed() * grown * rng.randf_range(0.6, 1.05)
		var at: Vector3 = from.origin + b.x * prof.sheet * grown * (rng.randf() - 0.5)
		throw(at, out + carry, volume * parts[i] / sum, prof.stray * grown, prof.leave * rng.randf_range(0.6, 1.2), wait + rng.randf() * prof.leave, aimed, false, scale_by > 0.2)


## A random way within `deg` of straight up, evenly over the cone.
static func cone(rng: RandomNumberGenerator, deg: float) -> Vector3:
	var turn: float = rng.randf() * TAU
	var tilt: float = sqrt(rng.randf()) * deg_to_rad(deg)
	return Vector3(sin(tilt) * cos(turn), cos(tilt), sin(tilt) * sin(turn))


## One parcel leaves `from` at `speed` in `wait` s; `aimed`: how likely it is
## thrown at a mech close by instead. `poured` counts it unless it only drips
## off what it lay on (BloodFlow). `first`: before others that wait.
func throw(from: Vector3, speed: Vector3, volume: float, stray: float, leave: float, wait: float = 0.0, aimed: float = 0.0, drips: bool = false,
		first: bool = false) -> void:
	if volume <= 0.0:
		return
	if not drips:
		poured += volume
	airborne += volume
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var s: int = rng.randi() % SEEDS
	var mech := GameState.mech as Mech
	if aimed > 0.0 and is_instance_valid(mech) and mech.cockpit != null and rng.randf() < aimed * _near(mech, from):
		var cab: Cockpit = mech.cockpit
		var way: Vector3 = cab.to_global(Vector3(rng.randfn() * AROUND.x, Cockpit.WINDOW_CENTER_Y + rng.randfn() * AROUND.y, Cockpit.WINDOW_Z)) - from
		if speed.normalized().dot(way.normalized()) > -0.3:
			_blow()
			# Only its spray gets that far, the rest falls short.
			var fine: float = minf(volume, SPRAY * rng.randf_range(0.4, 1.6))
			if volume > fine:
				_add([from, speed, volume - fine, stray, leave, wait, s, drag_of(drop_size(s, volume - fine))], first)
			s = rng.randi() % SEEDS
			volume = fine
			var drag: float = drag_of(drop_size(s, volume))
			var t: float = maxf(way.length() / HASTE, LEAST) * rng.randf_range(0.85, 1.35)
			var last: Vector3 = _wind - Vector3(0.0, GRAVITY / drag, 0.0)
			speed = last + (way + mech.velocity * (t + wait) - last * t) / reach(drag, t)
			stray = 0.8 / t  # it arrives a window wide
			leave *= 0.5
			_add([from, speed, volume, stray, leave, wait, s, drag_of(drop_size(s, volume))], true)
			return
	_add([from, speed, volume, stray, leave, wait, s, drag_of(drop_size(s, volume))], first)


## Small drops are held up by the air far sooner than big ones.
static func drag_of(size: float) -> float:
	return clampf(0.025 / maxf(size, 0.001), 0.06, 2.5)


## How likely blood from `from` comes at the mech: less the farther it is, and
## the bloodier its window already is.
func _near(mech: Mech, from: Vector3) -> float:
	var room: float = 1.0 - mech.cockpit.glass_state.blood
	return room * maxf(1.0 - mech.cockpit.global_position.distance_to(from) / REACH, 0.0)


func _room(first: bool) -> bool:
	return _live < (MAX if first else MAX - KEPT)


## `first`: before all that wait (what flies at the window can only meet it now).
func _add(p: Array, first: bool = false) -> void:
	if p.size() < 9:
		p.append(first)
	var i: int = _next
	var full: bool = not _room(first)
	while not full and _gone[i] > _time:
		i = (i + 1) % MAX
		full = i == _next
	if full:  # none of it is ever dropped, it waits
		if first and _waiting.size() < QUEUE * 3:
			_waiting.push_front(p)
			return
		if _waiting.size() < QUEUE:
			_waiting.append(p)
			return
		var at: Vector3 = p[0]
		var best: Array = _waiting[0]
		for q: Array in _waiting:
			if at.distance_squared_to(q[0] as Vector3) < at.distance_squared_to(best[0] as Vector3):
				best = q
		best[2] = float(best[2]) + float(p[2])
		return
	_next = (i + 1) % MAX
	_from[i] = p[0]
	_speed[i] = p[1]
	_volume[i] = p[2]
	_stray[i] = p[3]
	_leave[i] = p[4]
	_born[i] = _time + float(p[5])
	_seed[i] = p[6]
	_drag[i] = p[7]
	_size[i] = drop_size(_seed[i], _volume[i])
	_known[i] = 0.0
	_meets[i] = INF
	_down[i] = 0
	_gone[i] = _born[i] + LONGEST
	_row(i, Plane())
	_live += 1


func _row(i: int, land: Plane) -> void:
	var o: int = i * 16
	var row: Array[float] = [_from[i].x, _from[i].y, _from[i].z, _born[i], _speed[i].x, _speed[i].y, _speed[i].z, _drag[i],
		land.normal.x, land.normal.y, land.normal.z, land.d, _size[i], _stray[i], float(_seed[i]), _leave[i]]
	for k: int in 16:
		_rows[o + k] = row[k]
	_changed = true


## One in the air for a moment, so that its shader is compiled (VfxManager.prewarm).
func warm(at: Vector3) -> void:
	_add([at, Vector3.UP, 0.05, 1.0, 0.1, 0.0, 0, 0.3])
	var i: int = posmod(_next - 1, MAX)
	_known[i] = INF
	_volume[i] = 0.0
	_gone[i] = _time + 0.5


## The parcels in the air (some not yet let go).
func alive() -> int:
	return _live + _waiting.size()


func clear() -> void:
	_gone.fill(0.0)
	_waiting.clear()
	_live = 0
	poured = 0.0
	airborne = 0.0
	on_mech = 0.0
	lost = 0.0
	visible = false


## The streaming world moved everything by -by.
func shift(by: Vector3) -> void:
	_cabin_was = _cabin_was.translated_local(by)
	for p: Array in _waiting:
		p[0] = (p[0] as Vector3) - by
	for i: int in MAX:
		_from[i] -= by
		var land := Plane()
		if not _hits[i].is_empty():
			_hits[i]["position"] = (_hits[i]["position"] as Vector3) - by
			land = Plane(_hits[i]["normal"] as Vector3, _hits[i]["position"] as Vector3)
		if _gone[i] > _time:
			_row(i, land if _meets[i] < INF else Plane())


func _at(i: int, age: float) -> Vector3:
	var last: Vector3 = _wind - Vector3(0.0, GRAVITY / _drag[i], 0.0)
	return _from[i] + last * age + (_speed[i] - last) * reach(_drag[i], age)


func _speed_at(i: int, age: float) -> Vector3:
	var last: Vector3 = _wind - Vector3(0.0, GRAVITY / _drag[i], 0.0)
	return last + (_speed[i] - last) * exp(-_drag[i] * age)


func _blow() -> void:
	_wind = Vector3(WeatherManager.wind.x, 0.0, WeatherManager.wind.y)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"blood_gouts.process", probe_t0)


func _probed_process(delta: float) -> void:
	_time += delta
	flow.tick(delta)
	var mech := GameState.mech as Mech
	var cab: Cockpit = mech.cockpit if is_instance_valid(mech) else null
	var cabin: Transform3D = cab.global_transform.affine_inverse() if cab else Transform3D.IDENTITY
	if _live == 0 and _waiting.is_empty():
		flying = 0
		_cabin_was = cabin
		visible = false
		return
	_blow()
	_live = 0
	flying = 0
	var top: int = 0
	for i: int in MAX:
		if _gone[i] <= _time:
			if _down[i] == 0 and _volume[i] > 0.0:  # it never met anything
				airborne -= _volume[i]
				lost += _volume[i]
				_volume[i] = 0.0
			continue
		_live += 1
		top = i + 1
		var age: float = _time - _born[i]
		if age < 0.0 or _down[i] == 1:
			continue
		flying += 1
		_fly(i, age)
		if _down[i] == 0 and cab:
			var at: Vector3 = _at(i, age)
			if cab.global_position.distance_squared_to(at) < NEAR * NEAR:
				_meet_mech(i, mech, _at(i, maxf(age - delta, 0.0)), at, cabin, delta)
	while not _waiting.is_empty() and _room(_waiting[0][8]):
		var p: Array = _waiting.pop_front()
		_add(p, p[8])
		top = MAX
	_cabin_was = cabin
	visible = _live > 0
	multimesh.visible_instance_count = top
	_mat.set_shader_parameter(&"now", _time)
	_mat.set_shader_parameter(&"wind", _wind)
	if _changed:
		_changed = false
		_table.set_data(4, MAX, false, Image.FORMAT_RGBAF, _rows.to_byte_array())
		_table_tex.update(_table)


## Looks at the next stretch of its way once it gets there, and comes down
## where that meets the world.
func _fly(i: int, age: float) -> void:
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
		_row(i, Plane(hit["normal"] as Vector3, hit["position"] as Vector3))
	if age >= _meets[i] + _leave[i] * 0.4:
		var way: Vector3 = _speed_at(i, _meets[i])
		flow.land(_hits[i]["position"] as Vector3, _hits[i]["normal"] as Vector3, way, _volume[i], _size[i],
			_stray[i] * apart(_drag[i], _meets[i]), _seed[i])
		_end(i)


## Its way over the last frame, `a` to `b`: across a pane it lands there,
## else on whatever of the hull it meets.
func _meet_mech(i: int, mech: Mech, a: Vector3, b: Vector3, cabin: Transform3D, delta: float) -> void:
	var from: Vector3 = _cabin_was * a
	var to: Vector3 = cabin * b
	for k: int in mech.cockpit.glass_regions.size():
		var pane: GlassRegion = mech.cockpit.glass_regions[k]
		var at: Vector3 = pane.crossing(from, to)
		if at.z <= 1.0:
			if not pane.shattered:
				mech.cockpit.splash(k, Vector2(at.x, at.y), (to - from) * pane.local_basis / maxf(delta, 0.001), _size[i],
					_stray[i] * apart(_drag[i], _time - _born[i]), _seed[i])
			on_mech += _volume[i]
			_row(i, Plane(mech.cockpit.global_basis.z * -1.0, a))
			_end(i)
			return
		if (at.z - 1.0) * from.distance_to(to) < BOUND:
			return
	var hit: Dictionary = VfxManager.ray(a, b, Layers.MECH_HITBOX)
	if not hit.is_empty() and (hit["collider"] as Node).get_meta(&"damage_target", null) == mech:
		mech.splash_blood(hit["position"] as Vector3, _stray[i] * apart(_drag[i], _time - _born[i]), _size[i])
		on_mech += _volume[i]
		_row(i, Plane(hit["normal"] as Vector3, hit["position"] as Vector3))
		_end(i)


func _end(i: int) -> void:
	airborne -= _volume[i]
	_down[i] = 1
	_gone[i] = _time + _leave[i] + 0.2
