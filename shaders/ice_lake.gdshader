shader_type spatial;
// A frozen lake (terrain_kit.glb "lake", UV.x the way to the shore): real ice
// under drifted snow. `cells` holds BiomeSim's state per ice_cell square (0
// whole, 0.5 cracked, 1 broken), whose borders run along the ice's own
// cracks: a cracked one is crazed white, a broken one is open dark water
// with the last floes in it.

#include "res://shaders/terrain.gdshaderinc"
#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/mirror.gdshaderinc"
#include "res://shaders/ripples.gdshaderinc"

uniform sampler2D ice_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ice_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cells : filter_nearest, repeat_disable;
uniform vec2 corner;  // m, where cell 0 starts
uniform vec2 span;  // m across all the cells

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float state(vec2 p) {
	return texture(cells, (p - corner) / span).r;
}

void fragment() {
	vec2 u = at.xz / 21.0;
	vec3 ice = texture(ice_albedo, u).rgb;
	vec2 bend = (textureLod(ice_albedo, u * 0.7 + 0.4, 3.0).rg + textureLod(ice_albedo, u.yx * 1.9, 2.0).gr - 0.186) * 24.0;
	vec2 p = at.xz + bend;
	float here = state(p);
	float floe = textureLod(ice_albedo, u * 2.6 + 0.13, 1.0).g;
	float open = step(0.75, here) * step(floe, 0.36);
	float rim = step(0.75, max(max(state(p + vec2(0.7, 0.0)), state(p - vec2(0.7, 0.0))), max(state(p + vec2(0.0, 0.7)), state(p - vec2(0.0, 0.7)))));
	float crazed = step(0.25, here) * (1.0 - open);
	vec3 shards = texture(ice_albedo, u * 3.7).rgb;
	vec3 c = mix(ice * 1.5, ice * 1.2 + shards * shards * 5.0 + 0.10, crazed);
	c = mix(c, vec3(0.75, 0.82, 0.86), rim * (1.0 - open) * 0.7);
	float drift = smoothstep(0.52, 0.95, UV.x + (dot(textureLod(snow_albedo, at.xz / 83.0, 2.0).rgb, vec3(1.0)) - 1.2) * 1.4 + (floe - 0.35) * 0.4);
	c = mix(c, texture(snow_albedo, at.xz / 11.0).rgb, drift * (1.0 - open));
	ALBEDO = mix(c, vec3(0.012, 0.028, 0.035), open);
	vec3 n = mix(lay(texture(ice_normal, u).rg, 1.0), vec3(0.0, 1.0, 0.0), drift);
	vec2 w = at.xz / 9.0;
	n = mix(n, lay(texture(water_normal, w + TIME * 0.02).rg * 0.5 + texture(water_normal, w.yx * 0.7 - TIME * 0.017).rg * 0.5, 0.7), open);
	vec4 wave = ripple(at.xz, length(fwidth(at.xz))) * open;
	n = normalize(n - vec3(wave.x, 0.0, wave.y));
	float foam = froth(at.xz, wave.a);
	ALBEDO = mix(ALBEDO, vec3(0.60, 0.64, 0.66), foam);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float scuffed = mottle(at.xz * 0.16);  // polished by the wind here, frosted there
	ROUGHNESS = mix(mix(0.05 + 0.22 * scuffed * scuffed, 0.5, crazed), 0.85, drift) * (1.0 - open) + mix(0.04, 0.6, foam) * open;
	SPECULAR = 0.65;
	BACKLIGHT = mix(vec3(0.05, 0.12, 0.16), vec3(0.10, 0.13, 0.17), drift) * (1.0 - open);  // light goes into ice and snow
	float clear = max(1.0 - drift, open) * (1.0 - foam);
	RADIANCE = clear > 0.02 ? in_mirror(SCREEN_UV, at.y, n.xz * mix(0.05, 0.08, open) + thrown(wave.xy, VIEW_MATRIX, PROJECTION_MATRIX, dot(VIEW, VIEW_MATRIX[1].xyz)), ROUGHNESS * 0.2, FRAGCOORD.xy, dot(VIEW, VIEW_MATRIX[1].xyz)) * vec4(vec3(1.0), clear) : vec4(0.0);
	ALPHA = 1.0 - smoothstep(0.93, 1.0, UV.x);
}
