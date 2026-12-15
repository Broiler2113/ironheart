class_name ScaleWalkthrough
extends Node3D
## Scale walkthrough review scene (Asset Spec 11): lets a reviewer eyeball scale
## consistency across a 1.8 m human, 4.5 m vehicle, 4x4x3.5 m building cell,
## 30 m mech silhouette, and 60 m kaiju height tower in one shared neutral space.

var markers: Dictionary = {}


func _ready() -> void:
	var stage := LookdevStage.new()
	stage.name = "BaseStage"
	add_child(stage)

	var line := Node3D.new()
	line.name = "ScaleLineup"
	add_child(line)

	# 4 m x 3.5 m x 4 m building cell standard (Asset Spec 8.3)
	_add_block(line, "CityCell_4x3.5x4m", Vector3(4.0, 3.5, 4.0), Vector3(-4.0, 1.75, -14.0), Color(0.54, 0.53, 0.50))
	# 4.5 m x 1.6 m x 2.0 m car reference
	_add_block(line, "Vehicle_Car_4.5m", Vector3(2.0, 1.6, 4.5), Vector3(3.0, 0.8, -14.0), Color(0.62, 0.24, 0.20))
	# 12 m x 12 m x 42 m mid-rise reference tower (12 floors x 3.5 m)
	_add_block(line, "Building_42m", Vector3(12.0, 42.0, 12.0), Vector3(20.0, 21.0, -26.0), Color(0.45, 0.47, 0.50))
	# 60 m kaiju height reference column
	_add_block(line, "KaijuRef_60m", Vector3(18.0, 60.0, 18.0), Vector3(-34.0, 30.0, -34.0), Color(0.28, 0.22, 0.20))

	if stage.stage_camera:
		stage.stage_camera.look_at_from_position(Vector3(0.0, 22.0, 68.0), Vector3(0.0, 18.0, -16.0))


func _add_block(parent: Node3D, label: String, sz: Vector3, pos: Vector3, col: Color) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi: MeshInstance3D = MeshUtil.add(bm, MeshUtil.mat(col, 0.8), parent, pos)
	mi.name = label
	markers[label] = mi
