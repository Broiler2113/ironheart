class_name ProjectileManager
extends Node3D
## Pooled projectiles simulated as plain data. Each physics frame every
## projectile sweeps a ray from its previous to its next position, so fast
## rounds cannot tunnel through thin geometry; after the first frame the ray
## starts CLOSING_SPEED * delta behind the round, so a surface closing on it
## at up to that speed is crossed too. Missiles, plasma and shells explode
## where their life runs out (the autocannon's airburst). One MultiMesh per
## kind renders them; missiles drag pooled smoke-trail emitters.

signal impacted(kind: int, collider: Object, position: Vector3, hit: int)

enum Kind { BULLET, MISSILE, PLASMA, ACID, SHELL }

const MAX: int = 768
const TRAILS: int = 48
## m/s (spec v2 M2: no tunnelling at 100 m/s).
const CLOSING_SPEED: float = 100.0
const DIVE_TURN: float = 3.0  ## a missile turns this much tighter on its dive onto a back plate, or its loop ends in a tower

## Object with intercept_projectile(from, to, info) -> int (0 pass, 1 blocked,
## 2 reflected) and reflect_target() -> Node3D. Set to the mech.
var shield_provider: Object = null
## Debug builds log every player shot at the monster (spec v2.2 Q0).
var telemetry: HitTelemetry = HitTelemetry.new() if OS.is_debug_build() else null

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _life := PackedFloat32Array()
var _age := PackedFloat32Array()
var _gravity := PackedFloat32Array()
## Storm wind on every projectile this frame (m/s).
var _push := Vector3.ZERO
var _turn := PackedFloat32Array()
var _cruise := PackedFloat32Array()
var _kind := PackedByteArray()
var _mask := PackedInt32Array()
var _trail := PackedInt32Array()
var _target: Array[Node3D] = []
var _info: Array[DamageInfo] = []
var _free := PackedInt32Array()
var _free_top: int = 0
var _active := PackedInt32Array()
var _active_count: int = 0
var _trail_free: Array[int] = []
var _trail_nodes: Array[GPUParticles3D] = []

var _query := PhysicsRayQueryParameters3D.new()
## Hit proxies (spec v2.2 2.2): HitProxy.capsules() once per physics frame,
## and the sphere cast that gives a shot its radius near a target (2.5).
var _caps: Array = []
var _sphere := SphereShape3D.new()
var _thick_q := PhysicsShapeQueryParameters3D.new()
var _mm: Array[MultiMesh] = []
var _counts := PackedInt32Array()


func _ready() -> void:
	Events.origin_shifted.connect(func(by: Vector3) -> void:
		for k: int in _active_count:
			_pos[_active[k]] -= by)
	_pos.resize(MAX)
	_vel.resize(MAX)
	_life.resize(MAX)
	_age.resize(MAX)
	_gravity.resize(MAX)
	_turn.resize(MAX)
	_cruise.resize(MAX)
	_kind.resize(MAX)
	_mask.resize(MAX)
	_trail.resize(MAX)
	_free.resize(MAX)
	_active.resize(MAX)
	_target.resize(MAX)
	_info.resize(MAX)
	for i: int in MAX:
		_free[i] = MAX - 1 - i
	_free_top = MAX
	_query.collide_with_areas = true
	_query.collide_with_bodies = true
	_thick_q.shape = _sphere
	_thick_q.collide_with_areas = true
	_thick_q.collide_with_bodies = false
	_thick_q.collision_mask = HitProxy.TARGET_MASK
	_build_visuals()


func fire(kind: int, from: Vector3, vel: Vector3, info: DamageInfo, mask: int, life: float,
		gravity: float = 0.0, homing: Node3D = null, turn_rate: float = 0.0, cruise_speed: float = 0.0) -> int:
	if _free_top == 0:
		return -1
	_free_top -= 1
	var i: int = _free[_free_top]
	_pos[i] = from
	_vel[i] = vel
	_life[i] = life
	_age[i] = 0.0
	_gravity[i] = gravity
	_turn[i] = turn_rate
	_cruise[i] = cruise_speed if cruise_speed > 0.0 else vel.length()
	_kind[i] = kind
	_mask[i] = mask
	_target[i] = homing
	_info[i] = info
	_trail[i] = -1
	if kind == Kind.MISSILE and not _trail_free.is_empty():
		var t: int = _trail_free.pop_back()
		_trail[i] = t
		_trail_nodes[t].global_position = from
		_trail_nodes[t].restart()
		_trail_nodes[t].emitting = true
	_active[_active_count] = i
	_active_count += 1
	if telemetry:
		telemetry.shot(i, info, from)
	return i


