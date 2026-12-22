shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;
// A ground stain map (spec v2.3 5.6): baked blood, oil, scorch, acid and
// dust over 256 m of ground, straight alpha.

uniform sampler2D stain : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float roughness = 0.8;

void fragment() {
	vec4 s = texture(stain, UV);
	ALBEDO = s.rgb;
	ALPHA = s.a;
	ROUGHNESS = roughness;
}
