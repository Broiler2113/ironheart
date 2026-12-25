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

	# 4 m x 3.5 m x 4 m building cell standard (Asset Spec 8.3) with real master concrete
	_add_block(line, "CityCell_4x3.5x4m", Vector3(4.0, 3.5, 4.0), Vector3(-6.0, 1.75, -14.0),
		_load_mat("res://data/art/materials/master_concrete.tres", Color(0.54, 0.53, 0.50)))
	# 4.5 m x 1.6 m x 2.0 m car reference with painted metal
	_add_block(line, "Vehicle_Car_4.5m", Vector3(2.0, 1.6, 4.5), Vector3(3.0, 0.8, -14.0),
		_load_mat("res://data/art/materials/master_metal_painted.tres", Color(0.62, 0.24, 0.20)))
	# 12 m x 12 m x 42 m mid-rise reference tower (tiling check across 42 m height)
	_add_block(line, "Building_42m", Vector3(12.0, 42.0, 12.0), Vector3(20.0, 21.0, -26.0),
		_load_mat("res://data/art/materials/master_brick.tres", Color(0.45, 0.47, 0.50)))
	# 60 m kaiju height reference column with organic hide PBR
	_add_block(line, "KaijuRef_60m", Vector3(18.0, 60.0, 18.0), Vector3(-34.0, 30.0, -34.0),
		_load_mat("res://data/art/materials/master_organic.tres", Color(0.28, 0.22, 0.20)))

	# A2 Terrain & Trim swatch slabs along the foreground for scale & tiling review
	var swatches: Array = [
		["Terrain_Asphalt", "res://data/art/materials/master_asphalt.tres"],
		["Terrain_Grass", "res://data/art/materials/terrain_grass.tres"],
		["Terrain_Mud", "res://data/art/materials/terrain_dirt_mud.tres"],
		["Terrain_Rock", "res://data/art/materials/terrain_rock.tres"],
		["Terrain_Snow", "res://data/art/materials/terrain_snow.tres"],
		["Terrain_Sand", "res://data/art/materials/terrain_sand.tres"],
		["Terrain_Volcanic", "res://data/art/materials/terrain_volcanic.tres"],
		["Trim_Industrial", "res://data/art/materials/trim_industrial.tres"],
	]
	for idx: int in swatches.size():
		var pair: Array = swatches[idx] as Array
		var x: float = (float(idx) - 3.5) * 6.5
		_add_block(line, str(pair[0]), Vector3(5.4, 3.2, 1.2), Vector3(x, 1.6, 8.0),
			_load_mat(str(pair[1]), Color(0.5, 0.5, 0.5)))

	if stage.stage_camera:
		stage.stage_camera.look_at_from_position(Vector3(0.0, 18.0, 48.0), Vector3(0.0, 12.0, -14.0))


func _load_mat(path: String, fallback_col: Color) -> Material:
	if ResourceLoader.exists(path):
		var m: Material = load(path) as Material
		if m != null:
			return m
	return LookdevStage.mat(fallback_col, 0.8)


func _add_block(parent: Node3D, label: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi: MeshInstance3D = MeshUtil.add(bm, mat, parent, pos)
	mi.name = label
	markers[label] = mi
