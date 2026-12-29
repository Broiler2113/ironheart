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
const STILL: float = 0.15  ## m a limb may creep before it is looked at again
const LOW: float = 9.0  ## m up to which props, trees and people are met
const JUMP: float = 60.0  ## m in a turn: it was put elsewhere
const PROP_DAMAGE: float = 300.0  ## how hard a car is kicked


class Limb:
	var node: Node3D
	var balls: PackedVector3Array  ## in its space, in a straight row
	var was: Array[Vector3] = []  ## its two ends in the world, when last looked at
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
var _into: Array[Transform3D] = []  ## into each one's space: they stand still
var _boxes: Array[AABB] = []  ## and what it fills there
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
	var went: Vector3 = stand - _stood
	_stood = stand
	_wait -= delta
	if not went.length() < JUMP:  # set elsewhere, or the world's origin shifted
		went = Vector3.ZERO
		_wait = 0.0
	if _wait <= 0.0:
		_wait = LOOK + 0.02 * float(absi(get_instance_id()) % 7)  # not all bodies in the same tick
		_look(city, stand)
	var close := PackedInt32Array()  # those within its limbs' reach now
	for b: int in _near.size():
		if is_instance_valid(_near[b]) and _near[b].reaches(stand, reach + 13.0):
			close.append(b)
	var n: int = 0
	var on: Vector3 = velocity * delta * 2.0 - went  # as far as the body's speed takes it
	for l: Limb in limbs:
		if not is_instance_valid(l.node) or not l.node.is_inside_tree():
			continue
		var part := l.node.get_parent() as Area3D
		if part and part.collision_layer == 0:  # torn off
			continue
		if rams and l.node.get_parent() == body:
			continue
		var xf: Transform3D = l.node.global_transform
		var a: Vector3 = xf * l.balls[0]
		var z: Vector3 = xf * l.balls[-1]
		if l.was.is_empty() or l.was[0].distance_to(a) > JUMP:
			l.was = [a, z]
		elif not l.fresh and maxf(l.was[0].distance_squared_to(a), l.was[1].distance_squared_to(z)) < STILL * STILL:
			continue
		var fresh: bool = l.fresh
		l.fresh = false
		# The limb's own swing goes on.
		var way_a: Vector3 = (a - l.was[0] + on).limit_length(12.0)
		var way_z: Vector3 = (z - l.was[1] + on).limit_length(12.0)
		l.was[0] = a
		l.was[1] = z
		var size: float = l.radius * xf.basis.x.length() + SKIN
		# Most limbs are nowhere near anything.
		var all: AABB = AABB(a, Vector3.ZERO).expand(z).expand(a + way_a).expand(z + way_z).grow(size + maxf(way_a.length(), way_z.length()) * 0.5)
		var meets := PackedInt32Array()
		for b: int in close:
			var house: Building = _near[b] if is_instance_valid(_near[b]) else null
			if house and (_boxes[b].intersects(_into[b] * all) or (not house.falling.is_empty() and house.reaches(all.get_center(), all.size.length() * 0.5))):
				meets.append(b)
		if meets.is_empty() and all.position.y > LOW:
			continue
		for j: int in l.balls.size():
			var along: float = float(j) / float(maxi(l.balls.size() - 1, 1))
			var way: Vector3 = way_a.lerp(way_z, along)
			var r: float = size + way.length() * 0.5
			var mid: Vector3 = a.lerp(z, along) + way * 0.5
			for b: int in meets:
				var house: Building = _near[b] if is_instance_valid(_near[b]) else null
				if house == null or (house.falling.is_empty() and not _boxes[b].grow(r).has_point(_into[b] * mid)):
					continue
				# What it can stand on is not in its way.
				var gone: int = house.touch(mid, r, stand.y + 1.5 if house.collision_layer == Layers.BUILDINGS else -INF, way / (delta * 2.0))
				if gone > 0:
					n += gone
					at = mid
			if mid.y - r < LOW:
				_sweep(city, l, mid, r, way, fresh)
	broke += n
	return n


## The ground under a low limb.
func _sweep(city: City, l: Limb, p: Vector3, r: float, way: Vector3, fresh: bool) -> void:
	_ball.radius = r
	_query.transform = Transform3D(Basis.IDENTITY, p)
	for hit: Dictionary in body.get_world_3d().direct_space_state.intersect_shape(_query, 16):
		var prop := hit["collider"] as Prop
		if prop:
			var info := DamageInfo.make(maxf(prop.hp, PROP_DAMAGE), DamageInfo.Type.KINETIC, p, way.normalized(), body)
			info.radius = r
			prop.take_hit(info, prop)
	if p.y - r > 2.0 or (not fresh and l.swept.distance_squared_to(p) < 1.0):
		return
	l.swept = p
	var low := Vector3(p.x, maxf(p.y - r, 0.0), p.z)
	if city.scatter:
		city.scatter.crush(low, r + 1.0)
	if city.ambient:
		city.ambient.crush(low, r)


func _look(city: City, stand: Vector3) -> void:
	_near.clear()
	_into.clear()
	_boxes.clear()
	for l: Limb in limbs:
		l.fresh = true  # what drives into a limb that stands is met as well
	for b: Building in city.buildings:
		if not is_instance_valid(b) or (b.grid.alive_count == 0 and b.falling.is_empty() and (b.wreck == null or b.wreck.standing_count() == 0)):
			continue
		var at_b: Vector3 = b.global_position
		var wide: float = b.footprint_size().length() * 0.5 + b.grid.cell.x + (b.height() if not b.falling.is_empty() else 0.0)
		if Vector2(at_b.x - stand.x, at_b.z - stand.z).length() < reach + wide + 25.0:
			_near.append(b)
			_into.append(b.global_transform.affine_inverse())
			var foot := Vector3(b.footprint_size().x, 0.0, b.footprint_size().y)
			_boxes.append(AABB(foot * -0.5, foot + Vector3.UP * b.height()))