func active_count() -> int:
	return _active_count


## Returns active hostile projectiles targeting the player's mech for vision assist arcs (spec v2.1 1.6).
func hostile_projectiles(exclude_source: Object, max_count: int = 6) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: int in _active_count:
		if out.size() >= max_count:
			break
		var i: int = _active[r]
		if (_mask[i] & Layers.MECH_HITBOX) == 0:
			continue
		if _info[i] != null and _info[i].source == exclude_source:
			continue
		out.append({
			"pos": _pos[i],
			"vel": _vel[i],
			"gravity": _gravity[i],
			"kind": int(_kind[i]),
			"life": _life[i],
		})
	return out


func clear() -> void:
	for r: int in _active_count:
		_release(_active[r])
	_active_count = 0


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"projectile_manager.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	_push = WeatherManager.projectile_push() * delta
	_caps = HitProxy.capsules() if _active_count > 0 else []
	var w: int = 0
	for r: int in _active_count:
		var i: int = _active[r]
		if _step(i, delta, space):
			_active[w] = i
			w += 1
		else:
			_release(i)
	_active_count = w
	_update_visuals()


func _step(i: int, delta: float, space: PhysicsDirectSpaceState3D) -> bool:
	var p: Vector3 = _pos[i]
	var v: Vector3 = _vel[i]
	var tgt: Node3D = _target[i]
	if tgt != null:
		if is_instance_valid(tgt) and tgt.is_inside_tree() and tgt.is_visible_in_tree():
			var to: Vector3 = tgt.global_position - p
			var turn: float = _turn[i]
			if tgt.has_meta(&"top_attack"):
				# Armor on the far side (the back plates): steer for a point
				# above and behind it that sinks as the missile closes in, so
				# it climbs over the body and dives onto the plate. The meta
				# is the climb (m per m of ground distance).
				var ground: float = Vector2(to.x, to.z).length()
				to += (Vector3.UP + tgt.global_basis.z * 0.4) * minf(ground * float(tgt.get_meta(&"top_attack")), 100.0)
				turn *= DIVE_TURN
			var desired: Vector3 = to.normalized() * _cruise[i]
			v = _rotate_toward(v, desired, turn * delta, _cruise[i] * 1.2 * delta)
		else:
			_target[i] = null
	v.y -= _gravity[i] * delta
	v += _push
	var np: Vector3 = p + v * delta
	if shield_provider and (_mask[i] & Layers.MECH_HITBOX) != 0:
		var res: int = int(shield_provider.call(&"intercept_projectile", p, np, _info[i]))
		if res == 1:
			_impact(i, np, -v.normalized(), null, space, true)
			return false
		if res == 2:
			_reflect(i, np)
			return true
	_query.from = p - v.normalized() * CLOSING_SPEED * delta if _age[i] > 0.0 else p
	_query.to = np
	_query.collision_mask = _mask[i]
	if telemetry:
		telemetry.step(i, p, np)
	var hit: Dictionary = space.intersect_ray(_query)
	# A top-attack missile threads past the spikes of the plates stacked
	# above its own (sparse growths, not a wall).
	if not hit.is_empty() and _target[i] != null and (hit["collider"] as Object).has_meta(&"top_attack") and hit["collider"] != _target[i]:
		_query.exclude = [hit["rid"]]
		hit = space.intersect_ray(_query)
		_query.exclude = []
	if not _caps.is_empty() and _try_proxy(i, np, v, hit, space):
		return false
	if not hit.is_empty():
		_impact(i, hit["position"] as Vector3, hit["normal"] as Vector3, hit["collider"] as Object, space, false)
		return false
	_life[i] -= delta
	_age[i] += delta
	if _life[i] <= 0.0:
		if _kind[i] != Kind.BULLET and _kind[i] != Kind.ACID:
			_impact(i, np, Vector3.UP, null, space, false)
		return false
	_pos[i] = np
	_vel[i] = v
	if _trail[i] >= 0:
		_trail_nodes[_trail[i]].global_position = np
	return true


