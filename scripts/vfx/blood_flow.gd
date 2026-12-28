class_name BloodFlow
extends RefCounted
## What blood does once it has landed (spec v2.9 3.4): it leaves its mark
## (BloodField), and what the surface does not hold runs down a slope or a
## wall, round its edges, in rivulets that join, falls in drops from the lower
## edge and gathers in pools on the flat, which spread. Volumes are kept in
## m3 all the way, so that as much lies somewhere as was poured. This is the
## first thing the governor thins out (`detail`): what is not followed drop by
## drop lies in the nearest pool at once.

const FLAT: float = 0.985  ## a surface's normal.y from which on blood stays where it is
const RUNS: int = 96  ## rivulets followed at once, at full detail
const FAR: float = 220.0  ## m from the eye beyond which nothing is followed
const TICK: float = 0.05  ## s, at full detail
const LAYER: float = 0.0022  ## m of blood a rivulet leaves behind
const DEEP: float = 0.035  ## m a pool stands
const POOLED: float = 0.02  ## m3 below which it is a wet patch, no pool
const SOAK: Dictionary[StringName, float] = {&"ground": 0.006, &"wall": 0.003}  ## m of it a surface holds where a parcel hits

var field: BloodField = null
var gouts: BloodGouts = null
var detail: float = 1.0  ## 0: none is followed (Reduced gore, the governor's floor)
## m3 that dried on where it hit, that runs, that stands in pools.
var landed: float = 0.0
var running: float = 0.0
var pooled: float = 0.0
## A rivulet: id (its mark), at (scene, its lower end), up, way, wide, volume,
## long (this mark's), wait.
var _runs: Array[Dictionary] = []
## A pool: id, at (scene), volume, wide, up.
var _pools: Array[Dictionary] = []
var _growing: Array[Dictionary] = []  ## those that still spread
var _clock: float = 0.0


func clear() -> void:
	_runs.clear()
	_pools.clear()
	_growing.clear()
	landed = 0.0
	running = 0.0
	pooled = 0.0


func shift(by: Vector3) -> void:
	for a: Dictionary in _runs + _pools:
		a["at"] = (a["at"] as Vector3) - by


func rivulets() -> int:
	return _runs.size()


## A parcel comes down: `way` its speed (m/s), `spread` how far (m) its drops
## have strayed, `size` their radius.
func land(at: Vector3, up: Vector3, way: Vector3, volume: float, size: float, spread: float, seed_of: int) -> void:
	var fast: float = way.length()
	var down: float = clampf(-way.normalized().dot(up), 0.12, 1.0)
	# How hard it comes apart: more the faster and the bigger (a Weber number's root).
	var fierce: float = clampf(sqrt(size) * fast * down / 14.0, 0.0, 1.0)
	var round_it: float = (spread * 1.5 + size * 5.0) * minf(1.0 / down, 2.5)
	field.mark(BloodField.Kind.SPLAT, at, up, way, 1.0 / down, size, spread, seed_of, fierce, clampf(size * 9.0, 0.15, 1.2) * (1.0 if up.y > 0.7 else 0.35), BloodGouts.DROPS,
		0.45 if up.y > 0.7 else 1.3, round_it)
	var wall: bool = up.y < 0.7
	var held: float = minf(volume, PI * pow(spread * 0.5 + size * 2.0, 2.0) / down * (SOAK[&"wall"] if wall else SOAK[&"ground"]))
	landed += held
	AudioManager.play_3d(&"blood_splash", at, pow(volume, 1.0 / 3.0))
	volume -= held
	if up.y >= FLAT:
		_gather(at, up, volume)
		return
	if up.y < -0.2:  # an underside: it drips straight off again
		gouts.throw(at + Vector3.DOWN * 0.2, Vector3.DOWN, volume, 0.5, 0.3, 0.0, 0.0, true)
		return
	# The biggest drops have the most to give: they run on from where they hit.
	var many: int = clampi(ceili(4.0 * detail), 0, 4)
	if many == 0 or not _near(at):
		landed += volume
		return
	var flight: Vector3 = way.normalized()
	var drops: PackedVector4Array = BloodGouts.pattern(seed_of)
	var order: Array[int] = []
	for k: int in drops.size():
		order.append(k)
	order.sort_custom(func(a: int, b: int) -> bool: return drops[a].w > drops[b].w)
	for j: int in many:
		var d: Vector4 = drops[order[j]]
		var o: Vector3 = Vector3(d.x, d.y, d.z) * spread
		o -= flight * (o.dot(up) / minf(flight.dot(up), -0.12))
		_run(at + o, up, volume / many, size * d.w * 0.55)


