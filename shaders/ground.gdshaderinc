// The ground's real sets, a slice each (Ground.Layer; tools/fetch_world.py GROUND),
// mapped in metres.

#include "res://shaders/terrain.gdshaderinc"
#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/mirror.gdshaderinc"

global uniform float weather_wetness;

uniform sampler2DArray layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray layers_normal : filter_linear_mipmap_anisotropic, repeat_enable;  // the roughness in the blue one
uniform vec3 grass_tint = vec3(1.0);  // the season's
uniform float snow : hint_range(0.0, 1.0) = 0.0;

const int YARD = 0;
const int PAVING = 1;
const int GRASS = 2;
const int TRACK = 8;
const int SNOW = 10;
const float TILE[13] = { 30.0, 5.0, 15.0, 30.0, 20.0, 20.0, 15.0, 7.0, 8.0, 25.0, 12.0, 80.0, 8.0 };  // m a slice covers
const mat2 TURN = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));

vec3 slice(int l, vec2 at, vec2 dx, vec2 dy) {
	float t = 1.0 / TILE[l];
	return textureGrad(layers, vec3(at * t, float(l)), dx * t, dy * t).rgb * (l == GRASS ? grass_tint : vec3(1.0));
}

// Its slopes and how rough it is.
vec3 slope(int l, vec2 at, vec2 dx, vec2 dy) {
	float t = 1.0 / TILE[l];
	vec3 s = textureGrad(layers_normal, vec3(at * t, float(l)), dx * t, dy * t).rgb;
	return vec3(s.rg * 2.0 - 1.0, s.b);
}

// A set and a turned, larger copy of it by `k`, so its tiling does not show;
// where only one shows, only that one is read.
void spread(int l, vec2 at, vec2 dx, vec2 dy, float k, out vec3 c, out vec3 n) {
	const float WIDE = 0.71;
	c = vec3(0.0);
	n = vec3(0.0);
	if (k < 1.0) {
		c = slice(l, at, dx, dy) * (1.0 - k);
		n = slope(l, at, dx, dy) * (1.0 - k);
	}
	if (k > 0.0) {
		c += slice(l, TURN * at * WIDE + 5.3, TURN * dx * WIDE, TURN * dy * WIDE) * k;
		vec3 s = slope(l, TURN * at * WIDE + 5.3, TURN * dx * WIDE, TURN * dy * WIDE);
		n += vec3(s.xy * TURN, s.z) * k;
	}
}

vec3 mean_of(int l) {
	return max(textureLod(layers, vec3(0.5, 0.5, float(l)), 12.0).rgb, vec3(0.005));
}

// Slow light and dark over `size` m, about 1: the last slice's patches.
float slow(vec2 at, float size) {
	const int PATCHES = 13;
	return textureLod(layers, vec3(at / size, float(PATCHES)), 3.0).g / mean_of(PATCHES).g;
}

// The kerb stones and slabs `rim` m in from a street, `along` m along it.
void sidewalk(float rim, float along, vec2 at, vec2 dx, vec2 dy, inout vec3 c, inout vec3 n) {
	const float KERB = 0.42;
	const float WIDTH = 3.4;
	float wide = length(dx) + length(dy);
	float on = 1.0 - smoothstep(WIDTH, WIDTH + max(wide, 0.05), rim);
	if (on <= 0.0) {
		return;
	}
	bool stone = rim < KERB;
	vec3 slab = stone ? slice(PAVING, vec2(along * 0.5, rim), vec2(length(dx), 0.0), vec2(0.0, length(dy))) * 1.25 : slice(PAVING, at, dx, dy);
	float joint = mix(1.0, smoothstep(0.0, 0.07, abs(rim - KERB)), clamp(1.0 - wide * 4.0, 0.0, 1.0));
	float trodden = mottle(at * 0.21);  // worn smooth here, stained there
	c = mix(c, slab * mix(0.45, 1.0, joint) * (0.78 + 0.44 * trodden), on);
	n = mix(n, stone ? vec3(0.0, 0.0, 0.7) : slope(PAVING, at, dx, dy) + vec3(0.0, 0.0, 0.32 - 0.3 * trodden), on);
}

// Snow lies in the hollows first (`high`: about 1) and rain darkens the
// ground; where it is `sealed` a film of water shines and puddles stand,
// ringed by the drops. `wet`: how much it mirrors.
void weather(vec2 at, vec2 dx, vec2 dy, float high, float sealed, float thin, float t, inout vec3 c, inout vec3 n, out float wet) {
	wet = 0.0;
	if (weather_wetness > 0.0) {
		float wide = length(dx) + length(dy);
		float puddle = weather_wetness * sealed * smoothstep(1.02, 0.92, high + (mottle(at / 8.0) - 0.5) * 0.45);
		c *= mix(1.0, 0.62, weather_wetness) * mix(1.0, 0.65, puddle);
		n.xy *= 1.0 - 0.94 * puddle;
		n.z = mix(n.z * mix(1.0, mix(0.6, 0.36, sealed), weather_wetness), 0.03, puddle);
		if (puddle > 0.05 && wide < 0.25) {
			n.xy += rain_rings(at, t) * puddle * smoothstep(0.6, 1.0, weather_wetness) * smoothstep(0.25, 0.05, wide) * 0.12;
		}
		wet = weather_wetness * sealed * mix(0.45, 1.0, puddle);
	}
	float lies = snow > 0.0 ? smoothstep(0.0, 0.35, snow * 1.45 * thin - 0.35 * high) : 0.0;
	if (lies > 0.0) {
		vec3 white;
		vec3 soft;
		spread(SNOW, at, dx, dy, 0.5, white, soft);
		c = mix(c, white, lies);
		n = mix(n, soft, lies);
		wet *= 1.0 - lies;
	}
}

// What wet ground mirrors: drawn out where only a film lies on it.
vec4 ground_mirror(vec2 uv, vec3 n, float wet, vec2 pixel, float facing) {
	return wet > 0.02 ? in_mirror(uv, 0.0, n.xy * vec2(0.05, 0.09), n.z * 0.24, pixel, facing) * vec4(vec3(1.0), min(wet * 1.2, 1.0)) : vec4(0.0);
}
