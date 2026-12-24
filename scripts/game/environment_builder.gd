class_name EnvironmentBuilder
extends RefCounted
## Sky, sun and post-processing environment, plus the quality-tier
## application (also used by tests to verify each tier's parameters).


static func build(parent: Node3D) -> Dictionary:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	set_sky(env, &"day")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.glow_intensity = 0.6
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.1
	env.fog_light_color = Color(0.62, 0.38, 0.28)
	env.fog_density = 0.0008
	env.fog_sky_affect = 0.25
	env.volumetric_fog_density = 0.0018
	env.volumetric_fog_albedo = Color(0.85, 0.65, 0.55)
	env.volumetric_fog_length = 280.0
	env.ssao_radius = 3.0
	env.ssao_intensity = 1.6
	# City-scale SDFGI: coarse cells scroll less often under a 45 m/s camera,
	# and occlusion is the costliest part of its update.
	env.sdfgi_min_cell_size = 0.8
	env.sdfgi_use_occlusion = false
	env.ssr_max_steps = 32
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	env.adjustment_contrast = 1.05

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_far_distance = 900.0
	attrs.dof_blur_far_transition = 400.0
	attrs.dof_blur_amount = 0.04
	we.camera_attributes = attrs
	parent.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.62, 0.38)
	sun.light_energy = 1.25
	sun.rotation_degrees = Vector3(-14.0, -38.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_blend_splits = true
	sun.light_cull_mask &= ~Layers.RENDER_CABIN
	parent.add_child(sun)
	return {"environment": env, "world_environment": we, "sun": sun}


## The sky of a grading preset (slot sky.hdri.<key>), at its energy times `light`.
static func set_sky(env: Environment, key: StringName, light: float = 1.0) -> void:
	if env.sky == null:
		var made := ShaderMaterial.new()
		made.shader = load("res://shaders/sky_panorama.gdshader")
		env.sky = Sky.new()
		env.sky.sky_material = made
	var mat := env.sky.sky_material as ShaderMaterial
	mat.set_shader_parameter(&"panorama", ContentRegistry.fetch("sky.hdri.%s" % key))
	mat.set_shader_parameter(&"energy", GradingPreset.load_preset(key).sky_energy * light)


static func apply_quality(env: Environment, sun: DirectionalLight3D, viewport: Viewport, preset: QualityPreset, attrs: CameraAttributesPractical = null) -> void:
	env.sdfgi_enabled = preset.sdfgi
	env.ssao_enabled = preset.ssao
	env.ssr_enabled = preset.ssr
	env.volumetric_fog_enabled = preset.volumetric_fog
	env.glow_enabled = preset.glow
	env.fog_enabled = preset.fog
	if sun:
		sun.directional_shadow_max_distance = preset.shadow_distance
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if preset.shadow_splits >= 4 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	if attrs:
		attrs.dof_blur_far_enabled = preset.dof
	if viewport:
		viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(preset.msaa, 0, 2)] as Viewport.MSAA
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if preset.msaa == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
		viewport.texture_mipmap_bias = preset.texture_mipmap_bias
		viewport.mesh_lod_threshold = preset.mesh_lod_threshold
		set_render_scale(viewport, preset.render_scale)
	RenderingServer.directional_shadow_atlas_set_size(preset.shadow_atlas_size, true)
	RenderingServer.global_shader_parameter_set(&"tree_detail", preset.tree_detail)


## 3D resolution share: below 1 upscaled with FSR2, at 1 native.
static func set_render_scale(viewport: Viewport, s: float) -> void:
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if s < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = s
