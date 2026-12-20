shader_type canvas_item;

// Console screen look (spec v2.1 1.2, v2.4 1.2: effects are shader code):
// scanlines and a vignette over everything a CockpitScreen draws.

uniform vec2 screen_size = vec2(320.0, 200.0);

void fragment() {
	float scan = 0.84 + 0.16 * step(0.5, fract(FRAGCOORD.y * 0.5));
	vec2 p = FRAGCOORD.xy / screen_size - 0.5;
	COLOR.rgb *= scan * clamp(1.0 - dot(p, p) * 1.2, 0.0, 1.0);
}
