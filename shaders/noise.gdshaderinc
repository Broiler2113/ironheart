// Value noise without textures: damp, dirt and wear laid over the real sets,
// so their tiling breaks up and no two spots shine alike.

float grit(vec2 p) {
	vec3 q = fract(p.xyx * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float blotch(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(grit(i), grit(i + vec2(1.0, 0.0)), f.x), mix(grit(i + vec2(0.0, 1.0)), grit(i + 1.0), f.x), f.y);
}

// Two octaves, 0 to 1 about a half.
float mottle(vec2 p) {
	return blotch(p) * 0.65 + blotch(mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + 17.0) * 0.35;
}

// The slopes of the rings falling drops draw on standing water, `at` in metres.
vec2 rain_rings(vec2 at, float t) {
	vec2 n = vec2(0.0);
	for (int k = 0; k < 2; k++) {
		vec2 p = at * (0.9 + 0.5 * float(k)) + float(k) * 7.3;
		vec2 cell = floor(p);
		float h = grit(cell + 31.0 * float(k));
		float age = fract(t * 1.3 + h);
		vec2 d = p - cell - 0.5 - (vec2(grit(cell + 5.0), grit(cell + 9.0)) - 0.5) * 0.5;
		float r = length(d);
		float ring = r - age * 0.45;
		n += d / max(r, 0.01) * sin(ring * 60.0) * exp(-ring * ring * 300.0) * (1.0 - age);
	}
	return n;
}
