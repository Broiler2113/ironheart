shader_type canvas_item;
// Camera effects over the 3D view (under the HUD): chromatic aberration
// pulses on heavy hits, a red vignette as structure runs low, lens dirt
// lit by bright light (explosions, fires, the low sun), and heat shimmer on the
// glass. `pixel` > 1 snaps the view to blocks that many pixels wide, except on
// the console screens.

#include "res://shaders/console_quads.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform float aberration = 0.0;
uniform float vignette = 0.0;
uniform float dirt = 0.6;
uniform float pixel = 1.0;
uniform float heat = 0.0;
global uniform float film_colour; // GradingPreset.saturation

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// The film look (user request): all colours are a little muted, except blood (a
// red without orange, however dark) and what burns or glows (bright and coloured).
vec3 film(vec3 c) {
	float top = max(c.r, max(c.g, c.b));
	float range = top - min(c.r, min(c.g, c.b));
	float pure = range / max(top, 0.02);
	float blood = smoothstep(0.32, 0.5, pure) * step(top, c.r) * (1.0 - smoothstep(0.1, 0.25, abs(c.g - c.b) / max(range, 0.01)));
	float glow = smoothstep(0.86, 1.0, top) * smoothstep(0.3, 0.55, pure);
	return mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, mix(film_colour, 1.0, max(blood, glow)));
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	bool console = on_console(SCREEN_UV);
	vec2 uv = pixel <= 1.0 || console ? SCREEN_UV : (floor(FRAGCOORD.xy / pixel) + 0.5) * pixel * SCREEN_PIXEL_SIZE;
	// The shimmer bends the finished picture: the copy a 3D shader gets has neither smoke nor fire in it.
	vec2 at = vec2(0.0);
	float hot = 0.0;
	if (heat > 0.001 && !console) {
		vec3 q = to_canvas * vec3(uv, 1.0);
		at = q.xy / q.z * vec2(3.5, 1.0);  // the canvas is that much wider than high
		for (int i = 0; i < 8 && q.z > 0.0; i++) {
			vec2 e = min(at - panes[i].xy * vec2(3.5, 1.0), panes[i].zw * vec2(3.5, 1.0) - at);
			hot = max(hot, smoothstep(0.0, 0.06, min(e.x, e.y)) * heat);
		}
		uv += (vec2(noise(at * 9.0 + vec2(0.0, TIME * 3.0)), noise(at * 9.0 + vec2(7.0, TIME * 2.5))) - 0.5) * 0.014 * hot;
	}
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
	if (!console) {
		col = film(col);
	}
	col += vec3(0.1, 0.035, 0.0) * hot * smoothstep(0.3, 1.0, at.y);
	float v = smoothstep(0.3, 0.8, length(dir * vec2(1.0, 0.75))) * vignette;
	col = mix(col, col * vec3(0.55, 0.08, 0.06), v);
	COLOR = vec4(col, 1.0);
}
