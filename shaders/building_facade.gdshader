shader_type spatial;
// Window glass of the building kit's panels and doors (MultiMesh). Dark,
// glossy glass; at night a seeded share of the windows is lit, a room's
// warm light brightest at the top. Per-building values are instance
// uniforms on the MultiMeshInstance3D.

#include "res://shaders/noise.gdshaderinc"

instance uniform vec3 glass_color : source_color = vec3(0.1, 0.13, 0.17);
instance uniform float lit_chance = 0.3;
uniform vec3 lit_color : source_color = vec3(1.0, 0.78, 0.45);
// How bright lit windows are (the time of day) and the share of them still on
// (city lights die as the fight goes on).
global uniform vec2 window_light;

varying flat float seed;
varying float height;
varying vec2 pane;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	seed = INSTANCE_CUSTOM.r;
	height = VERTEX.y;
	pane = VERTEX.xy;
	// No two panes hang quite true: each mirrors its own piece of the sky.
	NORMAL = normalize(NORMAL + (vec3(hash(vec2(seed, 0.17)), hash(vec2(seed, 0.57)), hash(vec2(seed, 0.91))) - 0.5) * 0.07);
}

void fragment() {
	float lit = step(1.0 - lit_chance * window_light.y, hash(vec2(seed * 97.0, 1.3)));
	float dirt = smoothstep(0.45, 0.85, mottle(pane * vec2(2.3, 0.5) + seed * 61.0));  // washed down in streaks
	ALBEDO = mix(glass_color, vec3(0.16, 0.15, 0.13), dirt * 0.4);
	ROUGHNESS = 0.06 + 0.22 * dirt;
	METALLIC = 0.35;
	SPECULAR = 0.8;
	EMISSION = lit_color * window_light.x * lit * (0.55 + 0.45 * smoothstep(-1.0, 1.0, height));
}
