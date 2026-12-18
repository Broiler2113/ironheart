shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// IRONHEART Unified Master Surface Shader (Asset Spec Sections 5.3, 6, 13 A1).
// Prevents visual clash across mixed asset sources via:
// - Optional world/object-space triplanar mapping (no blur on 30 m mechs / 80 m towers)
// - Real PBR Albedo, Normal, and packed ORM (R=AO, G=Roughness, B=Metallic) textures
// - Dual-frequency macro/micro breakup to eliminate visible tiling
// - Shared wear/grime layer: ground soot, vertical rust/rain streaks, edge wear, wetness
// - Palette tinting, roughness remap, emissive discipline, and v2 damage-mark hooks

uniform vec4 albedo_tint : source_color = vec4(0.85, 0.85, 0.85, 1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_textures = false;
uniform sampler2D detail_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_detail_normal = false;
uniform float detail_normal_scale : hint_range(0.5, 24.0) = 4.0;
uniform float detail_normal_strength : hint_range(0.0, 1.5) = 0.45;

uniform bool use_triplanar = true;
uniform float uv_scale : hint_range(0.05, 16.0) = 0.25;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;

uniform float roughness_base : hint_range(0.02, 1.0) = 0.65;
uniform float roughness_min : hint_range(0.0, 1.0) = 0.15;
uniform float roughness_max : hint_range(0.0, 1.0) = 0.96;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.0;
uniform float metallic_scale : hint_range(0.0, 1.0) = 1.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.85;

// Macro/micro breakup & unified wear/grime parameters
uniform float detail_scale : hint_range(0.5, 24.0) = 3.5;
uniform float macro_variation : hint_range(0.0, 0.4) = 0.14;
uniform float grime_amount : hint_range(0.0, 1.0) = 0.35;
uniform float grime_height : hint_range(0.5, 25.0) = 4.5;
uniform vec3 grime_color : source_color = vec3(0.09, 0.085, 0.075);
uniform float rust_amount : hint_range(0.0, 1.0) = 0.22;
uniform vec3 rust_color : source_color = vec3(0.36, 0.15, 0.06);
uniform float edge_wear : hint_range(0.0, 1.0) = 0.25;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

// Emissive (reserved for UI, warnings, weapon heat, fire, weak points)
uniform vec3 emissive_color : source_color = vec3(0.0, 0.0, 0.0);
uniform float emissive_energy : hint_range(0.0, 12.0) = 0.0;

// Damage-mark compatibility (v2 section 14)
uniform int mark_count = 0;
uniform vec4 marks[16];      // xyz local pos, w radius
uniform vec2 mark_info[16];  // x depth, y type (0 dent, 1 scorch, 2 crack, 3 chip)

varying vec3 v_world_pos;
varying vec3 v_world_nrm;
varying vec3 v_local_pos;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x),
			mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
			mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

vec4 triplanar_sample_scaled(sampler2D tex, vec3 pos, vec3 blend, float sc) {
	vec4 sx = texture(tex, pos.zy * sc);
	vec4 sy = texture(tex, pos.xz * sc);
	vec4 sz = texture(tex, pos.xy * sc);
	return sx * blend.x + sy * blend.y + sz * blend.z;
}

vec4 triplanar_sample(sampler2D tex, vec3 pos, vec3 blend) {
	return triplanar_sample_scaled(tex, pos, blend, uv_scale);
}

