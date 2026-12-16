shader_type spatial;
// Explosion shockwave: an expanding sphere that bends what is behind its
// rim (screen-space refraction). `strength` fades it out (set per instance).
render_mode unshaded, blend_mix, cull_back, depth_draw_never, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D distort_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_distort = false;
instance uniform float strength = 0.0;

void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	vec2 wave_n = NORMAL.xy;
	if (has_distort) {
		vec2 dn = texture(distort_normal, UV * vec2(2.0, 1.0)).xy * 2.0 - 1.0;
		wave_n = normalize(wave_n + dn * 0.65);
	}
	vec2 off = wave_n * rim * strength * 0.055;
	ALBEDO = texture(screen, SCREEN_UV - off).rgb;
	ALPHA = clamp(rim * strength * 5.0, 0.0, 1.0);
}
