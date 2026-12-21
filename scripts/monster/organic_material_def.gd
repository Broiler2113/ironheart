class_name OrganicMaterialDef
extends Resource
## One MasterOrganic look (spec v2.2 4.5): hide, belly, plates, bone, claws,
## mouth, wounds, core, eyes. `data/monster/organic/*.tres`; see
## docs/TUNING.md. `make()` builds the material; textures are the real CC0
## sets in assets/textures/materials/<set>_{albedo,normal,orm,height}.jpg.

const SHADER: Shader = preload("res://shaders/master_organic.gdshader")
const MAPS: String = "res://assets/textures/materials/%s_%s.jpg"
const FLESH_SET: String = "flesh_hide"

## Texture set slug ("" = colour only, like the eyes).
@export var texture_set: String
## Finer set whose normal map is layered over the first ("" = none).
@export var detail_set: String
@export var base_color := Color.BLACK
## How much base_color tints the albedo map (0 = the map as it is).
@export var tint_strength: float
@export var roughness: float
@export var specular: float
@export var uv_scale: float
@export var detail_uv_scale: float
@export var detail_strength: float
@export var normal_strength: float
## Parallax shift in UV units at full height.
@export var parallax_depth: float
@export_group("Layers")
@export var scar_amount: float
@export var dirt_amount: float
@export var dirt_color := Color.BLACK
@export var mucus_amount: float
@export var growth_amount: float
@export var growth_color := Color.BLACK
@export var wetness: float
@export var cavity_wetness: float
@export_group("Light")
@export var sss_strength: float
@export var sss_color := Color.BLACK
## Thickness (m) light still passes through: membranes and fins glow backlit.
@export var sss_depth: float
@export var rim: float
@export var rim_tint: float
@export var emission_color := Color.BLACK
@export var emission_energy: float
## Open wounds show the flesh set.
@export var wounds: bool


func make() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	for k: String in ["tint_strength", "specular_level:specular", "base_roughness:roughness",
			"skin_uv_scale:uv_scale", "detail_uv_scale", "detail_strength", "normal_strength",
			"parallax_depth", "scar_amount", "dirt_amount", "mucus_amount", "growth_amount",
			"wetness", "cavity_wetness", "sss_strength", "sss_depth", "rim_amount:rim", "rim_tint",
			"emission_energy"]:
		var pair: PackedStringArray = k.split(":")
		m.set_shader_parameter(StringName(pair[0]), get(pair[pair.size() - 1]))
	# Colours as Color: a Vector3 in a source_color uniform is lost when the
	# material is duplicated.
	for k: String in ["base_color", "dirt_color", "growth_color", "sss_color", "emission_color"]:
		m.set_shader_parameter(StringName(k), get(k))
	if texture_set != "" and _bind(m, texture_set, "skin"):
		m.set_shader_parameter(&"has_skin_tex", true)
		var h: Texture2D = MeshUtil._cached_tex(MAPS % [texture_set, "height"])
		m.set_shader_parameter(&"skin_height_tex", h)
		m.set_shader_parameter(&"has_height", h != null)
	if detail_set != "":
		var dn: Texture2D = MeshUtil._cached_tex(MAPS % [detail_set, "normal"])
		m.set_shader_parameter(&"detail_normal_tex", dn)
		m.set_shader_parameter(&"has_detail", dn != null)
	if wounds:
		m.set_shader_parameter(&"flesh_albedo_tex", MeshUtil._cached_tex(MAPS % [FLESH_SET, "albedo"]))
		m.set_shader_parameter(&"flesh_normal_tex", MeshUtil._cached_tex(MAPS % [FLESH_SET, "normal"]))
		m.set_shader_parameter(&"has_flesh", true)
	return m


static func _bind(m: ShaderMaterial, slug: String, prefix: String) -> bool:
	var ok: bool = true
	for map: String in ["albedo", "normal", "orm"]:
		var t: Texture2D = MeshUtil._cached_tex(MAPS % [slug, map])
		ok = ok and t != null
		m.set_shader_parameter(StringName("%s_%s_tex" % [prefix, map]), t)
	return ok
