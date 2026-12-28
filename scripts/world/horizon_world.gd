class_name HorizonWorld
extends Node3D
## What stands past a mission map's edge, so no look around ends at a square
## rim: a ring of real mountains (assets/models/nature/horizon_<range>.glb,
## USGS elevation bent round the map by tools/derive_terrain.py) with woods
## on its slopes, and round a city a skyline of far
## buildings. All static, without collision or shadows, a handful of draws
## (data/world/horizon.tres).

const DEF_PATH: String = "res://data/world/horizon.tres"
const HALF: float = 1500.0  ## m: the half map the ranges are made for
## The range round each biome, the sets it wears and how: `tint` colours its
## flatter ground, `tall` scales its heights, snow lies above `snow` m,
## `woods` trees stand on its slopes. `turn` quarter turns bring its best side
## before the drop's window; its `crater` (where, and how wide) burns.
const RANGES: Dictionary[StringName, Dictionary] = {
	&"city": {"range": "hills", "flat": "far_grass", "steep": "far_rocks", "tall": 1.0, "woods": 9000},
	&"forest": {"range": "hills", "flat": "far_grass", "steep": "far_rocks", "tint": Color(0.52, 0.62, 0.45), "tall": 1.3, "woods": 14000},
	&"swamp": {"range": "hills", "flat": "far_grass", "steep": "far_moor", "tall": 0.5, "woods": 10000},
	&"dam": {"range": "alps", "flat": "far_moor", "steep": "far_cliff", "tall": 0.7, "snow": 430.0, "woods": 8000},
	&"mountains": {"range": "alps", "flat": "far_moor", "steep": "far_cliff", "tall": 1.0, "snow": 380.0, "woods": 7000},
	&"tundra": {"range": "alps", "flat": "far_moor", "steep": "far_cliff", "tall": 0.7, "snow": 20.0, "woods": 3000},
	&"volcanic": {"range": "volcano", "flat": "burnt_ground", "steep": "basalt", "tint": Color(0.62, 0.6, 0.58), "tall": 1.2, "woods": 1500, "turn": 1, "crater": Vector4(-3148.0, 701.0, -1126.0, 95.0)},
	&"desert": {"range": "mesa", "flat": "far_sand", "steep": "far_mesa", "tint": Color(0.92, 0.84, 0.7), "tall": 1.0, "woods": 0},
}

var config: HorizonDef = null


func setup(p_half: float, p_biome: BiomeDef, p_seed: int, p_config: HorizonDef = null) -> void:
	config = p_config if p_config != null else load(DEF_PATH) as HorizonDef
	var root := Node3D.new()
	root.name = "Horizon"
	add_child(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var id: StringName = p_biome.id if p_biome else &"city"
	if id == &"city":
		root.add_child(_skyline(p_half, rng))
	root.add_child(_mountains(p_half, id, rng))


## Far buildings in a band past the edge, drawn like the streamed city's.
func _skyline(half: float, rng: RandomNumberGenerator) -> MeshInstance3D:
	var boxes := WorldGen.Pieces.new()
	var kinds: Array[BuildingArchetype] = (load(StreamWorld.WORLD_PATH) as WorldLayout).downtown.archetypes
	var count: int = roundi(config.skyline_count * half / HALF)
	for i: int in count:
		var a: float = TAU * (float(i) + rng.randf_range(-0.35, 0.35)) / float(count)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var at: Vector3 = dir * (half / maxf(absf(dir.x), absf(dir.z)) + rng.randf_range(config.skyline_radius.x, config.skyline_radius.y))
		var tall: float = rng.randf()
		var h: float = lerpf(config.skyline_height.x, config.skyline_height.y, tall * tall)
		var w: float = lerpf(config.skyline_width.x, config.skyline_width.y, tall)
		var kind: BuildingArchetype = kinds[rng.randi() % kinds.size()]
		boxes.box(at, rng.randf() * PI, Vector3(w, h, w * rng.randf_range(0.7, 1.4)), Building.tint(kind, rng) * 0.25,
			Vector2(5.0, 3.2), BuildingArchetype.KIT_ALBEDO.keys().find(kind.kit))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, boxes.arrays())
	mesh.surface_set_material(0, ChunkStreamer.hlod_material())
	return _still(mesh, "Skyline")


