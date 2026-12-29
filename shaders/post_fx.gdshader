shader_type canvas_item;
// Camera effects over the 3D view (under the HUD): chromatic aberration
// pulses on heavy hits, a red vignette as structure runs low, and what the
// finished picture does in the window (spec v2.5 2.5): heat shimmer, shock
// rings, the tremble of heavy guns, colour fringes along the frame, streaks and
// glare round what is bright, the grime they light up, the console mirrored in
// the glass. `pixel` > 1 snaps the view to blocks that many pixels wide, except on
// the console screens.

#include "res://shaders/console_quads.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform float aberration = 0.0;
uniform float vignette = 0.0;
uniform float dirt = 0.6;
uniform sampler2D blurred : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D grime_tex : hint_default_black, filter_linear_mipmap, repeat_enable; // glass_grime.png
uniform sampler2D glare_tex : hint_default_black, filter_linear, repeat_disable; // glass_glare.png: star, a lens's ghost, halo
uniform mat3 from_canvas; // the other way round of to_canvas
uniform float optics = 0.0; // 1 when seen from the seat
uniform int streaks = 6; // taps to a side; 0 leaves the glare out too
uniform vec4 glares[4]; // screen UV, size (of the picture's height), strength
uniform vec3 glare_colors[4];
uniform int glare_count = 0;
uniform vec4 shocks[2]; // rings through the glass: canvas (3.5 : 1), radius, strength
uniform vec2 tremor = vec2(0.0); // screen UV
uniform float dim = 0.0; // how far the glass has darkened (cockpit_glass.gdshader does it)
uniform float sill = 1.3; // canvas height the console is mirrored about
uniform float mirrored = 0.2;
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

// The part of a light above `most`, in its own colour.
vec3 above(vec3 c, float most) {
	float top = max(c.r, max(c.g, c.b));
	return c * max(top - most, 0.0) / max(top, 0.01);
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
	float within = 0.0; // how far from the frame, on the glass
	vec3 q = to_canvas * vec3(uv, 1.0);
	if (optics > 0.0 && !console && q.z > 0.0) {
		at = q.xy / q.z * vec2(3.5, 1.0);  // the canvas is that much wider than high
		for (int i = 0; i < 8; i++) {
			vec2 e = min(at - panes[i].xy * vec2(3.5, 1.0), panes[i].zw * vec2(3.5, 1.0) - at);
			within = max(within, min(e.x, e.y));
		}
	}
	float glass = smoothstep(0.0, 0.05, within);
	float hot = glass * heat;
	float square = SCREEN_PIXEL_SIZE.x / SCREEN_PIXEL_SIZE.y; // the picture's height over its width
	if (glass > 0.0) {
		uv += tremor * glass;
		for (int i = 0; i < 2; i++) {
			vec2 d = at - shocks[i].xy;
			float r = length(d);
			float w = (r - shocks[i].z) / 0.12;
			if (shocks[i].w > 0.0 && abs(w) < 1.0) {
				uv += d / max(r, 0.01) * vec2(square, 1.0) * sin(w * 6.2832) * (1.0 - w * w) * shocks[i].w * 0.012 * glass;
			}
		}
	}
	if (hot > 0.001) {
		uv += (vec2(noise(at * 9.0 + vec2(0.0, TIME * 3.0)), noise(at * 9.0 + vec2(7.0, TIME * 2.5))) - 0.5) * 0.014 * hot;
	}
	vec2 dir = uv - 0.5;
	float ab = aberration * 0.012 + glass * (1.0 - smoothstep(0.03, 0.2, within)) * 0.005;
	vec3 col = texture(screen, uv).rgb;
	if (ab > 0.0) {
		col.r = texture(screen, uv + dir * ab).r;
		col.b = texture(screen, uv - dir * ab).b;
	}
	float veil = smoothstep(-0.1, 0.0, within); // light spreads to the frame's very edge
	if (veil > 0.0 && optics > 0.0) {
		// What lies on the glass lights up round what is bright.
		vec4 grime = texture(grime_tex, at * 1.3);
		vec3 around = textureLod(blurred, uv, 4.0).rgb;
		col += above(around, 0.8) * (smoothstep(0.25, 0.9, grime.r) + 0.8 * smoothstep(0.5, 0.9, grime.a)) * dirt * 1.5 * veil;
		vec3 light = vec3(0.0);
		// Streaks to both sides of what is far brighter than all round it.
		vec3 all = textureLod(blurred, uv, 7.0).rgb;
		float most = max(max(all.r, max(all.g, all.b)) * 1.3, 0.86);
		for (int i = 1; i <= streaks; i++) {
			float x = pow(float(i) / float(streaks), 1.5) * 0.3;
			float lod = 2.0 + 3.0 * float(i) / float(streaks);
			light += (above(textureLod(blurred, uv + vec2(x * square, 0.0), lod).rgb, most) + above(textureLod(blurred, uv - vec2(x * square, 0.0), lod).rgb, most))
				* (1.0 - x * 3.0) * 0.9 / float(streaks);
		}
		// The sun's and the blasts' own: a star, a halo that shows the dust, and the ghosts opposite.
		for (int i = 0; i < glare_count; i++) {
			vec4 g = glares[i];
			float seen = smoothstep(0.55, 0.95, dot(textureLod(blurred, g.xy, 3.0).rgb, vec3(0.3333))) * g.w;
			if (seen > 0.004) {
				vec2 d = (uv - g.xy) / vec2(square, 1.0) / g.z;
				vec2 ghost = (uv - 0.5 + (g.xy - 0.5) * 0.55) / vec2(square, 1.0) / (g.z * 0.3);
				vec2 small = (uv - 0.5 + (g.xy - 0.5) * 0.2) / vec2(square, 1.0) / (g.z * 0.13);
				float halo = texture(glare_tex, clamp(d * 0.55 + 0.5, 0.0, 1.0)).b * (0.35 + grime.r) * exp(-dot(d, d) * 2.0);
				light += glare_colors[i] * seen * (texture(glare_tex, clamp(d + 0.5, 0.0, 1.0)).r * 0.9 + halo * 0.3
					+ exp(-dot(d, d) * 3.0) * 0.12
					+ texture(glare_tex, clamp(ghost + 0.5, 0.0, 1.0)).g * 0.05 + texture(glare_tex, clamp(small + 0.5, 0.0, 1.0)).g * 0.07);
			}
		}
		// The console, upside down in the glass.
		vec3 back = from_canvas * vec3(at.x / 3.5, 2.0 * sill - at.y, 1.0);
		vec2 low = back.xy / back.z;
		if (low == clamp(low, vec2(0.0), vec2(1.0))) {
			light += textureLod(blurred, low, 1.5).rgb * mirrored * smoothstep(1.0, 0.9, low.y) * smoothstep(1.0, 0.0, sill - at.y);
		}
		col += light * veil * (1.0 - 0.7 * dim) * (1.0 - 0.6 * dot(col, vec3(0.3333))); // what is bright already gains little
	}
	if (!console) {
		col = film(col);
	}
	col += vec3(0.1, 0.035, 0.0) * hot * smoothstep(0.3, 1.0, at.y);
	float v = smoothstep(0.3, 0.8, length(dir * vec2(1.0, 0.75))) * vignette;
	col = mix(col, col * vec3(0.55, 0.08, 0.06), v);
	COLOR = vec4(col, 1.0);
}
