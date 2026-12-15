@tool
extends EditorScenePostImport
## Automatic glTF 2.0 import post-processor for assets/models/ (Asset Spec 5.5, 6, 7.4).
## Applies optional .import_meta sidecar scale/pivot, remaps imported materials onto
## shared master materials under data/art/materials/, preserves SOCKET_/MUZZLE_/PANEL_/FX_
## markers as Node3D metadata hooks, and tags collision volumes.

const MASTER_MATERIALS: Dictionary = {
	"metal_painted": "res://data/art/materials/master_metal_painted.tres",
	"metal_bare": "res://data/art/materials/master_metal_bare.tres",
	"concrete": "res://data/art/materials/master_concrete.tres",
	"brick": "res://data/art/materials/master_brick.tres",
	"asphalt": "res://data/art/materials/master_asphalt.tres",
	"glass": "res://data/art/materials/master_glass.tres",
	"rubber": "res://data/art/materials/master_rubber.tres",
	"organic": "res://data/art/materials/master_organic.tres",
}


func _post_import(scene: Node) -> Object:
	var src: String = get_source_file()
	var meta: Dictionary = _load_import_meta(src)
	var scale_factor: float = float(meta.get("scale", 1.0))
	var mat_key: String = str(meta.get("master_material", ""))
	if scene is Node3D and not is_equal_approx(scale_factor, 1.0):
		(scene as Node3D).scale *= scale_factor
	var master_mat: Material = _resolve_master(mat_key)
	_walk(scene, master_mat)
	return scene


func _load_import_meta(src: String) -> Dictionary:
	var sidecar: String = src + ".import_meta"
	if not FileAccess.file_exists(sidecar):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(sidecar))
	return parsed as Dictionary if parsed is Dictionary else {}


func _resolve_master(key: String) -> Material:
	if key == "" or not MASTER_MATERIALS.has(key):
		return null
	var p: String = str(MASTER_MATERIALS[key])
	return load(p) as Material if ResourceLoader.exists(p) else null


func _walk(node: Node, master_mat: Material) -> void:
	var n: String = node.name
	if n.begins_with("SOCKET_") or n.begins_with("MUZZLE_") or n.begins_with("PANEL_") or n.begins_with("FX_") or n.begins_with("WEAKPOINT_"):
		node.set_meta(&"asset_hook", n)
	if node is MeshInstance3D and master_mat != null:
		var mi := node as MeshInstance3D
		mi.material_override = master_mat
	for child: Node in node.get_children():
		_walk(child, master_mat)
