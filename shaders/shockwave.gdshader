shader_type spatial;
// Explosion shockwave: an expanding sphere that bends what is behind its
// rim (screen-space refraction). `strength` fades it out (set per instance).
render_mode unshaded, blend_mix, cull_back, depth_draw_never, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
instance uniform float strength = 0.0;

void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	vec2 off = NORMAL.xy * rim * strength * 0.05;
	ALBEDO = texture(screen, SCREEN_UV - off).rgb;
	ALPHA = clamp(rim * strength * 5.0, 0.0, 1.0);
}
