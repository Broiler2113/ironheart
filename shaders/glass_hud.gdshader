shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// Diegetic Glass HUD projection (spec v2.1 1.3):
// Displays a region of GlassHudViewport on a cockpit window pane. Depth-tested
// so interior struts and frames occlude it; cracks, sensor damage, EMP and
// power loss distort, dim or blank it; shattered panes draw nothing.

uniform sampler2D hud_tex : source_color, filter_linear;
uniform vec4 uv_rect = vec4(0.0, 0.0, 1.0, 1.0); // x, y, width, height in GlassHudViewport
uniform float brightness = 1.0;
uniform float contrast = 1.0;
uniform float degradation = 0.0;
uniform float emp = 0.0;
uniform float power_dim = 1.0;
uniform float crack_amount = 0.0;
uniform float reduced_flicker = 0.0;
uniform float shattered = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	if (shattered > 0.5) {
		discard;
	}
	vec2 uv = uv_rect.xy + UV * uv_rect.zw;
	float g = clamp(degradation + emp, 0.0, 1.0);
	float flk_scale = mix(1.0, 0.15, reduced_flicker);
	// Crack local refraction / smear of projected HUD lines.
	if (crack_amount > 0.01) {
		vec2 j = vec2(hash(floor(UV * 36.0) + vec2(3.1)), hash(floor(UV * 36.0) + vec2(7.7))) - 0.5;
		uv += j * 0.012 * crack_amount;
	}
	// Sensor degradation & EMP horizontal tearing bands.
	if (g > 0.01) {
		float band = step(0.97 - g * 0.16, hash(vec2(floor(uv.y * 42.0), floor(TIME * 10.0 * flk_scale))));
		uv.x += band * (hash(vec2(floor(TIME * 24.0 * flk_scale), floor(uv.y * 42.0))) - 0.5) * 0.05 * g * flk_scale;
	}
	float ca = (0.0005 + 0.004 * g) * flk_scale;
	vec4 sample_c = texture(hud_tex, uv);
	sample_c.r = texture(hud_tex, uv + vec2(ca, 0.0)).r;
	sample_c.b = texture(hud_tex, uv - vec2(ca, 0.0)).b;

	float scan = mix(0.92 + 0.08 * sin(UV.y * 360.0), 1.0, reduced_flicker * 0.6);
	float flk = 1.0 - g * 0.45 * flk_scale * step(0.7, hash(vec2(floor(TIME * 16.0), 1.0)));
	vec3 col = ((sample_c.rgb - 0.5) * max(contrast, 0.5) + 0.5);
	col = max(col, vec3(0.0)) * scan * brightness * power_dim * flk * (1.0 - emp * 0.85);
	float alpha = sample_c.a * clamp(power_dim * flk * (1.0 - emp * 0.8), 0.0, 1.0);
	ALBEDO = col * alpha;
	ALPHA = alpha;
}
