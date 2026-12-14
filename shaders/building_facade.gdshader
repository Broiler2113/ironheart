shader_type spatial;
// Window panels of the destructible buildings (MultiMesh). The instance
// colour tints the frame; windows are drawn procedurally on the panel's
// faces (local +-Z), a seeded share of them lit. Per-building values are
// instance uniforms on the MultiMeshInstance3D.

instance uniform vec3 glass_color : source_color = vec3(0.1, 0.13, 0.17);
instance uniform vec2 cell_size = vec2(5.0, 4.0);
instance uniform float windows = 3.0;
instance uniform float lit_chance = 0.3;
uniform vec3 lit_color : source_color = vec3(1.0, 0.78, 0.45);
uniform float lit_energy = 2.2;
// Share of the lit windows still on (city lights die as the fight goes on).
uniform float lights_left = 1.0;

varying vec3 local_pos;
varying vec3 local_normal;
varying flat float seed;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	seed = INSTANCE_CUSTOM.r;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 tint = COLOR.rgb;
	ALBEDO = tint;
	ROUGHNESS = 0.85;
	if (abs(local_normal.z) > 0.5) {
		float u = (local_pos.x / cell_size.x + 0.5) * windows;
		float v = local_pos.y / cell_size.y + 0.5;
		float fu = fract(u);
		float win = step(0.14, fu) * step(fu, 0.86) * step(0.3, v) * step(v, 0.86);
		float lit = step(1.0 - lit_chance * lights_left, hash(vec2(floor(u), seed * 97.0)));
		ALBEDO = mix(tint, glass_color, win);
		ROUGHNESS = mix(0.85, 0.12, win);
		METALLIC = 0.25 * win;
		EMISSION = lit_color * lit_energy * lit * win;
	}
}
