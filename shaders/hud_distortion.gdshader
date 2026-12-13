shader_type canvas_item;

// HUD overlay: scanlines and slight chromatic split always; tearing bands,
// wobble, flicker and noise grow with sensor damage (degradation) and EMP.
uniform float degradation : hint_range(0.0, 1.0) = 0.0;
uniform float emp : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float g = clamp(degradation * degradation + emp, 0.0, 1.0);
	vec2 uv = UV;
	float band = step(0.985 - g * 0.15, hash(vec2(floor(uv.y * 40.0), floor(TIME * 12.0))));
	uv.x += band * (hash(vec2(floor(TIME * 30.0), floor(uv.y * 40.0))) - 0.5) * 0.06 * g;
	uv.x += sin(uv.y * 80.0 + TIME * 7.0) * 0.0015 * g;
	float ca = 0.0008 + 0.006 * g;
	vec4 c = texture(TEXTURE, uv);
	c.r = texture(TEXTURE, uv + vec2(ca, 0.0)).r;
	c.b = texture(TEXTURE, uv - vec2(ca, 0.0)).b;
	float scan = 0.9 + 0.1 * sin(FRAGCOORD.y * 1.5708);
	float flicker = 1.0 - g * 0.6 * step(0.65, hash(vec2(floor(TIME * 20.0), 1.0)));
	float noise = hash(uv * 400.0 + vec2(TIME)) * g;
	c.rgb = c.rgb * scan + vec3(noise * 0.3);
	c.a = clamp(c.a * flicker * (1.0 - emp * 0.7) + noise * 0.15 * g, 0.0, 1.0);
	COLOR = c;
}
