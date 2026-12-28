class_name ShredFlight
extends Node3D
## Torn flesh in the air (DebrisPool's soft looks): small and many, so without
## bodies. A MultiMesh instance per shred holds where it left, how fast and
## when; torn_piece.gdshader flies it along that arc and turns it. Here a ray
## looks along the next LOOK frames of the arc: a wall stops it and it drops
## down it, on ground it stays, and `landed` hands it over for good.

const ROOM: int = 512  ## shreds of one look in the air
const LOOK: int = 12  ## physics frames a ray looks ahead
const HOLD: int = 90  ## and how often those that lie are handed over: every hand-over redraws a block
const SOLID: int = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE

## Shreds that lie where `xf` (this node's space) says from now on: look, transform.
var landed: Callable

class Flock:
	var mm: MultiMesh = null
	var mat: ShaderMaterial = null
	var free := PackedInt32Array()

class Shred:
	var look: int = 0
	var i: int = 0  ## its instance
	var from := Vector3.ZERO
	var vel := Vector3.ZERO
	var left: float = 0.0  ## when it left `from` (_clock)
	var seen: float = 0.0  ## how much of its flight the rays have seen, s
	var lies: Basis  ## how it will lie, with its size
	var legs: int = 0
	var then: Array = []  ## it hangs on a wall, and flies on from here, so fast

var _flocks: Dictionary = {}  ## look -> Flock
var _due: Array[Array] = []  ## Shreds, by the physics frame (of LOOK) they look ahead in
var _down: Array[Array] = []  ## [Shred, where it lies]
var _clock: float = 0.0


func _init() -> void:
	name = "ShredFlight"
	for i: int in LOOK:
		_due.append([])


func add_look(look: int, mesh: Mesh, mat: ShaderMaterial) -> void:
	var f := Flock.new()
	f.mm = MultiMesh.new()
	f.mm.transform_format = MultiMesh.TRANSFORM_3D
	f.mm.use_colors = true
	f.mm.use_custom_data = true
	f.mm.mesh = mesh
	f.mm.instance_count = ROOM
	f.mm.custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)
	f.mat = mat.duplicate() as ShaderMaterial
	f.mat.set_shader_parameter(&"flying", true)
	for i: int in ROOM:
		f.mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		f.free.append(i)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = f.mm
	mmi.material_override = f.mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	_flocks[look] = f


func flying() -> int:
	return _due.reduce(func(n: int, a: Array) -> int: return n + a.size(), 0) + _down.size()


## A shred leaves `from` (this node's space) at `vel`; `lies` is how it comes to rest, its size with it.
func throw(look: int, from: Vector3, lies: Basis, vel: Vector3) -> void:
	var f: Flock = _flocks[look]
	if f.free.is_empty():
		_hand_over()
	if f.free.is_empty():  # ponytail: more than ROOM of one shape at once and the rest are just there; raise ROOM if it shows
		landed.call(look, Transform3D(lies, from), false)
		return
	var s := Shred.new()
	s.look = look
	s.i = f.free[-1]
	f.free.remove_at(f.free.size() - 1)
	s.lies = lies
	_leg(s, from, vel, _clock)
	if _look(s):
		(_due[Engine.get_physics_frames() % LOOK] as Array).append(s)
	set_physics_process(true)
	set_process(true)


## `s` flies on from `from`.
func _leg(s: Shred, from: Vector3, vel: Vector3, when: float) -> void:
	s.from = from
	s.vel = vel
	s.left = when
	s.seen = 0.0
	var f: Flock = _flocks[s.look]
	f.mm.set_instance_transform(s.i, Transform3D(s.lies, from))
	f.mm.set_instance_custom_data(s.i, Color(vel.x, vel.y, vel.z, when))
	f.mm.set_instance_color(s.i, Color(1e6, 0.0, 0.0, 0.0))


static func at(s: Shred, t: float) -> Vector3:
	return s.from + s.vel * t + Vector3.DOWN * (0.5 * BloodGouts.GRAVITY * t * t)


## Whether what `s` flies through until its next turn is free; else where it stops.
func _look(s: Shred) -> bool:
	var to: float = maxf(_clock - s.left, 0.0) + 2.0 * LOOK / Engine.physics_ticks_per_second
	var a: Vector3 = to_global(at(s, s.seen))
	var b: Vector3 = to_global(at(s, to))
	var q := PhysicsRayQueryParameters3D.create(a, b, SOLID)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		s.seen = to
		return b.y > -200.0
	var where: Vector3 = hit["position"]
	var n: Vector3 = hit["normal"]
	var t: float = lerpf(s.seen, to, a.distance_to(where) / maxf(a.distance_to(b), 0.001))
	if n.y < 0.5 and s.legs < 4:  # it slaps against a wall and drops down it
		s.legs += 1
		s.seen = t
		s.then = [at(s, t) + n * 0.2, n * 1.5 + Vector3(s.vel.x, 0.0, s.vel.z).slide(n) * 0.15]
		(_flocks[s.look] as Flock).mm.set_instance_color(s.i, Color(t, 0.0, 0.0, 0.0))
		return true
	var up: Vector3 = n if n.y >= 0.5 else Vector3.UP
	s.lies = Basis(Quaternion(Vector3.UP, up)) * s.lies
	AudioManager.play_3d(&"flesh_land", where, s.lies.get_scale().x)
	var rest: Vector3 = to_local(where) + up * DebrisRegistry.half_height(s.lies) * 0.7
	var over: Vector3 = rest - at(s, t)
	var f: Flock = _flocks[s.look]
	f.mm.set_instance_transform(s.i, Transform3D(s.lies, s.from))
	f.mm.set_instance_color(s.i, Color(t, over.x, over.y, over.z))
	s.seen = t
	_down.append([s, rest])
	return false


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_clock += delta
	var f: int = Engine.get_physics_frames()
	var turn: Array = _due[f % LOOK]
	for k: int in range(turn.size() - 1, -1, -1):
		var s: Shred = turn[k]
		if not s.then.is_empty():
			if _clock < s.left + s.seen:
				continue
			_leg(s, s.then[0] as Vector3, s.then[1] as Vector3, _clock)
			s.then.clear()
		var before: int = _down.size()
		if not _look(s):
			turn.remove_at(k)
			if _down.size() == before:  # fell out of the world
				_down.append([s, Vector3.INF])
	if f % HOLD == 0:
		_hand_over()
	PerfProbe.stop(&"shred_flight.physics_process", probe_t0)


## Those that lie by now become the debris' own.
func _hand_over() -> void:
	for k: int in range(_down.size() - 1, -1, -1):
		var s: Shred = _down[k][0]
		if _clock < s.left + s.seen:
			continue
		var rest: Vector3 = _down[k][1]
		_down.remove_at(k)
		var f: Flock = _flocks[s.look]
		f.mm.set_instance_transform(s.i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		f.free.append(s.i)
		landed.call(s.look, Transform3D(s.lies, rest if rest.is_finite() else s.from), rest.is_finite())
	if flying() == 0:
		set_physics_process(false)
		set_process(false)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	var now: float = _clock + Engine.get_physics_interpolation_fraction() * minf(delta, 1.0 / Engine.physics_ticks_per_second)
	for f: Flock in _flocks.values():
		f.mat.set_shader_parameter(&"now", now)
	PerfProbe.stop(&"shred_flight.process", probe_t0)
