// Shared by the terrain shaders: real sets mapped in world metres.

// A normal map (its two stored channels) laid on ground that faces up:
// u runs east, v south. World space, y up.
vec3 lay(vec2 rg, float depth) {
	vec2 n = (rg * 2.0 - 1.0) * depth;
	return vec3(n.x, sqrt(max(1.0 - dot(n, n), 0.05)), -n.y);
}

// Two turned copies of a set hide its tiling: `spread_at` is where the second
// one is sampled, `spread_mix` its share, by the set's own slow pattern.
vec2 spread_at(vec2 at) {
	return mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80)) * at * 0.71 + vec2(0.37, 0.61);
}

float spread_mix(sampler2D albedo, vec2 at) {
	float slow = dot(textureLod(albedo, at * 0.071, 3.0).rgb, vec3(1.0)) / max(dot(textureLod(albedo, vec2(0.5), 12.0).rgb, vec3(1.0)), 0.01);
	return smoothstep(0.85, 1.15, slow);
}
