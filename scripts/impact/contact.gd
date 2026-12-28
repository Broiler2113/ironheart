class_name Contact
extends RefCounted
## Nothing walks through anything (user request): what a limb of a mech or a
## kaiju is about to touch breaks there and then, building cells, stumps and
## roofs, masts, cars, trees, people, before it can be seen inside it. One per
## body, moved or not: a turn, a swipe or a fall sweeps things away too. Limbs
## are rows of balls, looked at once they are posed, with the way they have
## until the next tick.

const SKIN: float = 0.6  ## m it breaks ahead of itself
const LOOK: float = 0.25  ## s between looks at which buildings are about
const STILL: float = 0.15  ## m a ball may creep before it is looked at again
const LOW: float = 9.0  ## m up to which props, trees and people are met
const JUMP: float = 60.0  ## m in a turn: it was put elsewhere
const PROP_DAMAGE: float = 300.0  ## how hard a car is kicked


class Limb:
	var node: Node3D
	var balls: PackedVector3Array  ## in its space
	var was: PackedVector3Array  ## in the world, when last looked at
	var swept := Vector3.INF  ## where it last swept the ground
	var radius: float
	var fresh: bool = true  ## look at all of it, moved or not


var body: Node3D
var reach: float  ## m from the body's foot to its furthest limb
var limbs: Array[Limb] = []
var broke: int = 0  ## cells so far
var at := Vector3.ZERO  ## where the last one was
var rams: bool = false  ## its hull itself runs into walls (a dash: PlowRule)
var _near: Array[Building] = []
var _spans: PackedVector4Array = []  ## around each of them: x, z, radius, top
var _wait: float = 0.0
var _stood := Vector3.INF
var _ball := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func _init(p_body: Node3D, p_reach: float) -> void:
	body = p_body
	reach = p_reach
	_query.shape = _ball
	_query.collision_mask = Layers.PROPS


## A limb from `from` to `to` in `node`'s space.
func add(node: Node3D, from: Vector3, to: Vector3, radius: float) -> void:
	var l := Limb.new()
	l.node = node
	l.radius = radius
	var n: int = ceili(from.distance_to(to) / maxf(radius * 1.2, 0.5))
	for k: int in n + 1:
		l.balls.append(from.lerp(to, float(k) / float(maxi(n, 1))))
	limbs.append(l)


## A body's or hitbox's shapes as limbs along their longest sides.
func add_shapes(of: CollisionObject3D) -> void:
	for cs: Node in of.find_children("*", "CollisionShape3D", false, false):
		var shape: Shape3D = (cs as CollisionShape3D).shape
		if shape is SphereShape3D:
			add(cs as Node3D, Vector3.ZERO, Vector3.ZERO, (shape as SphereShape3D).radius)
		elif shape is CapsuleShape3D:
			var cap := shape as CapsuleShape3D
			var h := Vector3(0.0, cap.height * 0.5 - cap.radius, 0.0)
			add(cs as Node3D, -h, h, cap.radius)
		elif shape is BoxShape3D:
			var half: Vector3 = (shape as BoxShape3D).size * 0.5
			var long: int = half.max_axis_index()
			var r: float = (half.x + half.y + half.z - half[long]) * 0.5
			var h := Vector3.ZERO
			h[long] = maxf(half[long] - r, 0.0)
			add(cs as Node3D, -h, h, r)


## Breaks what the limbs touch or will by the next tick, the body moving on at
## `velocity`: how many building cells.
func touch(delta: float, velocity: Vector3) -> int:
	var city := GameState.city as City
	if city == null or not is_instance_valid(city):
		return 0
	var stand: Vector3 = body.global_position
	var went: Vector3 = stand - _stood if _stood.distance_to(stand) < JUMP else Vector3.ZERO
	_stood = stand
	_wait -= delta
	if _wait <= 0.0:
		_wait = LOOK
		_look(city, stand)
	var close := PackedInt32Array()  # those within its limbs' reach now
	for b: int in _near.size():
		if is_instance_valid(_near[b]) and _near[b].reaches(stand, reach + 13.0):
			close.append(b)
	var n: int = 0
	for l: Limb in limbs:
		if not is_instance_valid(l.node) or not l.node.is_inside_tree():
			continue
		var part := l.node.get_parent() as Area3D
		if part and part.collision_layer == 0:  # torn off
			continue
		if rams and l.node.get_parent() == body:
			continue
		var xf: Transform3D = l.node.global_transform
		var size: float = l.radius * xf.basis.x.length()
		var first: bool = l.was.size() != l.balls.size()
		if first:
			l.was.resize(l.balls.size())
		for j: int in l.balls.size():
			var p: Vector3 = xf * l.balls[j]
			var way: Vector3 = p - l.was[j]
			if not first and not l.fresh and way.length_squared() < STILL * STILL:
				continue
			l.was[j] = p
			if first or way.length() > JUMP:
				way = Vector3.ZERO
			# As far as the body's speed takes it, and the limb's own swing goes on.
			way += velocity * delta * 2.0 - went
			way = way.limit_length(12.0)
			var r: float = size + SKIN + way.length() * 0.5
			var mid: Vector3 = p + way * 0.5
			for b: int in close:
				var s: Vector4 = _spans[b]
				var dx: float = s.x - mid.x
				var dz: float = s.y - mid.z
				if mid.y - r > s.w or dx * dx + dz * dz > (s.z + r) * (s.z + r) or not is_instance_valid(_near[b]):
					continue
				# What it can stand on is not in its way.
				var gone: int = _near[b].touch(mid, r, stand.y + 1.5 if _near[b].collision_layer == Layers.BUILDINGS else -INF, way / (delta * 2.0))
				if gone > 0:
					n += gone
					at = mid
			if mid.y - r < LOW:
				_sweep(city, l, mid, r, way)
		l.fresh = false
	broke += n
	return n


## The ground under a low limb.
func _sweep(city: City, l: Limb, p: Vector3, r: float, way: Vector3) -> void:
	_ball.radius = r
	_query.transform = Transform3D(Basis.IDENTITY, p)
	for hit: Dictionary in body.get_world_3d().direct_space_state.intersect_shape(_query, 16):
		var prop := hit["collider"] as Prop
		if prop:
			var info := DamageInfo.make(maxf(prop.hp, PROP_DAMAGE), DamageInfo.Type.KINETIC, p, way.normalized(), body)
			info.radius = r
			prop.take_hit(info, prop)
	if p.y - r > 2.0 or (not l.fresh and l.swept.distance_squared_to(p) < 1.0):
		return
	l.swept = p
	var low := Vector3(p.x, maxf(p.y - r, 0.0), p.z)
	if city.scatter:
		city.scatter.crush(low, r + 1.0)
	if city.ambient:
		city.ambient.crush(low, r)


func _look(city: City, stand: Vector3) -> void:
	_near.clear()
	_spans.clear()
	for l: Limb in limbs:
		l.fresh = true  # what drives into a limb that stands is met as well
	for b: Building in city.buildings:
		if not is_instance_valid(b) or (b.grid.alive_count == 0 and b.falling.is_empty() and (b.wreck == null or b.wreck.standing_count() == 0)):
			continue
		var at_b: Vector3 = b.global_position
		var wide: float = b.footprint_size().length() * 0.5 + b.grid.cell.x + (b.height() if not b.falling.is_empty() else 0.0)
		if Vector2(at_b.x - stand.x, at_b.z - stand.z).length() < reach + wide + 25.0:
			_near.append(b)
			_spans.append(Vector4(at_b.x, at_b.z, wide, at_b.y + b.height() + b.grid.cell.y * 2.0))