## Whether a foot set down `at` steps into a pool.
func stands_at(at: Vector3) -> bool:
	return _pools.any(func(a: Dictionary) -> bool: return (a["at"] as Vector3).distance_to(at) < float(a["wide"]) + 1.0)


func _near(at: Vector3) -> bool:
	return at.distance_to(field._eye() - WorldOrigin.offset) < FAR * maxf(detail, 0.25)


## A rivulet starts at `at` on a surface with normal `up`.
func _run(at: Vector3, up: Vector3, volume: float, wide: float) -> void:
	running += volume
	wide = clampf(wide, 0.05, 0.4)
	for r: Dictionary in _runs:  # it meets another: they go on as one
		if (r["at"] as Vector3).distance_squared_to(at) < pow(wide + float(r["wide"]) + 0.15, 2.0):
			r["volume"] = float(r["volume"]) + volume
			r["wide"] = minf(sqrt(pow(float(r["wide"]), 2.0) + wide * wide), 0.5)
			return
	if _runs.size() >= RUNS * detail:
		running -= volume
		landed += volume
		return
	_runs.append({"id": -1, "at": at, "up": up, "volume": volume, "wide": wide, "long": 0.0, "seed": RunRng.stream(&"fx").randi() % 60000})
	_begin(_runs[-1])


## The next straight stretch of a rivulet: a mark of its own.
func _begin(r: Dictionary) -> void:
	var up: Vector3 = r["up"]
	r["way"] = Vector3.DOWN.slide(up).normalized()
	r["from"] = r["at"]
	r["long"] = 0.0
	r["known"] = 0.0
	r["id"] = field.mark(BloodField.Kind.RUN, r["at"] as Vector3, up, r["way"] as Vector3, 1.0, float(r["wide"]), 0.0, int(r["seed"]),
		0.05, clampf(float(r["wide"]) * 6.0, 0.4, 1.5), 0.0, 0.8, float(r["wide"]) * 5.0)


func tick(delta: float) -> void:
	if _runs.is_empty() and _growing.is_empty():
		return
	_clock += delta
	var every: float = TICK / maxf(detail, 0.2)
	if _clock < every:
		return
	var dt: float = _clock
	_clock = 0.0
	for k: int in range(_runs.size() - 1, -1, -1):
		if _down(_runs[k], dt):
			_runs.remove_at(k)
	for k: int in range(_growing.size() - 1, -1, -1):
		if _spread(_growing[k], dt):
			_growing.remove_at(k)