void vertex() {
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 blend = pow(abs(v_world_nrm), vec3(4.0));
	blend /= max(blend.x + blend.y + blend.z, 0.0001);

	vec3 base_col = albedo_tint.rgb;
	float ao = 1.0;
	float rough = roughness_base;
	float metal = metallic_base;
	vec3 nrm_map = vec3(0.5, 0.5, 1.0);
	bool wrote_nrm = false;

	if (has_textures) {
		vec4 alb = use_triplanar ? triplanar_sample(albedo_tex, v_world_pos, blend) : texture(albedo_tex, UV * uv_scale);
		vec4 orm = use_triplanar ? triplanar_sample(orm_tex, v_world_pos, blend) : texture(orm_tex, UV * uv_scale);
		vec4 nrm = use_triplanar ? triplanar_sample(normal_tex, v_world_pos, blend) : texture(normal_tex, UV * uv_scale);
		base_col = alb.rgb * albedo_tint.rgb;
		ao = mix(1.0, orm.r, ao_strength);
		rough = mix(roughness_min, roughness_max, orm.g);
		metal = clamp(max(metallic_base, orm.b * metallic_scale), 0.0, 1.0);
		nrm_map = nrm.rgb;
		wrote_nrm = true;
	}
	if (has_detail_normal) {
		vec3 dn = (use_triplanar ? triplanar_sample_scaled(detail_normal_tex, v_world_pos, blend, uv_scale * detail_normal_scale) : texture(detail_normal_tex, UV * uv_scale * detail_normal_scale)).rgb;
		vec3 n1 = nrm_map * 2.0 - 1.0;
		vec3 n2 = (dn * 2.0 - 1.0) * vec3(detail_normal_strength, detail_normal_strength, 1.0);
		nrm_map = normalize(vec3(n1.xy + n2.xy, max(0.05, n1.z * n2.z))) * 0.5 + 0.5;
		wrote_nrm = true;
	}
	if (wrote_nrm) {
		NORMAL_MAP = nrm_map;
		NORMAL_MAP_DEPTH = normal_strength;
	}

	// Dual-frequency macro + micro breakup prevents tiling on 30-80 m structures
	float macro_n = noise3(v_world_pos * 0.18);
	float micro_n = noise3(v_world_pos * detail_scale);
	base_col *= 1.0 + (macro_n - 0.5) * macro_variation * 2.0 + (micro_n - 0.5) * 0.06;
	rough = clamp(rough + (macro_n - 0.5) * 0.14, 0.04, 1.0);

	// Ground-hugging grime & soot + upward dirt settlement
	float ground_mask = (1.0 - smoothstep(0.0, grime_height, max(v_world_pos.y, 0.0))) * (0.55 + 0.45 * macro_n);
	float upward_dust = smoothstep(0.55, 0.95, v_world_nrm.y) * 0.35 * macro_n;
	float total_grime = clamp((ground_mask + upward_dust) * grime_amount, 0.0, 0.85);
	base_col = mix(base_col, grime_color, total_grime);
	rough = mix(rough, 0.95, total_grime);
	metal = mix(metal, 0.05, total_grime);

	// Vertical rust / water streaks along sides
	float streak_n = noise3(vec3(v_world_pos.x * 1.4, v_world_pos.y * 0.18, v_world_pos.z * 1.4));
	float side_mask = 1.0 - abs(v_world_nrm.y);
	float rust_mask = smoothstep(0.58, 0.82, streak_n) * side_mask * rust_amount;
	base_col = mix(base_col, rust_color, rust_mask);
	rough = mix(rough, 0.88, rust_mask);
	metal = mix(metal, 0.15, rust_mask);

	// Edge wear sheen (highlights exposed metal on grazing/creased normals)
	float crease = clamp((1.0 - ao) * 1.4 + (1.0 - abs(v_world_nrm.y)) * smoothstep(0.62, 0.85, micro_n) * 0.4, 0.0, 1.0);
	float wear_m = crease * edge_wear;
	base_col = mix(base_col, vec3(0.58, 0.59, 0.61), wear_m * 0.55);
	rough = mix(rough, 0.28, wear_m * 0.6);
	metal = mix(metal, 0.85, wear_m * 0.6);

	// Damage marks (scorch & paint chip)
	for (int i = 0; i < mark_count && i < 16; i++) {
		float d = length(v_local_pos - marks[i].xyz);
		float r = marks[i].w;
		if (d < r * 1.4) {
			float f = 1.0 - smoothstep(r * 0.4, r * 1.4, d);
			int t = int(mark_info[i].y + 0.5);
			if (t == 1) {
				base_col = mix(base_col, vec3(0.03, 0.025, 0.02), f * 0.9);
				rough = mix(rough, 0.96, f);
			} else if (t == 3) {
				base_col = mix(base_col, vec3(0.60, 0.61, 0.63), f * 0.8);
				metal = mix(metal, 0.92, f * 0.8);
				rough = mix(rough, 0.30, f * 0.8);
			}
		}
	}

	// Surface wetness (rain/storm darkens porous albedo & drops roughness)
	if (wetness > 0.01) {
		base_col *= mix(1.0, 0.62, wetness);
		rough = mix(rough, 0.12, wetness * 0.75);
	}

	ALBEDO = base_col;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	AO = ao;
	if (emissive_energy > 0.001) {
		EMISSION = emissive_color * emissive_energy;
	}
}
