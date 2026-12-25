// How a torn or broken piece (particle `id`) has turned by `age` (0 to 1): about
// an axis of its own, slower and slower.
mat3 tumble(int id, float age) {
	vec3 r = fract(sin(vec3(1.0, 2.0, 3.0) * (float(id) + 1.0) * vec3(12.99, 78.23, 37.72)) * 437.58);
	vec3 k = normalize(r - 0.5);
	float a = r.x * TAU + (6.0 + 14.0 * r.y) * (1.0 - (1.0 - age) * (1.0 - age));
	float c = cos(a);
	float s = sin(a);
	return (1.0 - c) * outerProduct(k, k) + mat3(vec3(c, k.z * s, -k.y * s), vec3(-k.z * s, c, k.x * s), vec3(k.y * s, -k.x * s, c));
}
