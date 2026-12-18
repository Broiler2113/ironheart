class_name HorizonWorld
extends Node3D
## The far rim of the 1.28 km fight arena. A 360-degree skyline and mountain
## skirt wrap past the playable city so looking around never reveals a square
## map edge. Everything here is static, has no collision and casts no shadows;
## each ring batches to a handful of draw calls (data/world/horizon.tres).

const DEF_PATH: String = "res://data/world/horizon.tres"

var config: HorizonDef = null
var playable_half: float = 640.0


func setup(p_half: float, p_biome: BiomeDef, p_seed: int, p_config: HorizonDef = null) -> void:
	config = p_config if p_config != null else load(DEF_PATH) as HorizonDef
	if config == null:
		push_warning("HorizonWorld: res://data/world/horizon.tres is missing")
		return
	playable_half = p_half
	var root := Node3D.new()
	root.name = "Horizon"
	add_child(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var urban: bool = p_biome == null or p_biome.id == &"city" or p_biome.id == &"dam"
	if urban:
		var skyline := Node3D.new()
		skyline.name = "Skyline"
		root.add_child(skyline)
		_build_skyline(skyline, rng)
	var mountains := Node3D.new()
	mountains.name = "Mountains"
	root.add_child(mountains)
	_build_mountains(mountains, rng, p_biome, urban)


func _build_skyline(parent: Node3D, rng: RandomNumberGenerator) -> void:
	if config.skyline_count <= 0:
		return
	var concrete: Material = MeshUtil.pbr_mat("metal_plate_02", Color(0.27, 0.30, 0.34), 0.94, 0.0, 0.05, true, false)
	var far: Material = MeshUtil.pbr_mat("worn_asphalt", Color(0.40, 0.43, 0.47), 0.96, 0.0, 0.05, true, false)
	var windows: Material = MeshUtil.mat(Color(0.62, 0.58, 0.44), 0.8, 0.0, Color(0.42, 0.34, 0.16), 0.5)
	var step: float = TAU / float(config.skyline_count)
	for i: int in config.skyline_count:
		var a: float = TAU * float(i) / float(config.skyline_count) + rng.randf_range(-step * 0.35, step * 0.35)
		var r: float = playable_half + rng.randf_range(config.skyline_radius.x, config.skyline_radius.y)
		var h: float = rng.randf_range(config.skyline_height.x, config.skyline_height.y)
		var w: float = lerpf(config.skyline_width.x, config.skyline_width.y, h / maxf(config.skyline_height.y, 1.0))
		var d: float = w * rng.randf_range(0.7, 1.4)
		var p := Vector3(cos(a) * r, h * 0.5, sin(a) * r)
		var yaw: float = rad_to_deg(-a)
		var mi := MeshUtil.box(Vector3(w, h, d), far if i % 3 == 0 else concrete, parent, p, Vector3(0.0, yaw, 0.0))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if rng.randf() < 0.26:
			var crown := MeshUtil.box(Vector3(w * 0.45, h * 0.14, d * 0.45), windows, parent,
				Vector3(p.x, h * 1.05, p.z), Vector3(0.0, yaw, 0.0))
			crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	MeshUtil.batch(parent)


func _build_mountains(parent: Node3D, rng: RandomNumberGenerator, p_biome: BiomeDef, urban: bool) -> void:
	if config.mountain_count <= 0:
		return
	var ground: Color = p_biome.ground if p_biome != null else Color(0.33, 0.35, 0.32)
	var edge: Color = p_biome.edge if p_biome != null else Color(0.38, 0.36, 0.33)
	var rock: Material = MeshUtil.pbr_mat("rock_face_03", edge.lerp(ground, 0.45).lerp(Color.WHITE, 0.18),
		0.98, 0.0, 0.035, true, false)
	var cap: Material = MeshUtil.pbr_mat("snow_02", Color(0.72, 0.78, 0.84), 0.96, 0.0, 0.03, true, false)
	var highlands: float = 0.8
	var snow: float = WeatherManager.season_def().snow_cover
	if p_biome != null:
		match p_biome.id:
			&"mountains":
				highlands = 1.3
			&"volcanic":
				highlands = 1.2
			&"tundra":
				highlands = 1.05
			&"swamp", &"dam":
				highlands = 0.55
	var step: float = TAU / float(config.mountain_count)
	for i: int in config.mountain_count:
		var a: float = TAU * float(i) / float(config.mountain_count) + rng.randf_range(-step * 0.4, step * 0.4)
		var r: float = playable_half + rng.randf_range(config.mountain_radius.x, config.mountain_radius.y)
		var h: float = rng.randf_range(config.mountain_height.x, config.mountain_height.y) * highlands
		var base: float = rng.randf_range(config.mountain_width.x, config.mountain_width.y)
		var p := Vector3(cos(a) * r, h * 0.5 - 10.0, sin(a) * r)
		var mi := MeshUtil.cylinder(0.0, base * 0.5, h, rock, parent, p,
			Vector3(0.0, rad_to_deg(a), 0.0), 5 if urban else 6)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if snow > 0.2 or (p_biome != null and p_biome.id == &"tundra"):
			var crest := MeshUtil.cylinder(0.0, base * 0.16, h * 0.22, cap, parent,
				Vector3(p.x, h * 0.89 - 10.0, p.z), Vector3(0.0, rad_to_deg(a), 0.0), 6)
			crest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	MeshUtil.batch(parent)
