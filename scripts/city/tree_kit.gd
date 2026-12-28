class_name TreeKit
extends RefCounted
## The biomes' trees (assets/models/nature/, tools/derive_nature.py: a real
## tree's trunk with its crown as cards rendered from its own boughs, and
## LOD_Cards for far away) on the shared `foliage` shader. Props and the
## scattered woods draw both meshes; the shader shows each tree as one or the
## other by its distance (`QualityPreset.tree_detail`).

const DIR: String = "res://assets/models/nature/"
const TREES: Dictionary[StringName, String] = {
	&"forest": "tree_fir", &"mountains": "tree_fir", &"dam": "tree_fir", &"tundra": "tree_fir",
	&"volcanic": "tree_burnt", &"desert": "tree_quiver", &"swamp": "tree_swamp", &"city": "tree_broadleaf",
}
## The ones whose leaves turn with the season.
const DECIDUOUS: Array[String] = ["tree_broadleaf", "tree_swamp"]

const NEEDLES := Vector3(0.24, 0.34, 0.36)  ## a fir wood is darker and bluer than the scanned young tree

static var _meshes: Dictionary = {}  ## tree name -> [the tree, its far cards]


static func path(biome: StringName) -> String:
	return "%s%s.glb" % [DIR, TREES.get(biome, TREES[&"city"])]


## The biome's far cards at any distance (the woods past the map's edge).
static func cards_only(biome: StringName) -> ShaderMaterial:
	var m := mesh(biome, true).surface_get_material(0).duplicate() as ShaderMaterial
	m.set_shader_parameter(&"always", true)
	return m


## How far a group of near trees `size` m wide is still worth drawing.
static func reach(size: float) -> float:
	return Settings.quality_preset().tree_detail + 8.0 + size * 0.71


## The biome's tree or its far cards, dressed for the season.
static func mesh(biome: StringName, stand_in: bool = false) -> Mesh:
	var id: String = TREES.get(biome, TREES[&"city"])
	if not _meshes.has(id):
		var root: Node = (load(DIR + id + ".glb") as PackedScene).instantiate()
		var pair: Array[Mesh] = []
		for part: String in [id, "LOD_Cards"]:
			var mat := ShaderMaterial.new()
			mat.shader = load("res://shaders/foliage.gdshader")
			mat.set_shader_parameter(&"albedo_tex", load(DIR + id + "_albedo.png"))
			mat.set_shader_parameter(&"normal_tex", load(DIR + id + "_normal.png"))
			mat.set_shader_parameter(&"stand_in", not pair.is_empty())
			pair.append((root.find_child(part, true, false) as MeshInstance3D).mesh)
			pair[-1].surface_set_material(0, mat)
		root.free()
		_meshes[id] = pair
	var m: Mesh = (_meshes[id] as Array[Mesh])[1 if stand_in else 0]
	var worn := m.surface_get_material(0) as ShaderMaterial
	worn.set_shader_parameter(&"season", season_tint() if id in DECIDUOUS else (NEEDLES if id == "tree_fir" else Vector3.ONE))
	worn.set_shader_parameter(&"snow", maxf(WeatherManager.season_def().snow_cover, 0.75 if biome == &"tundra" else 0.0))
	return m


## The season's leaves and grass over their pictures, which are of summer.
static func season_tint() -> Vector3:
	var a: Color = WeatherManager.season_def().foliage.srgb_to_linear()
	var b: Color = WeatherManager.season_def(&"summer").foliage.srgb_to_linear()
	return Vector3(a.r / b.r, a.g / b.g, a.b / b.b)
