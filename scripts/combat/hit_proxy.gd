class_name HitProxy
extends RefCounted
## Forgiving hit volumes for player shots (spec v2.2 2.2; v2.3 3.3: Standard
## and Large monsters and enemy mechs). Each target has an invisible capsule
## (`proxy_capsule()`: two axis ends, a radius, a minimum angular size) that
## only projectile tests read. `ProjectileManager` tests it after the shot's
## ray missed every hitbox; a shot through it hits the target's nearest live,
## non-weak hitbox (`proxy_hitbox(at)`) at `proxy_damage_mult`. Enemy shots at
## the player are never inflated.

const PATH: String = "res://data/balance/hit_proxy.tres"
const TARGET_MASK: int = Layers.MONSTER_HITBOX | Layers.ENEMY_MECH_HITBOX

static var _config: HitProxyConfig = null


static func config() -> HitProxyConfig:
	if _config == null:
		_config = load(PATH) as HitProxyConfig
	return _config


## The proxy radius `distance` m from the shooter: the true radius, or the
## minimum angular size, growing in only past `fade_near`.
static func effective_radius(true_radius: float, min_deg: float, distance: float) -> float:
	var cfg: HitProxyConfig = config()
	var fade: float = smoothstep(cfg.fade_near, cfg.fade_far, distance)
	return maxf(true_radius, deg_to_rad(min_deg) * distance * fade)


## Live targets with a proxy: the monster and the enemy mechs.
static func targets() -> Array[Node3D]:
	var out: Array[Node3D] = []
	var mon := GameState.monster as Monster
	if mon and is_instance_valid(mon) and not mon.dead and mon.is_inside_tree():
		out.append(mon)
	for em: Node3D in GameState.enemy_mechs:
		if is_instance_valid(em) and em.is_inside_tree() and not (em as Mech).destroyed:
			out.append(em)
	return out


## Every target's capsule this frame: [target, end, end, radius, min deg].
static func capsules() -> Array:
	var out: Array = []
	for target: Node3D in targets():
		var cap: Array = target.call(&"proxy_capsule") as Array
		out.append([target, cap[0], cap[1], cap[2], cap[3]])
	return out


## The nearest of `caps` the segment a -> b passes through before fraction
## `limit` of it: {"target", "at" (on the shot's line), "t"}; empty if none.
static func find(caps: Array, a: Vector3, b: Vector3, shooter: Vector3, limit: float) -> Dictionary:
	var best: Dictionary = {}
	var seg: float = a.distance_to(b)
	if seg <= 0.0:
		return best
	for cap: Array in caps:
		var pts: PackedVector3Array = Geometry3D.get_closest_points_between_segments(a, b, cap[1] as Vector3, cap[2] as Vector3)
		var r: float = effective_radius(float(cap[3]), float(cap[4]), shooter.distance_to(pts[1]))
		if pts[0].distance_to(pts[1]) > r:
			continue
		var t: float = a.distance_to(pts[0]) / seg
		if t < limit:
			limit = t
			best = {"target": cap[0], "at": pts[0], "t": t}
	return best


## A capsule around `areas` (hitbox Area3Ds) in `root`'s space, along the
## longest side of their bounds: [end, end, radius]. Measured once per body.
static func local_capsule(root: Node3D, areas: Array) -> Array:
	var inv: Transform3D = root.global_transform.affine_inverse()
	var box := AABB()
	var first: bool = true
	for a: Area3D in areas:
		for c: Node in a.get_children():
			var cs := c as CollisionShape3D
			if cs == null or cs.shape == null:
				continue
			var e: float = _extent(cs.shape) * cs.global_basis.get_scale().x
			var p: Vector3 = inv * cs.global_position
			var b := AABB(p - Vector3.ONE * e, Vector3.ONE * e * 2.0)
			box = b if first else box.merge(b)
			first = false
	var axis: int = box.get_longest_axis_index()
	var sizes: Array[float] = [box.size.x, box.size.y, box.size.z]
	var length: float = sizes[axis]
	sizes.remove_at(axis)
	var r: float = maxf(sizes[0], sizes[1]) * 0.5
	var dir := Vector3.ZERO
	dir[axis] = maxf(length * 0.5 - r, 0.0)
	var c: Vector3 = box.get_center()
	return [c - dir, c + dir, r]


static func _extent(s: Shape3D) -> float:
	if s is SphereShape3D:
		return (s as SphereShape3D).radius
	if s is CapsuleShape3D:
		return (s as CapsuleShape3D).height * 0.5
	if s is BoxShape3D:
		return (s as BoxShape3D).size.length() * 0.5
	return 1.0
