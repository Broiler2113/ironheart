class_name HeroShatter
extends Node3D
## Spec v2.3 6.3: a hero set piece's landed section (the landmark tower)
## shatters at runtime into Voronoi shards instead of the baked patterns,
## one shatter at a time, a few shards a physics frame (WorkScheduler
## "detach"). Shards are bodies that freeze where they come to rest and stay
## (they never become rubble records: those are boxes). Awake shards hold
## places in the debris pool's body cap (`DebrisPool.reserved`). One whose
## floor gives way falls again (`undermine`).

static var busy: HeroShatter = null

const REST_SPEED: float = 0.5  ## m/s under which a shard counts as resting
const REST_TIME: float = 1.0  ## s at rest before it freezes
const MAX_AWAKE: float = 15.0  ## s after which it freezes wherever it is
const MIN_SHARDS: int = 8  ## fewer free bodies than this: the section falls as baked chunks

var shards: Array[RigidBody3D] = []
var _seeds := PackedVector3Array()
var _half := Vector3.ZERO
var _next: int = 0
var _vel := Vector3.ZERO
var _spread: float = 0.0
var _mat: Material = null
var _pool: DebrisPool = null
var _still := PackedFloat32Array()  ## per shard: s at rest
var _age := PackedFloat32Array()
var _tried := PackedVector3Array()  ## per shard: where it last lost its floor


## Starts cutting a box of `size` centred at `xf` into `n` shards moving at
## `vel` (plus `spread` m/s outward).
func start(pool: DebrisPool, xf: Transform3D, size: Vector3, n: int, vel: Vector3, spread: float, mat: Material, rng: RandomNumberGenerator) -> void:
	busy = self
	add_to_group(&"hero_shatter")
	_pool = pool  # n slots already reserved (DebrisPool.reserve)
	global_transform = xf
	_half = size * 0.5
	_vel = vel
	_spread = spread
	_mat = mat
	for k: int in n:
		_seeds.append(Vector3(rng.randf_range(-_half.x, _half.x), rng.randf_range(-_half.y, _half.y), rng.randf_range(-_half.z, _half.z)))


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"hero_shatter.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	while _next < _seeds.size() and WorkScheduler.allow(&"detach"):
		var t0: int = Time.get_ticks_usec()
		_shard(_next)
		_next += 1
		WorkScheduler.charge(&"detach", Time.get_ticks_usec() - t0)
	if _next >= _seeds.size() and busy == self:
		busy = null
	# Shards freeze once resting (or after MAX_AWAKE), handing their slot back.
	var awake: int = 0
	for k: int in shards.size():
		var b: RigidBody3D = shards[k]
		if b.freeze:
			continue
		_age[k] += delta
		_still[k] = _still[k] + delta if b.linear_velocity.length() < REST_SPEED else 0.0
		if b.sleeping or _still[k] > REST_TIME or _age[k] > MAX_AWAKE:
			_pool.reserved -= 1
			b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			b.freeze = true
		else:
			awake += 1
	if _next >= _seeds.size() and awake == 0:
		set_physics_process(false)


## Floors gave way within `r` of `at`: the frozen shards there that lie on
## nothing fall (DebrisPool calls it). Did any? One that is still where it was
## let go before stands on an edge the test cannot see: it does not count, or
## its cell would be looked at for ever.
func undermine(at: Vector3, r: float) -> bool:
	var fell: bool = false
	for k: int in shards.size():
		var b: RigidBody3D = shards[k]
		var off: Vector3 = b.global_position - at
		if not b.freeze or Vector2(off.x, off.z).length() > r:
			continue
		var low: float = (b.global_transform * (b.get_child(1) as MeshInstance3D).get_aabb()).position.y
		if _pool.lies(b.global_position, b.global_position.y - low, [b.get_rid()]):
			continue
		if _pool.reserve(1) == 0:
			return true  # no body free: again later
		b.freeze = false
		_still[k] = 0.0
		_age[k] = 0.0
		fell = fell or not _tried[k].is_finite() or b.position.distance_to(_tried[k]) > 0.5
		_tried[k] = b.position
		set_physics_process(true)
	return fell


func _shard(k: int) -> void:
	var cut: Array = VoronoiShatter.cell(_half, _seeds, k)
	if cut.is_empty():
		_pool.reserved -= 1
		return
	var pts: PackedVector3Array = cut[0]
	var faces: Array = cut[1]
	var m: ArrayMesh = VoronoiShatter.mesh(pts, faces)
	var c: Vector3 = m.get_meta(&"centroid")
	var hull := PackedVector3Array()
	for p: Vector3 in pts:
		hull.append(p - c)
	var b := RigidBody3D.new()
	b.collision_layer = Layers.DEBRIS
	b.collision_mask = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.DEBRIS | Layers.RUBBLE | Layers.MECH_BODY | Layers.MONSTER_BODY
	b.mass = maxf(VoronoiShatter.volume(pts, faces) * 400.0, 1.0)
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = hull
	cs.shape = shape
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = _mat
	b.add_child(mi)
	add_child(b)
	b.position = c
	b.linear_velocity = _vel + global_basis * c.normalized() * _spread
	shards.append(b)
	_still.append(0.0)
	_age.append(0.0)
	_tried.append(Vector3.INF)
