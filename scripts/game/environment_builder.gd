class_name EnvironmentBuilder
extends RefCounted
## Sky, sun and post-processing environment, plus the quality-tier
## application (also used by tests to verify each tier's parameters).


## How much each blur adds to the bloom, from a few pixels wide to the whole
## screen: a strong halo close round the fire and a faint veil beyond it.
const GLOW_LEVELS: Array[float] = [0.1, 0.2, 0.5, 1.0, 1.0, 0.6, 0.2]
## Air the sun, the lamps and the blasts are seen in (volumetric fog) reaches
## this far (m); their light in it is brightened to show.
const AIR: float = 280.0
const SUN_IN_AIR: float = 4.0
const LAMP_IN_AIR: float = 8.0
## Ambient occlusion fades out between these (m).
const HOLLOWS := Vector2(140.0, 420.0)
## How far light spreads under a kaiju's skin (Godot's scale; its own suits a face).
const SKIN: float = 0.6


static func build(parent: Node3D) -> Dictionary:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	set_sky(env, &"day")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	GradingPreset.load_preset(&"day").apply_grading_only(env)
	set_glow(env)
	env.fog_light_color = Color(0.62, 0.38, 0.28)
	env.fog_density = 0.0008
	env.fog_sky_affect = 0.25
	env.volumetric_fog_density = 0.001
	env.volumetric_fog_length = AIR
	env.volumetric_fog_anisotropy = 0.45
	env.volumetric_fog_ambient_inject = 1.0
	env.ssao_radius = 3.0
	env.ssao_intensity = 2.2
	env.ssao_light_affect = 0.12
	# City-scale SDFGI: coarse cells scroll less often under a 45 m/s camera,
	# and occlusion is the costliest part of its update.
	env.sdfgi_min_cell_size = 0.8
	env.sdfgi_use_occlusion = false
	env.ssr_max_steps = 32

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
	sun.light_volumetric_fog_energy = SUN_IN_AIR
	sun.light_cull_mask &= ~Layers.RENDER_CABIN
	sun.add_to_group(&"sun")  # the cabin has its own beam of it (Cockpit)
	parent.add_child(sun)
	parent.add_child(MirrorView.new(env, sun))
	return {"environment": env, "world_environment": we, "sun": sun}


## The bloom of what burns: its light adds to itself, so the hottest part goes
## white and its colour is left to the edges and the halo. What is brighter
## than `from` (linear, as exposed) starts to bloom, all of it does
## from 1 above that (TimeOfDayDef.glow_from: a day's sky must not).
static func set_glow(env: Environment, from: float = 0.8) -> void:
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_intensity = 0.18
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = from
	env.glow_hdr_scale = 1.0
	env.glow_hdr_luminance_cap = 12.0
	for i: int in GLOW_LEVELS.size():
		env.set_glow_level(i, GLOW_LEVELS[i])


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
		sun.directional_shadow_split_1 = 0.1 if preset.shadow_splits >= 4 else 0.2
		sun.light_angular_distance = 0.5 if preset.fineness >= 2 else 0.0  # edges soften with the way the shadow falls
	if attrs:
		attrs.dof_blur_far_enabled = preset.dof
	if viewport:
		viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(preset.msaa, 0, 2)] as Viewport.MSAA
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if preset.msaa == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
		viewport.texture_mipmap_bias = preset.texture_mipmap_bias
		viewport.mesh_lod_threshold = preset.mesh_lod_threshold
		set_render_scale(viewport, preset.render_scale)
	RenderingServer.directional_shadow_atlas_set_size(preset.shadow_atlas_size, true)
	var fine: int = preset.fineness
	RenderingServer.directional_soft_shadow_filter_set_quality((fine + 1) as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality((fine + 1) as RenderingServer.ShadowQuality)
	RenderingServer.environment_set_ssao_quality(fine as RenderingServer.EnvironmentSSAOQuality, fine < 3, 0.5, 2, HOLLOWS.x, HOLLOWS.y)
	RenderingServer.sub_surface_scattering_set_quality(fine as RenderingServer.SubSurfaceScatteringQuality)
	RenderingServer.sub_surface_scattering_set_scale(SKIN, 0.01)
	RenderingServer.global_shader_parameter_set(&"tree_detail", preset.tree_detail)


## 3D resolution share: below 1 upscaled with FSR2, at 1 native.
static func set_render_scale(viewport: Viewport, s: float) -> void:
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if s < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = s
