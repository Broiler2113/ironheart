class_name DebrisPool
extends Node3D
## Pooled debris chunks (spec 9.3): `cap` rigid bodies made up front (from
## the quality preset). When all are in use the oldest is recycled, so the
## number of live chunks never exceeds the cap. A chunk freezes once it
## sleeps and shrinks away when its life runs out. Big fast chunks hurt the
## mech or monster they hit.

const SHRINK_TIME: float = 0.6
## Rigid bodies the monster can shed outside the pool (two arms, the tail,
## four back plates): the pool takes the quality cap minus these, so the
## total stays within the spec's budget.
const PART_RESERVE: int = 8

var cap: int = 0
var layout: CityLayout = null

var _bodies: Array[RigidBody3D] = []
var _life := PackedFloat32Array()  ## seconds left; <= 0 = free
var _size := PackedFloat32Array()
var _vel: Array[Vector3] = []  ## last frame's velocity (for impact damage)
var _shed: Array[Node] = []  ## what shed each chunk (it does not hurt them)
var _order: Array[int] = []  ## active bodies, oldest first
var _mats: Dictionary = {}  ## rgba32 -> material (a handful of facade tints)


func setup(p_cap: int, p_layout: CityLayout) -> void:
	cap = maxi(p_cap, 1)
	layout = p_layout
	var mesh := BoxMesh.new()
	_life.resize(cap)
	_life.fill(0.0)
	_size.resize(cap)
	for i: int in cap:
		var b := RigidBody3D.new()
		b.name = "Debris%d" % i
		b.collision_layer = Layers.DEBRIS
		b.collision_mask = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.MECH_BODY | Layers.MONSTER_BODY | Layers.DEBRIS
		b.contact_monitor = true
		b.max_contacts_reported = 2
		b.body_entered.connect(_on_body_entered.bind(i))
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		b.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # up to debris_cap casters per cascade
		b.add_child(mi)
		add_child(b)
		_bodies.append(b)
		_vel.append(Vector3.ZERO)
		_shed.append(null)
		_release(i)


## Throws a chunk of `size` (m) from `pos`. Recycles the oldest at the cap.
## A chunk never hurts `shed_by` (a mech's own armor plate).
func spawn(pos: Vector3, size: Vector3, vel: Vector3, color: Color = Color(0.5, 0.48, 0.45), shed_by: Node = null) -> void:
	var i: int = _life.find(0.0)
	if i < 0:
		i = _order.pop_front()
	var b: RigidBody3D = _bodies[i]
	var s: float = maxf(size.x, maxf(size.y, size.z))
	_size[i] = s
	_life[i] = layout.debris_life + s * layout.debris_life_per_m
	_order.erase(i)
	_order.append(i)
	((b.get_child(0) as CollisionShape3D).shape as BoxShape3D).size = size
	var mi: MeshInstance3D = b.get_child(1) as MeshInstance3D
	mi.scale = size
	mi.material_override = _mat_for(color)
	b.process_mode = Node.PROCESS_MODE_INHERIT
	b.freeze = false
	b.sleeping = false
	b.mass = maxf(size.x * size.y * size.z * 0.4, 0.5)
	var r: RandomNumberGenerator = RunRng.stream(&"fx")  # the debris count depends on the quality tier
	b.global_transform = Transform3D(Basis.from_euler(Vector3(r.randf() * TAU, r.randf() * TAU, r.randf() * TAU)), pos)
	b.linear_velocity = vel
	b.angular_velocity = Vector3(r.randf_range(-3.0, 3.0), r.randf_range(-3.0, 3.0), r.randf_range(-3.0, 3.0))
	_vel[i] = vel
	_shed[i] = shed_by
	b.visible = true
	set_physics_process(true)


func active_count() -> int:
	return _order.size()


func _physics_process(delta: float) -> void:
	for k: int in range(_order.size() - 1, -1, -1):
		var i: int = _order[k]
		var b: RigidBody3D = _bodies[i]
		_life[i] -= delta
		if _life[i] <= 0.0:
			_order.remove_at(k)
			_release(i)
			continue
		if _life[i] < SHRINK_TIME:
			(b.get_child(1) as MeshInstance3D).scale *= maxf(1.0 - delta / SHRINK_TIME * 3.0, 0.0)
		if b.sleeping and not b.freeze:
			b.freeze = true
		_vel[i] = b.linear_velocity
	if _order.is_empty():
		set_physics_process(false)


func _release(i: int) -> void:
	_life[i] = 0.0
	var b: RigidBody3D = _bodies[i]
	b.visible = false
	b.freeze = true
	b.process_mode = Node.PROCESS_MODE_DISABLED
	b.global_position = Vector3(0.0, -500.0 - float(i) * 10.0, 0.0)


## Big fast chunks hurt the mech or monster: a small blast at the chunk
## so the hit lands on the nearest hitbox.
func _on_body_entered(other: Node, i: int) -> void:
	if not (other is Mech or other is Monster) or other == _shed[i]:
		return
	var speed: float = _vel[i].length()
	if _size[i] < layout.debris_damage_size or speed < layout.debris_damage_speed:
		return
	var b: RigidBody3D = _bodies[i]
	AudioManager.play_3d(&"debris_small", b.global_position, _size[i])
	var info := DamageInfo.make(minf(_size[i] * speed * 0.1 * layout.debris_damage, layout.debris_damage_max), DamageInfo.Type.KINETIC, b.global_position, _vel[i].normalized(), self)
	info.poise = _size[i] * 2.0
	Combat.explode(get_world_3d().direct_space_state, b.global_position, _size[i] + 3.0, info, Layers.MECH_HITBOX | Layers.MONSTER_HITBOX, false)
	_vel[i] = Vector3.ZERO  # one hit per impact


func _mat_for(color: Color) -> StandardMaterial3D:
	var key: int = color.to_rgba32()
	if not _mats.has(key):
		_mats[key] = MeshUtil.mat(color.darkened(0.15), 0.95)
	return _mats[key] as StandardMaterial3D
