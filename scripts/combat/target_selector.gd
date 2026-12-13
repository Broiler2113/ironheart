class_name TargetSelector
extends RefCounted
## Target part selection. Candidates are Dictionaries:
## {"id": StringName, "node": Node3D, "alive": bool}, in a fixed order.


## Index of the alive candidate closest to the aim ray within max_angle, or -1.
static func best_in_cone(candidates: Array[Dictionary], origin: Vector3, aim_dir: Vector3, max_angle: float) -> int:
	var best: int = -1
	var best_angle: float = max_angle
	for i: int in candidates.size():
		var c: Dictionary = candidates[i]
		if not bool(c["alive"]):
			continue
		var node: Node3D = c["node"] as Node3D
		if node == null:
			continue
		var a: float = aim_dir.angle_to(node.global_position - origin)
		if a <= best_angle:
			best_angle = a
			best = i
	return best


## Next alive candidate id after current_id in list order (step +1 or -1),
## wrapping around. Returns &"" when nothing is alive.
static func cycle(candidates: Array[Dictionary], current_id: StringName, step: int) -> StringName:
	var n: int = candidates.size()
	if n == 0:
		return &""
	var start: int = -1
	for i: int in n:
		if candidates[i]["id"] == current_id:
			start = i
	if start < 0:
		start = -1 if step > 0 else 0
	for k: int in range(1, n + 1):
		var j: int = posmod(start + k * signi(step), n)
		if bool(candidates[j]["alive"]):
			return candidates[j]["id"] as StringName
	return &""


static func find(candidates: Array[Dictionary], id: StringName) -> Dictionary:
	for c: Dictionary in candidates:
		if c["id"] == id:
			return c
	return {}
