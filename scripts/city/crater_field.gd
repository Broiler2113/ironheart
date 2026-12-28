class_name CraterField
extends Node3D
## The holes shells and stomps leave in the ground (user request), for good:
## a square each that shows a bowl (`crater` shader) and a ring of the slabs
## that broke up round it (tools/city/crater.sculta). Only the picture is
## deep. ponytail: feet and rubble stay on the flat ground; a bed like the
## ponds' (Ground.solid) if anything ever has to stand in one.

const PATH: String = "res://assets/models/city/crater.glb"
const RIMS: int = 3
const UP: float = 0.17  ## on top of the pavements (WorldGen's PAD)
const FLOATS: int = 16

var count: int = 0
var _data: Array[PackedFloat32Array] = []  ## of the holes, then of each kind of rim
var _nodes: Array[MultiMeshInstance3D] = []


func _init() -> void:
	name = "Craters"
	for k: int in RIMS + 1:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if k == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(node)
		_nodes.append(node)
		_data.append(PackedFloat32Array())


## A hole of radius `r` (m) at `at` (this node's space), `burnt` 0 to 1.
func dig(at: Vector3, r: float, burnt: float) -> void:
	var holes: PackedFloat32Array = _data[0]
	for o: int in range(0, holes.size(), FLOATS):
		if Vector2(holes[o + 3] - at.x, holes[o + 11] - at.z).length() + r * 0.4 < holes[o + 12]:
			return  # it falls into a bigger one
	dress()
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var turn := Basis(Vector3.UP, rng.randf() * TAU)
	var look := Color(r, clampf(r * 0.4, 0.8, 3.4), rng.randf() * 50.0, burnt)
	var up: float = UP + 0.002 * float(count % 20)  # where two meet, the newer lies on top
	_put(0, Transform3D(Basis.from_scale(Vector3.ONE * r), Vector3(at.x, up, at.z)), look)
	_put(1 + rng.randi() % RIMS, Transform3D(turn * Basis.from_scale(Vector3(r, r * 0.9, r)), Vector3(at.x, 0.12, at.z)), look)
	count += 1


func _put(k: int, xf: Transform3D, look: Color) -> void:
	var b: Basis = xf.basis
	_data[k].append_array([b.x.x, b.y.x, b.z.x, xf.origin.x, b.x.y, b.y.y, b.z.y, xf.origin.y, b.x.z, b.y.z, b.z.z, xf.origin.z, look.r, look.g, look.b, look.a])
	var mm: MultiMesh = _nodes[k].multimesh
	mm.instance_count = floori(_data[k].size() / float(FLOATS))
	mm.buffer = _data[k]


## Its meshes and materials: at the first hole, or behind the loading screen (City.warm).
func dress() -> void:
	if _nodes[0].multimesh.mesh != null:
		return
	var biome: StringName = GameState.biome.def.id if GameState.biome else &"city"
	var square := QuadMesh.new()
	square.size = Vector2(2.0, 2.0)
	square.orientation = PlaneMesh.FACE_Y
	_nodes[0].multimesh.mesh = square
	_nodes[0].material_override = Ground.broken("crater", biome)
	for k: int in RIMS:
		_nodes[k + 1].multimesh.mesh = MeshUtil.from_scene(PATH, "rim_%d" % k)
		_nodes[k + 1].material_override = Ground.broken("crater_rim", biome)
