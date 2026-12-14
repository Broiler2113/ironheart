class_name WorldOrigin
extends RefCounted
## Origin shifting (spec v2 12.4): far from the origin, floats lose the
## centimetres. The streamed world keeps the mech near (0, 0, 0) by moving
## everything back when it strays past WorldLayout.shift_distance; `offset`
## is how far the origin has moved, so absolute map position = scene
## position + offset. Use to_map / to_scene for conversions.

static var offset: Vector3 = Vector3.ZERO


static func to_map(scene_pos: Vector3) -> Vector3:
	return scene_pos + offset


static func to_scene(map_pos: Vector3) -> Vector3:
	return map_pos - offset


## Moves `nodes` (the world's top-level pieces) back by `by` and tells
## everything else that keeps positions as data (Events.origin_shifted).
static func shift(nodes: Array[Node3D], by: Vector3) -> void:
	offset += by
	for n: Node3D in nodes:
		n.global_position -= by
	Events.origin_shifted.emit(by)


static func reset() -> void:
	offset = Vector3.ZERO