## A player shot whose ray found no hitbox: if it passes through a target's
## hit proxy before whatever the ray hit, a sphere of the shot's radius looks
## for a real hitbox first (a precise hit); else the target's nearest live
## part takes a proxy hit at proxy_damage_mult (spec v2.2 2.2, 2.5).
func _try_proxy(i: int, np: Vector3, v: Vector3, hit: Dictionary, space: PhysicsDirectSpaceState3D) -> bool:
	var info: DamageInfo = _info[i]
	var shooter := info.source as Node3D
	# A guided shot still homing on its target is not a miss to forgive.
	if shooter == null or shooter != GameState.mech or (_mask[i] & HitProxy.TARGET_MASK) == 0 or _target[i] != null:
		return false
	if not hit.is_empty():
		var co := hit["collider"] as CollisionObject3D
		if co != null and (co.collision_layer & HitProxy.TARGET_MASK) != 0:
			return false
	var a: Vector3 = _query.from
	var seg: float = a.distance_to(np)
	var limit: float = 1.0 if hit.is_empty() or seg <= 0.0 else a.distance_to(hit["position"] as Vector3) / seg
	var ph: Dictionary = HitProxy.find(_caps, a, np, shooter.global_position, limit)
	if ph.is_empty():
		return false
	if info.shot_radius > 0.0:
		_sphere.radius = info.shot_radius
		_thick_q.transform = Transform3D(Basis.IDENTITY, a)
		_thick_q.motion = np - a
		var f: PackedFloat32Array = space.cast_motion(_thick_q)
		if f[1] < 1.0 and f[1] <= limit:
			_thick_q.transform.origin = a + (np - a) * f[1]
			_thick_q.motion = Vector3.ZERO
			var touching: Array[Dictionary] = space.intersect_shape(_thick_q, 1)
			if not touching.is_empty():
				_impact(i, _thick_q.transform.origin, -v.normalized(), touching[0]["collider"] as Object, space, false)
				return true
	var hb: Area3D = (ph["target"] as Node3D).call(&"proxy_hitbox", ph["at"]) as Area3D
	if hb == null:
		return false
	info.amount *= HitProxy.config().proxy_damage_mult
	info.proxy = true
	_impact(i, ph["at"] as Vector3, -v.normalized(), hb, space, false)
	return true


func _reflect(i: int, at: Vector3) -> void:
	_pos[i] = at
	_mask[i] = Layers.PLAYER_SHOTS
	var tgt: Node3D = shield_provider.call(&"reflect_target") as Node3D
	_target[i] = tgt
	_turn[i] = 4.0
	_cruise[i] = maxf(_vel[i].length() * 1.4, 90.0)
	_gravity[i] = 0.0
	_vel[i] = -_vel[i].normalized() * _cruise[i]
	var info: DamageInfo = _info[i]
	info.source = shield_provider as Node
	info.amount *= 1.5
	info.poise += 60.0
	_life[i] = 4.0


func _impact(i: int, pos: Vector3, normal: Vector3, collider: Object, space: PhysicsDirectSpaceState3D, on_shield: bool) -> void:
	var info: DamageInfo = _info[i]
	var kind: int = _kind[i]
	info.position = pos
	info.direction = _vel[i].normalized()
	var hit_kind: int = DamageInfo.Hit.SHIELD if on_shield else DamageInfo.Hit.NONE
	var blast: float = info.radius if kind != Kind.BULLET else 0.0
	if not on_shield and collider != null and not (blast > 0.0 and collider.has_meta(&"is_building")):
		hit_kind = Combat.hit(collider, info)
	if info.ignite > 0.0 and info.type == DamageInfo.Type.FIRE and not on_shield and GameState.city \
			and RunRng.stream(&"combat").randf() < info.ignite:
		(GameState.city as City).start_fire(pos, 6.0, 25.0)
	if blast > 0.0 and not on_shield:
		# A round that struck something already hit it: its blast only
		# reaches the world around. One that burst at the end of its life
		# (airburst, a missile losing its target) hits everything in range.
		var splash: DamageInfo = info.copy()
		var mask: int = _mask[i]
		if collider != null:
			splash.amount *= 0.5
			splash.poise *= 0.3
			mask &= ~(Layers.MONSTER_HITBOX | Layers.MECH_HITBOX)
		Combat.explode(space, pos, blast, splash, mask)
	if hit_kind == DamageInfo.Hit.NONE and collider != null and collider.has_meta(&"is_building"):
		hit_kind = DamageInfo.Hit.BUILDING
	_impact_feedback(kind, pos, normal, hit_kind, info)
	impacted.emit(kind, collider, pos, hit_kind)
	if telemetry:
		telemetry.resolve(i, collider, hit_kind, info.proxy)


