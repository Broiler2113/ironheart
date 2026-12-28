// How a parcel of blood breaks up into drops: one answer for what draws them
// in the air (blood_drops.gdshader), what paints them where they land
// (blood_field.glsl, glass_film.glsl, armor_plate) and BloodGouts, which lets
// the biggest ones run. So a mark lies where its drop was seen to come down,
// and no two are alike.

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

// What drop `own` leaves where it hits: `e` from there (m; x the way it went),
// `wide` its half width, `drawn` how many times as long it is, `fierce` how hard
// it hit, `texel` the finest thing that can be shown (m). x: how far inside its
// edge (m), y: how thick (0 to 1.5).
vec2 blood_splash(vec2 e, float wide, float drawn, float fierce, uint own, float texel) {
	float len = wide * drawn;
	float tail = clamp((drawn - 1.15) / 2.5, 0.0, 1.0);
	vec2 q = vec2(e.x / len, e.y / wide);
	q.x /= q.x > 0.0 ? 1.0 + 0.7 * tail : 1.0;  // the point is ahead, the round end behind
	q.y /= 1.0 - 0.6 * tail * smoothstep(0.0, 1.0, q.x);
	float l = length(q);
	// Rays shoot out of what comes down hard.
	float turn = atan(q.y, q.x) / 6.28318 + 0.5;
	float many = 17.0 + floor(14.0 * blood_rand(own, 1u));
	float i = floor(turn * many);
	float f = turn * many - i;
	float ray = mix(blood_rand(own, 20u + uint(i)), blood_rand(own, 20u + uint(mod(i + 1.0, many))), f * f * (3.0 - 2.0 * f));
	float spine = max(ray - 0.45, 0.0) * 1.8;  // few of them, thin
	float rim = 0.88 + 0.1 * ray + 0.07 * sin(turn * 18.85 + 6.28 * blood_rand(own, 2u)) + fierce * (1.0 - tail) * spine * spine * spine * 1.3;
	float inside = (rim - l) * wide;
	float thick = sqrt(max(1.0 - l * l / (rim * rim), 0.0));
	if (wide > 2.0 * texel) {  // and drops leap out ahead of the rays
		for (uint j = 0u; j < 5u; j++) {
			float a = 6.28318 * blood_rand(own, 40u + j);
			float out_r = 1.25 + 1.3 * blood_rand(own, 50u + j) * (0.4 + fierce);
			vec2 leap = vec2(cos(a) + 0.9 * tail, sin(a)) * out_r;
			float big = wide * (0.07 + 0.2 * blood_rand(own, 60u + j));
			float leapt = big - length((q - leap) * vec2(wide * mix(1.0, drawn, 0.5), wide));
			inside = max(inside, leapt);
			thick = max(thick, 0.7 * sqrt(clamp(leapt / big, 0.0, 1.0)));
		}
	}
	return vec2(inside, thick + 0.5 * fierce * exp(-pow((l - 0.8) * 7.0, 2.0)));
}

// Drops all over a surface, one at most in each unit of `p`: 0 none, 1 wet.
float blood_spatter(vec2 p, float share) {
	ivec2 g = ivec2(floor(p));
	uint own = blood_hash(uint(g.x + 4096) * 8192u + uint(g.y + 4096));
	float wide = 0.1 + 0.28 * blood_rand(own, 70u);
	vec2 at = vec2(blood_rand(own, 71u), blood_rand(own, 72u)) * (1.0 - 2.0 * wide) + wide;
	float inside = blood_splash(p - vec2(g) - at, wide, 1.0 + 0.6 * blood_rand(own, 73u), 0.4, own, wide).x;
	return step(blood_rand(own, 74u), share) * smoothstep(-0.02, 0.02, inside);
}
