// How a parcel of blood breaks up into drops: one answer for what draws them
// in the air (blood_drops.gdshader), what paints them where they land
// (blood_field.glsl) and BloodGouts, which lets the biggest ones run. So a
// mark lies where its drop was seen to come down, and no two are alike.

const int BLOOD_DROPS = 48;  // a parcel's, in
const int BLOOD_STRANDS = 6;  // strands that part from each other as they fly

// PCG: whole numbers, so that the CPU gets the very same ones.
uint blood_hash(uint x) {
	x = x * 747796405u + 2891336453u;
	x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
	return (x >> 22u) ^ x;
}

float blood_rand(uint seed, uint k) {
	return float(blood_hash(seed + k) >> 8u) / 16777216.0;
}

// Drop `k` of parcel `seed`: which way it strays (times the parcel's spread)
// and its radius over the parcel's: many small ones and a few big.
vec4 blood_drop(uint seed, int k) {
	uint s = blood_hash(seed * 64u + uint(k));
	uint g = blood_hash(seed * 64u + 56u + uint(k % BLOOD_STRANDS));
	vec3 own = vec3(blood_rand(s, 1u), blood_rand(s, 2u), blood_rand(s, 3u)) - 0.5;
	vec3 strand = vec3(blood_rand(g, 1u), blood_rand(g, 2u), blood_rand(g, 3u)) - 0.5;
	float size = min(exp((blood_rand(s, 4u) + blood_rand(s, 5u) - 1.0) * 2.1), 2.4);  // bigger ones the air tears up
	return vec4(strand * 1.5 + own * 1.1 / max(size, 0.5), size);
}

// How far drag lets something get in `t` s that starts at 1 m/s.
float blood_reach(float drag, float t) {
	return (1.0 - exp(-drag * t)) / drag;
}

// And how far its drops have come apart by then: they leave as one jet.
float blood_apart(float drag, float t) {
	return blood_reach(drag, t) * mix(0.15, 1.0, smoothstep(0.0, 0.9, t));
}