func _impact_feedback(kind: int, pos: Vector3, normal: Vector3, hit_kind: int, info: DamageInfo) -> void:
	match kind:
		Kind.BULLET:
			# Flesh hits: the target spawns its own gore, scaled by damage.
			if hit_kind == DamageInfo.Hit.BUILDING or hit_kind == DamageInfo.Hit.NONE:
				VfxManager.spawn(&"rubble_puff", pos, normal, 0.5)
			elif hit_kind != DamageInfo.Hit.FLESH and hit_kind != DamageInfo.Hit.WEAK:
				VfxManager.spawn(&"sparks", pos, normal, 0.7)
		Kind.MISSILE:
			VfxManager.spawn(&"explosion", pos, normal, 0.8)
		Kind.SHELL:
			VfxManager.spawn(&"explosion", pos, normal, clampf(info.radius / 10.0, 0.4, 1.2))
		Kind.PLASMA:
			VfxManager.spawn(&"plasma_burst", pos, normal, 1.0)
		Kind.ACID:
			VfxManager.spawn(&"acid_splash", pos, normal, 1.0)
	var player_shot: bool = info.source != null and info.source is Mech
	if player_shot and hit_kind != DamageInfo.Hit.NONE and hit_kind != DamageInfo.Hit.SHIELD:
		Events.hit_confirmed.emit(DamageInfo.hit_kind_name(hit_kind), pos, info.amount)


func _release(i: int) -> void:
	if telemetry:
		telemetry.resolve(i, null, DamageInfo.Hit.NONE)  # no-op if _impact closed it
	if _trail[i] >= 0:
		_trail_nodes[_trail[i]].emitting = false
		_trail_free.append(_trail[i])
		_trail[i] = -1
	_target[i] = null
	_info[i] = null
	_free[_free_top] = i
	_free_top += 1


static func _rotate_toward(v: Vector3, desired: Vector3, max_angle: float, max_dspeed: float) -> Vector3:
	var speed: float = move_toward(v.length(), desired.length(), max_dspeed)
	var a: float = v.angle_to(desired)
	if a <= max_angle:
		return desired.normalized() * speed
	var axis: Vector3 = v.cross(desired)
	if axis.length_squared() < 0.000001:
		return v.normalized() * speed
	return v.normalized().rotated(axis.normalized(), max_angle) * speed


# --- visuals -------------------------------------------------------------

func _build_visuals() -> void:
	var specs: Array = [
		[_box_mesh(Vector3(0.22, 0.22, 7.0)), MeshUtil.mat(Color(1.0, 0.75, 0.35), 0.5, 0.0, Color(1.0, 0.65, 0.25), 6.0)],
		[_box_mesh(Vector3(0.55, 0.55, 2.6)), MeshUtil.mat(Color(0.75, 0.75, 0.72), 0.5, 0.5, Color(1.0, 0.5, 0.2), 0.6)],
		[_sphere_mesh(1.4), MeshUtil.mat(Color(0.5, 0.85, 1.0), 0.2, 0.0, Color(0.4, 0.8, 1.0), 9.0)],
		[_sphere_mesh(1.3), MeshUtil.mat(Color(0.45, 0.95, 0.2), 0.3, 0.0, Color(0.4, 1.0, 0.15), 3.0)],
		[_box_mesh(Vector3(0.6, 0.6, 2.2)), MeshUtil.mat(Color(1.0, 0.55, 0.2), 0.5, 0.0, Color(1.0, 0.45, 0.1), 5.0)],
	]
	for spec: Array in specs:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = spec[0] as Mesh
		mm.instance_count = MAX
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = spec[1] as Material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(-5000.0, -500.0, -5000.0), Vector3(10000.0, 3000.0, 10000.0))
		add_child(mmi)
		_mm.append(mm)
	for t: int in TRAILS:
		var trail: GPUParticles3D = EffectLibrary.missile_trail()
		add_child(trail)
		_trail_nodes.append(trail)
		_trail_free.append(t)


func _update_visuals() -> void:
	_counts.resize(_mm.size())
	_counts.fill(0)
	for r: int in _active_count:
		var i: int = _active[r]
		var k: int = _kind[i]
		var dir: Vector3 = _vel[i]
		if dir.length_squared() < 0.0001:
			dir = Vector3.FORWARD
		var up: Vector3 = Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT
		_mm[k].set_instance_transform(_counts[k], Transform3D(Basis.looking_at(dir, up), _pos[i]))
		_counts[k] += 1
	for k: int in _mm.size():
		_mm[k].visible_instance_count = _counts[k]


static func _box_mesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func _sphere_mesh(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 10
	m.rings = 5
	return m
