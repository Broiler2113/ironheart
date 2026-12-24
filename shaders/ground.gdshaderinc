// The ground's real sets, a slice each (Ground.Layer; tools/fetch_world.py GROUND),
// mapped in metres.

#include "res://shaders/terrain.gdshaderinc"

global uniform float weather_wetness;

uniform sampler2DArray layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray layers_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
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

vec2 slope(int l, vec2 at, vec2 dx, vec2 dy) {
	float t = 1.0 / TILE[l];
	return textureGrad(layers_normal, vec3(at * t, float(l)), dx * t, dy * t).rg * 2.0 - 1.0;
}

// A set and a turned, larger copy of it by `k`, so its tiling does not show.
void spread(int l, vec2 at, vec2 dx, vec2 dy, float k, out vec3 c, out vec2 n) {
	const float WIDE = 0.71;
	c = mix(slice(l, at, dx, dy), slice(l, TURN * at * WIDE + 5.3, TURN * dx * WIDE, TURN * dy * WIDE), k);
	n = mix(slope(l, at, dx, dy), slope(l, TURN * at * WIDE + 5.3, TURN * dx * WIDE, TURN * dy * WIDE) * TURN, k);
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
void sidewalk(float rim, float along, vec2 at, vec2 dx, vec2 dy, inout vec3 c, inout vec2 n) {
	const float KERB = 0.42;
	const float WIDTH = 3.4;
	float wide = length(dx) + length(dy);
	float on = 1.0 - smoothstep(WIDTH, WIDTH + max(wide, 0.05), rim);
	bool stone = rim < KERB;
	vec3 slab = stone ? slice(PAVING, vec2(along * 0.5, rim), vec2(length(dx), 0.0), vec2(0.0, length(dy))) * 1.25 : slice(PAVING, at, dx, dy);
	float joint = mix(1.0, smoothstep(0.0, 0.07, abs(rim - KERB)), clamp(1.0 - wide * 4.0, 0.0, 1.0));
	c = mix(c, slab * mix(0.45, 1.0, joint), on);
	n = mix(n, stone ? vec2(0.0) : slope(PAVING, at, dx, dy), on);
}

// Snow lies in the hollows first (`high`: about 1) and rain darkens the
// ground; where it is `sealed` puddles stand.
void weather(vec2 at, vec2 dx, vec2 dy, float high, float sealed, float thin, inout vec3 c, inout vec2 n, out float rough) {
	float puddle = weather_wetness * sealed * smoothstep(1.0, 0.86, high);
	c *= mix(1.0, 0.62, weather_wetness) * mix(1.0, 0.7, puddle);
	n *= 1.0 - 0.9 * puddle;
	rough = mix(mix(0.93, 0.5, weather_wetness), 0.04, puddle);
	float lies = smoothstep(0.0, 0.35, snow * 1.45 * thin - 0.35 * high);
	if (lies > 0.0) {
		vec3 white;
		vec2 soft;
		spread(SNOW, at, dx, dy, 0.5, white, soft);
		c = mix(c, white, lies);
		n = mix(n, soft, lies);
		rough = mix(rough, 0.8, lies);
	}
}