func _mountains(half: float, id: StringName, rng: RandomNumberGenerator) -> Node3D:
	var how: Dictionary = RANGES.get(id, RANGES[&"city"])
	var path: String = "%shorizon_%s" % [TreeKit.DIR, how["range"]]
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/far_terrain.gdshader")
	mat.set_shader_parameter(&"relief", load(path + "_relief.png"))
	for part: String in ["flat", "steep"]:
		mat.set_shader_parameter(part + "_tex", load("res://assets/textures/materials/%s_albedo.jpg" % how[part]))
	mat.set_shader_parameter(&"snow_tex", load("res://assets/textures/materials/snow_02_albedo.jpg"))
	mat.set_shader_parameter(&"flat_tint", how.get("tint", Color.WHITE))
	mat.set_shader_parameter(&"wider", half - HALF)
	mat.set_shader_parameter(&"tall", how["tall"])
	# A snowy season brings the snow line down to the valley.
	mat.set_shader_parameter(&"snow_from", lerpf(how.get("snow", 700.0), -100.0, WeatherManager.season_def().snow_cover))
	var ring := Node3D.new()
	ring.name = "Mountains"
	var made: Node = (load(path + ".glb") as PackedScene).instantiate()
	for part: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
		var sector: MeshInstance3D = _still(part.mesh, part.name)
		sector.material_override = mat
		sector.extra_cull_margin = (half - HALF) * 1.5
		ring.add_child(sector)
		if int(how["woods"]) > 0:
			ring.add_child(_woods(part.mesh, half, id, float(how["tall"]), roundi(int(how["woods"]) / 8.0), rng))
	made.free()
	ring.rotation.y = -PI * 0.5 * float(how.get("turn", 0))
	if how.has("crater"):
		var at: Vector4 = how["crater"]
		mat.set_shader_parameter(&"crater", at)
		var out := Vector2(at.x, at.z).normalized()
		out *= (half - HALF) / maxf(absf(out.x), absf(out.y))
		ring.add_child(_plume(Vector3(at.x + out.x, at.y * float(how["tall"]), at.z + out.y), at.w))
	return ring


## The smoke over a burning crater, slow for its size and there from the start.
func _plume(at: Vector3, wide: float) -> GPUParticles3D:
	var p: GPUParticles3D = EffectLibrary.continuous(&"smoke_column")
	EffectLibrary.set_layer_scale(p, wide / 6.0)
	p.position = at
	p.speed_scale = 0.12
	p.preprocess = p.lifetime
	p.visibility_aabb = AABB(Vector3(-2000.0, -200.0, -2000.0), Vector3(4000.0, 4000.0, 4000.0))
	p.emitting = true
	return p


## Trees (their far cards) on a sector's gentler lower slopes.
func _woods(sector: Mesh, half: float, id: StringName, tall: float, count: int, rng: RandomNumberGenerator) -> MultiMeshInstance3D:
	var a: Array = sector.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var tri: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var buffer := PackedFloat32Array()
	for k: int in count * 2:  # about half fall on ground that carries them
		var t: int = rng.randi_range(0, floori(tri.size() / 3.0) - 1) * 3
		var u: float = sqrt(rng.randf())
		var w: float = rng.randf() * u
		var p: Vector3 = v[tri[t]] * (1.0 - u) + v[tri[t + 1]] * (u - w) + v[tri[t + 2]] * w
		if n[tri[t]].y < 0.8 or p.y * tall > 330.0:
			continue
		var dir := Vector3(p.x, 0.0, p.z).normalized()
		p += dir * (half - HALF) / maxf(absf(dir.x), absf(dir.z))
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.7))
		buffer.append_array([b.x.x, b.y.x, b.z.x, p.x, b.x.y, b.y.y, b.z.y, p.y * tall - 0.5, b.x.z, b.y.z, b.z.z, p.z])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = TreeKit.mesh(id, true)
	mm.instance_count = floori(buffer.size() / 12.0)
	mm.buffer = buffer
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Woods"
	mmi.multimesh = mm
	mmi.material_override = TreeKit.cards_only(id)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


static func _still(mesh: Mesh, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.layers |= Layers.RENDER_MIRROR
	return mi