## Moves one on; true when it has come to its end.
func _down(r: Dictionary, dt: float) -> bool:
	var wide: float = r["wide"]
	var way: Vector3 = r["way"]
	var up: Vector3 = r["up"]
	var have: float = r["volume"]
	# Gravity against its stickiness: the more there is of it, the faster.
	var fast: float = clampf(way.y * -1.0, 0.05, 1.0) * clampf(3.0 * sqrt(have / (wide * 0.06)), 0.25, 5.0)
	var step: float = minf(fast * dt, have / (2.0 * wide * LAYER))
	var long: float = float(r["long"]) + step
	while long > float(r["known"]):  # does the surface go on?
		var ahead: Vector3 = (r["from"] as Vector3) + way * (float(r["known"]) + 0.6)
		var hit: Dictionary = VfxManager.ray(ahead + up * 0.5, ahead - up * 0.7)
		if hit.is_empty():
			return _over(r)
		if (hit["normal"] as Vector3).dot(up) < 0.96 or absf(((hit["position"] as Vector3) - ahead).dot(up)) > 0.12:
			r["at"] = hit["position"]
			r["up"] = hit["normal"]
			field.grow(int(r["id"]), float(r["known"]) + 0.3, false, wide * 5.0)
			var on: Vector3 = Vector3.DOWN.slide(hit["normal"] as Vector3)
			if (hit["normal"] as Vector3).y >= FLAT or Vector2(on.x, on.z).dot(Vector2(way.x, way.z)) < -0.02:  # or a valley
				running -= have
				_gather(hit["position"] as Vector3, hit["normal"] as Vector3, have)
				return true
			if (hit["normal"] as Vector3).y < -0.2:
				return _over(r)
			_begin(r)
			return false
		r["known"] = float(r["known"]) + 0.6
		for o: Dictionary in _runs:  # it runs into another
			if not is_same(o, r) and (o["at"] as Vector3).distance_squared_to(r["at"] as Vector3) < pow(wide + float(o["wide"]) + 0.1, 2.0):
				o["volume"] = float(o["volume"]) + have
				o["wide"] = minf(sqrt(pow(float(o["wide"]), 2.0) + wide * wide), 0.5)
				field.grow(int(r["id"]), maxf(float(r["long"]), 0.05), true, wide * 5.0)
				return true
	var left: float = minf(step * 2.0 * wide * LAYER, have)
	r["volume"] = have - left
	running -= left
	landed += left
	r["long"] = long
	r["at"] = (r["from"] as Vector3) + way * long
	var done: bool = float(r["volume"]) <= 1.0e-5
	field.grow(int(r["id"]), maxf(long, 0.05), done, wide * 5.0)
	return done


## Over the edge: what is left falls in drops.
func _over(r: Dictionary) -> bool:
	field.grow(int(r["id"]), maxf(float(r["known"]), 0.05), true, float(r["wide"]) * 5.0)
	running -= float(r["volume"])
	gouts.throw((r["at"] as Vector3) + (r["up"] as Vector3) * 0.25, Vector3.DOWN * 0.5, float(r["volume"]), 0.12, 0.8, 0.0, 0.0, true)
	return true


## On the flat: into a pool that is there, or a new one where it is lowest.
func _gather(at: Vector3, up: Vector3, volume: float) -> void:
	for p: Dictionary in _pools:
		if (p["at"] as Vector3).distance_to(at) < float(p["wide"]) + 1.2:
			p["volume"] = float(p["volume"]) + volume
			if not bool(p["grows"]):
				p["grows"] = true
				_growing.append(p)
			pooled += volume
			return
	if volume < POOLED:
		landed += volume
		return
	pooled += volume
	var low: Vector3 = VfxManager._low_point(at, 1.5)
	var pool: Dictionary = {"at": low, "volume": volume, "wide": 0.2, "grows": true}
	pool["id"] = field.mark(BloodField.Kind.POOL, low, up, Vector3.RIGHT, 1.0, 0.0, 0.0, RunRng.stream(&"fx").randi() % 60000,
		0.2, 1.2, 0.0, 0.45, 1.0)
	_pools.append(pool)
	_growing.append(pool)
	if detail <= 0.0:
		_spread(pool, 60.0)


## How wide a pool of `volume` gets; on rain-wet ground it mixes and runs wider.
static func pool_width(volume: float) -> float:
	return sqrt(volume / (PI * DEEP)) * (1.0 + 0.8 * clampf(WeatherManager.rain, 0.0, 1.0))


## True once it lies still.
func _spread(p: Dictionary, dt: float) -> bool:
	var to: float = pool_width(float(p["volume"]))
	var wide: float = p["wide"]
	wide = maxf(lerpf(to, wide, exp(-dt * 0.5)), wide)
	p["wide"] = wide
	p["grows"] = wide < to * 0.99
	if wide >= float(p.get("shown", 0.0)) * 1.03:  # a repaint for every few centimetres will do
		p["shown"] = wide
		field.grow(int(p["id"]), wide, false, wide * 1.7)
	return not bool(p["grows"])
