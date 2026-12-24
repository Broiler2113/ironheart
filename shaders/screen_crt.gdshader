shader_type canvas_item;

// Console screen look (spec v2.1 1.2, v2.4 1.2: effects are shader code):
// scanlines (one dark row per two layout rows of the 200-row screen) and a
// vignette over everything a CockpitScreen draws, at any viewport resolution.

void fragment() {
	float scan = 0.84 + 0.16 * step(0.5, fract(SCREEN_UV.y * 100.0));
	vec2 p = SCREEN_UV - 0.5;
	COLOR.rgb *= scan * clamp(1.0 - dot(p, p) * 1.2, 0.0, 1.0);
}
