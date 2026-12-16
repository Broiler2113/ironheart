shader_type spatial;
// Inland river / floodwater / open-lake shader (no coastal/ocean maps).
// Dual-scrolling normal ripples, Fresnel sky tint, and surge foam crests.
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec4 shallow_color : source_color = vec4(0.14, 0.24, 0.27, 0.84);
uniform vec4 deep_color : source_color = vec4(0.06, 0.11, 0.15, 0.94);
uniform vec3 foam_color : source_color = vec3(0.74, 0.79, 0.82);
uniform float flow_speed = 0.22;
uniform float uv_scale = 0.06;
uniform float foam_amount : hint_range(0.0, 1.0) = 0.25;
uniform sampler2D detail_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_detail_normal = false;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv_a = world_pos.xz * uv_scale + vec2(0.0, TIME * flow_speed);
	vec2 uv_b = world_pos.xz * (uv_scale * 1.65) + vec2(TIME * flow_speed * 0.35, -TIME * flow_speed * 0.72);
	vec3 n_detail = vec3(0.5, 0.5, 1.0);
	if (has_detail_normal) {
		vec3 na = texture(detail_normal_tex, uv_a).rgb;
		vec3 nb = texture(detail_normal_tex, uv_b).rgb;
		n_detail = normalize(mix(na, nb, 0.5));
	} else {
		float w1 = sin(uv_a.x * 11.0 + uv_a.y * 8.0) * 0.5 + 0.5;
		float w2 = cos(uv_b.x * 9.0 - uv_b.y * 13.0) * 0.5 + 0.5;
		n_detail = vec3(0.45 + 0.1 * w1, 0.45 + 0.1 * w2, 1.0);
	}
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float wave_crest = smoothstep(0.56, 0.85, n_detail.r * 0.5 + n_detail.g * 0.5);
	vec4 base = mix(deep_color, shallow_color, clamp(fresnel * 0.85 + 0.25, 0.0, 1.0));
	vec3 col = mix(base.rgb, foam_color, wave_crest * foam_amount);
	ALBEDO = col;
	ALPHA = clamp(base.a + wave_crest * foam_amount * 0.15, 0.65, 0.98);
	ROUGHNESS = mix(0.12, 0.38, wave_crest * foam_amount);
	METALLIC = 0.05;
	SPECULAR = 0.65;
	NORMAL_MAP = n_detail;
	NORMAL_MAP_DEPTH = 0.85;
}
