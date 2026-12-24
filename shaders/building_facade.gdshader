shader_type spatial;
// Window glass of the building kit's panels and doors (MultiMesh). Dark,
// glossy glass; at night a seeded share of the windows is lit, a room's
// warm light brightest at the top. Per-building values are instance
// uniforms on the MultiMeshInstance3D.

instance uniform vec3 glass_color : source_color = vec3(0.1, 0.13, 0.17);
instance uniform float lit_chance = 0.3;
uniform vec3 lit_color : source_color = vec3(1.0, 0.78, 0.45);
// How bright lit windows are (the time of day) and the share of them still on
// (city lights die as the fight goes on).
global uniform vec2 window_light;

varying flat float seed;
varying float height;

void vertex() {
	seed = INSTANCE_CUSTOM.r;
	height = VERTEX.y;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float lit = step(1.0 - lit_chance * window_light.y, hash(vec2(seed * 97.0, 1.3)));
	ALBEDO = glass_color;
	ROUGHNESS = 0.08;
	METALLIC = 0.35;
	SPECULAR = 0.7;
	EMISSION = lit_color * window_light.x * lit * (0.55 + 0.45 * smoothstep(-1.0, 1.0, height));
}
