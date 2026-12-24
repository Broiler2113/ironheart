shader_type canvas_item;
// Camera effects over the 3D view (under the HUD): chromatic aberration
// pulses on heavy hits, a red vignette as structure runs low, and lens dirt
// lit by bright light (explosions, fires, the low sun). `pixel` > 1 snaps the
// view to blocks that many pixels wide, except inside the console screens'
// quads (`screens`: four corners each, in screen UV).

uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform float aberration = 0.0;
uniform float vignette = 0.0;
uniform float dirt = 0.6;
uniform float pixel = 1.0;
uniform vec2 screens[32];
uniform int screen_count = 0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Inside the convex quad a, b, c, d (either winding).
bool in_quad(vec2 p, vec2 a, vec2 b, vec2 c, vec2 d) {
	vec4 s = vec4(cross(vec3(b - a, 0.0), vec3(p - a, 0.0)).z, cross(vec3(c - b, 0.0), vec3(p - b, 0.0)).z,
		cross(vec3(d - c, 0.0), vec3(p - c, 0.0)).z, cross(vec3(a - d, 0.0), vec3(p - d, 0.0)).z);
	return all(greaterThanEqual(s, vec4(0.0))) || all(lessThanEqual(s, vec4(0.0)));
}

void fragment() {
	bool sharp = pixel <= 1.0;
	for (int i = 0; i < screen_count && !sharp; i++) {
		sharp = in_quad(SCREEN_UV, screens[i * 4], screens[i * 4 + 1], screens[i * 4 + 2], screens[i * 4 + 3]);
	}
	vec2 uv = sharp ? SCREEN_UV : (floor(FRAGCOORD.xy / pixel) + 0.5) * pixel * SCREEN_PIXEL_SIZE;
	vec2 dir = uv - 0.5;
	float ab = aberration * 0.012;
	vec3 col = texture(screen, uv).rgb;
	if (aberration > 0.0) {
		col.r = texture(screen, uv + dir * ab).r;
		col.b = texture(screen, uv - dir * ab).b;
	}
	// Dirt lights up where the light around it is bright: four wide taps
	// stand in for a blurred copy of the screen (no mipmaps to build).
	float smudge = smoothstep(0.5, 0.85, noise(uv * vec2(5.0, 3.0))) * 0.7 + smoothstep(0.75, 0.95, noise(uv * 21.0 + 3.0)) * 0.5;
	if (smudge > 0.0) {
		vec3 around = texture(screen, uv + vec2(0.02, 0.03)).rgb + texture(screen, uv + vec2(-0.03, 0.02)).rgb
			+ texture(screen, uv + vec2(0.03, -0.02)).rgb + texture(screen, uv + vec2(-0.02, -0.03)).rgb;
		col += max(around * 0.25 - 0.75, 0.0) * smudge * dirt * 1.5;
	}
	float v = smoothstep(0.3, 0.8, length(dir * vec2(1.0, 0.75))) * vignette;
	col = mix(col, col * vec3(0.55, 0.08, 0.06), v);
	COLOR = vec4(col, 1.0);
}
