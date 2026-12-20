class_name DebrisPool
extends Node3D
## Pooled debris chunks (spec 9.3): `cap` rigid bodies made up front (from
## the quality preset), so the number of moving chunks never exceeds the
## cap. Chunks never disappear: one that comes to rest, runs out of life or
## is recycled at the cap is baked into a static MultiMesh block (no body,
## no collision) and its body goes back to the pool. A chunk still moving
## when baked is laid on whatever is below it. Big fast chunks hurt the mech
## or monster they hit.

## Settled chunks per MultiMesh block (one draw call each).
const SETTLED_BLOCK: int = 1024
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
var _mesh: BoxMesh = null
var _settled: Array[MultiMeshInstance3D] = []
var _settled_mat: StandardMaterial3D = null
## Chunks baked so far (they stay on the map).
var settled_count: int = 0


func setup(p_cap: int, p_layout: CityLayout) -> void:
	cap = maxi(p_cap, 1)
	layout = p_layout
	var mesh := BoxMesh.new()
	_mesh = mesh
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


## Throws a chunk of `size` (m) from `pos`. At the cap the oldest chunk is
## baked where it lies and its body reused. A chunk never hurts `shed_by`
## (a mech's own armor plate).
func spawn(pos: Vector3, size: Vector3, vel: Vector3, color: Color = Color(0.5, 0.48, 0.45), shed_by: Node = null) -> void:
	var i: int = _life.find(0.0)
	if i < 0:
		i = _order.pop_front()
		_settle(i)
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


## Displaces active small debris inside the passing shockwave ring [r_inner, r_outer] (spec v2.1 4.5).
func apply_shockwave(origin: Vector3, r_inner: float, r_outer: float, energy: float) -> int:
	var moved: int = 0
	var r0_sq: float = r_inner * r_inner
	var r1_sq: float = r_outer * r_outer
	var push_scale: float = clampf(energy / 1200.0, 0.5, 2.5)
	for i: int in _order:
		var b: RigidBody3D = _bodies[i]
		if b.freeze or not b.visible:
			continue
		var diff: Vector3 = b.global_position - origin
		var d_sq: float = diff.x * diff.x + diff.z * diff.z
		if d_sq < r0_sq or d_sq > r1_sq:
			continue
		var flat := Vector3(diff.x, 0.0, diff.z)
		var dir: Vector3 = flat.normalized() if flat.length_squared() > 0.01 else Vector3.FORWARD
		var spd: float = clampf(9.0 * push_scale, 4.0, 22.0)
		b.sleeping = false
		b.linear_velocity += dir * spd + Vector3.UP * (spd * 0.45)
		moved += 1
	return moved


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"debris_pool.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	for k: int in range(_order.size() - 1, -1, -1):
		var i: int = _order[k]
		var b: RigidBody3D = _bodies[i]
		_life[i] -= delta
		if _life[i] <= 0.0 or b.sleeping:
			_order.remove_at(k)
			_settle(i)
			_release(i)
			continue
		_vel[i] = b.linear_velocity
	if _order.is_empty():
		set_physics_process(false)


## Bakes chunk i into the settled blocks where it rests; one still moving
## is laid on what is below it (nothing below: it fell out of the world).
## ponytail: a chunk baked on a roof stays up if that building later falls;
## track the building and drop its chunks if that shows.
## Returns the baked transform (pool space), or a zero-scale one if dropped.
func _settle(i: int) -> Transform3D:
	var b: RigidBody3D = _bodies[i]
	var mi: MeshInstance3D = b.get_child(1) as MeshInstance3D
	var xf := Transform3D(b.global_basis.orthonormalized() * Basis.from_scale(mi.scale), b.global_position)
	if not b.sleeping:
		var from: Vector3 = b.global_position + Vector3.UP
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 400.0, Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
		# Half the box's height along world up, so it sits on the surface.
		var up: float = 0.5 * (absf(xf.basis.x.y) + absf(xf.basis.y.y) + absf(xf.basis.z.y))
		xf.origin = (hit["position"] as Vector3) + Vector3.UP * up
	if _settled.is_empty() or (_settled.back() as MultiMeshInstance3D).multimesh.visible_instance_count >= SETTLED_BLOCK:
		_settled.append(_new_block())
	var mm: MultiMesh = (_settled.back() as MultiMeshInstance3D).multimesh
	var k: int = mm.visible_instance_count
	var local: Transform3D = global_transform.affine_inverse() * xf
	mm.set_instance_transform(k, local)
	mm.set_instance_color(k, (mi.material_override as StandardMaterial3D).albedo_color)
	mm.visible_instance_count = k + 1
	settled_count += 1
	return local


func _new_block() -> MultiMeshInstance3D:
	if _settled_mat == null:
		_settled_mat = MeshUtil.mat(Color.WHITE, 0.95)
		_settled_mat.vertex_color_use_as_albedo = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _mesh
	mm.instance_count = SETTLED_BLOCK
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Settled%d" % _settled.size()
	mmi.multimesh = mm
	mmi.material_override = _settled_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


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
