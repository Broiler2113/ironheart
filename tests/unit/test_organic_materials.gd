extends GutTest
## Spec v2.2 Q2 proxies: every monster surface wears MasterOrganic with real
## maps, subsurface scattering and wetness; the looks are data; biome and
## ability variants reach the hide.

const SHADER: String = "res://shaders/master_organic.gdshader"


func _body(seed_value: int, size: int) -> MonsterBody:
	var body := MonsterBody.new()
	add_child_autofree(body)
	body.build(self, MonsterGenerator.generate(seed_value, size))
	return body


func _materials(n: Node, out: Array[Material]) -> void:
	var mi := n as MeshInstance3D
	if mi != null and mi.mesh != null:
		if mi.material_override != null:
			out.append(mi.material_override)
		else:
			for i: int in mi.mesh.get_surface_count():
				out.append(mi.get_active_material(i))
	for c: Node in n.get_children():
		_materials(c, out)


func test_every_monster_surface_is_master_organic() -> void:
	var plans: Dictionary = {}
	for s: int in range(4100, 4160):
		var stats: MonsterStats = MonsterGenerator.generate(s, s % 2)
		if plans.has(stats.plan):
			continue
		plans[stats.plan] = true
		var body: MonsterBody = _body(s, s % 2)
		var mats: Array[Material] = []
		_materials(body, mats)
		assert_gt(mats.size(), 20, "plan %d has surfaces" % stats.plan)
		for m: Material in mats:
			var sm := m as ShaderMaterial
			assert_true(sm != null and sm.shader.resource_path == SHADER,
				"plan %d: %s wears MasterOrganic" % [stats.plan, m])
			if sm == null:
				break
		var hide: ShaderMaterial = body._hide
		assert_true(hide.get_shader_parameter(&"has_skin_tex"), "the hide binds real maps")
		assert_true(hide.get_shader_parameter(&"has_height"), "the hide has a height map for parallax")
		assert_true(hide.get_shader_parameter(&"has_detail"), "the hide layers a detail normal")
		assert_gt(float(hide.get_shader_parameter(&"sss_strength")), 0.0, "SSS on the hide")
		assert_gt(float(hide.get_shader_parameter(&"wetness")) + float(hide.get_shader_parameter(&"cavity_wetness")), 0.0, "wetness on the hide")
		assert_gt(float(body._gum.get_shader_parameter(&"wetness")), 0.5, "the mouth is wet")
		assert_gt(float(body._eye_mat.get_shader_parameter(&"wetness")), 0.9, "the eyes are wet")
	assert_eq(plans.size(), 4, "all four body plans checked")


func test_looks_use_real_sets_only() -> void:
	var dir := DirAccess.open("res://data/monster/organic")
	var files: PackedStringArray = dir.get_files()
	assert_gte(files.size(), 12)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/ASSET_MANIFEST.json"))
	var sourced: Dictionary = {}
	for e: Dictionary in manifest["entries"]:
		if e["provenance"] == "sourced":
			for p: String in e["local_paths"]:
				sourced[p] = true
	for f: String in files:
		var def := load("res://data/monster/organic/" + f.trim_suffix(".remap")) as OrganicMaterialDef
		for slug: String in [def.texture_set, def.detail_set]:
			if slug != "":
				assert_true(sourced.has("assets/textures/materials/%s_albedo.jpg" % slug), "%s: %s is a sourced set" % [f, slug])


func test_biome_and_ability_variants_reach_the_hide() -> void:
	var biome := BiomeWorld.new()
	biome.def = load("res://data/world/biomes/swamp.tres") as BiomeDef
	GameState.biome = biome
	var stats: MonsterStats = MonsterGenerator.generate(4101, 0)
	var acid: StringName = &""
	for ab: AbilityDef in MonsterGenConfig.get_config().abilities:
		if ab.element == DamageInfo.Type.ACID:
			acid = ab.id
	stats.abilities = [acid]
	var body := MonsterBody.new()
	add_child_autofree(body)
	body.build(self, stats)
	GameState.biome = null
	biome.free()
	var hide: ShaderMaterial = body._hide
	assert_almost_eq(float(hide.get_shader_parameter(&"dirt_amount")), biome_dirt(), 0.001, "the swamp's grime")
	assert_gt(float(hide.get_shader_parameter(&"wetness")), 0.4, "the swamp wets the hide")
	var vein: Color = hide.get_shader_parameter(&"vein_color")
	assert_gt(vein.g, vein.r, "acid veins glow green")


func biome_dirt() -> float:
	return (load("res://data/world/biomes/swamp.tres") as BiomeDef).organic_dirt.a
