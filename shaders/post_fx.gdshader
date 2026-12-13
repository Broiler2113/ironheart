shader_type canvas_item;
// Camera effects over the 3D view (under the HUD): chromatic aberration
// pulses on heavy hits, a red vignette as structure runs low, and lens dirt
// lit by bright light (explosions, fires, the low sun).

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float aberration = 0.0;
uniform float vignette = 0.0;
uniform float dirt = 0.6;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = uv - 0.5;
	float ab = aberration * 0.012;
	vec3 col = vec3(texture(screen, uv + dir * ab).r, texture(screen, uv).g, texture(screen, uv - dir * ab).b);
	vec3 bright = max(textureLod(screen, uv, 4.0).rgb - 0.75, 0.0);
	float smudge = smoothstep(0.5, 0.85, noise(uv * vec2(5.0, 3.0))) * 0.7 + smoothstep(0.75, 0.95, noise(uv * 21.0 + 3.0)) * 0.5;
	col += bright * smudge * dirt * 1.5;
	float v = smoothstep(0.3, 0.8, length(dir * vec2(1.0, 0.75))) * vignette;
	col = mix(col, col * vec3(0.55, 0.08, 0.06), v);
	COLOR = vec4(col, 1.0);
}
