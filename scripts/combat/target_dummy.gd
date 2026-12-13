class_name TargetDummy
extends Node3D
## Weapons-test target used until the monster exists: a swaying tower with
## lockable parts. Arms are armored, the head is flesh, the core is a weak
## point. Broken parts come back after a few seconds.

const PARTS: Dictionary = {
	# id: [position, radius, hit kind, hp]
	&"head": [Vector3(0.0, 46.0, 0.0), 5.0, DamageInfo.Hit.FLESH, 1500.0],
	&"left_arm": [Vector3(-14.0, 30.0, 0.0), 5.5, DamageInfo.Hit.ARMOR, 2500.0],
	&"right_arm": [Vector3(14.0, 30.0, 0.0), 5.5, DamageInfo.Hit.ARMOR, 2500.0],
	&"core": [Vector3(0.0, 24.0, -4.0), 4.0, DamageInfo.Hit.WEAK, 3000.0],
}
const RESPAWN: float = 6.0

var sway: float = 20.0
var hp: Dictionary = {}
var damage_taken: float = 0.0
var hits: int = 0

var _nodes: Dictionary = {}
var _respawn: Dictionary = {}
var _base: Vector3 = Vector3.ZERO
var _t: float = 0.0


func _ready() -> void:
	_base = position
	var m := MeshUtil.mat(Color(0.35, 0.3, 0.28), 0.8)
	MeshUtil.box(Vector3(10.0, 40.0, 8.0), m, self, Vector3(0.0, 20.0, 0.0))
	for id: StringName in PARTS:
		var spec: Array = PARTS[id]
		var area := Area3D.new()
		area.name = String(id)
		area.position = spec[0] as Vector3
		area.collision_layer = Layers.MONSTER_HITBOX
		area.collision_mask = 0
		area.monitoring = false
		area.set_meta(&"part_id", id)
		area.set_meta(&"damage_target", self)
		var cs := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = float(spec[1])
		cs.shape = sphere
		area.add_child(cs)
		var color: Color = [Color.WHITE, Color(0.6, 0.6, 0.65), Color(0.7, 0.2, 0.2), Color(1.0, 0.8, 0.2)][int(spec[2]) % 4]
		MeshUtil.sphere(float(spec[1]), MeshUtil.mat(color, 0.6), area)
		add_child(area)
		_nodes[id] = area
		hp[id] = float(spec[3])


func _physics_process(delta: float) -> void:
	_t += delta
	position = _base + Vector3(sin(_t * 0.4) * sway, 0.0, 0.0)
	for id: StringName in _respawn.keys():
		_respawn[id] = float(_respawn[id]) - delta
		if float(_respawn[id]) <= 0.0:
			_respawn.erase(id)
			hp[id] = float((PARTS[id] as Array)[3])
			(_nodes[id] as Area3D).visible = true
			(_nodes[id] as Area3D).collision_layer = Layers.MONSTER_HITBOX


func take_hit(info: DamageInfo, collider: Object) -> int:
	var id: StringName = collider.get_meta(&"part_id", &"core") if collider else &"core"
	if float(hp[id]) <= 0.0:
		return DamageInfo.Hit.NONE
	hits += 1
	damage_taken += info.amount
	hp[id] = float(hp[id]) - info.amount
	if float(hp[id]) <= 0.0:
		_respawn[id] = RESPAWN
		(_nodes[id] as Area3D).visible = false
		(_nodes[id] as Area3D).collision_layer = 0
		Events.monster_part_broken.emit(id)
	var kind: int = int((PARTS[id] as Array)[2])
	if kind != DamageInfo.Hit.ARMOR:
		VfxManager.spawn(&"blood_puff", info.position, -info.direction, clampf(sqrt(info.amount / 100.0), 0.3, 3.0))
	return kind


func target_candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: StringName in PARTS:
		out.append({"id": id, "node": _nodes[id], "alive": float(hp[id]) > 0.0})
	return out


func part_node(id: StringName) -> Node3D:
	return _nodes.get(id, null) as Node3D
