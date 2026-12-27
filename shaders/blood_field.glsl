#[compute]
#version 450
// Paints blood into one tile of the BloodField's atlas: 8 m of the world as
// one of its five faces sees it. Every shape is worked out from how the blood
// came: how fast, how flat, how big its drops, how much of it is left to run.
// A texel holds how much lies there (0 to 1 its edge, which the overlay cuts
// at a half, above that how thick), when it came, how far along the face's
// axis, and how far from there it still counts as the same surface.

#include "blood_shapes.gdshaderinc"

layout(local_size_x = 8, local_size_y = 8) in;

layout(rgba16f, set = 0, binding = 0) uniform restrict image2D atlas;

struct Mark {  // BloodField.mark
	vec4 at;  // map, its kind
	vec4 up;  // the surface's normal, how far off it still counts
	vec4 way;  // along the surface the way it went, 1 over the sine of the angle it came in at
	vec4 a;  // drop size, spread, seed, born
	vec4 b;  // a splat: how fierce, how wet, its drops; the rest: length or radius, wet, done or gone
};
layout(std430, set = 0, binding = 1) restrict readonly buffer Marks {
	Mark marks[];
};
layout(push_constant, std430) uniform Job {
	ivec2 place;  // the tile's first texel
	int first;
	int count;
	vec4 corner;  // map position of that texel's middle, m a texel
	vec4 right;
	vec4 down;
	vec4 axis;  // w 1: a new tile
} job;

const int SPLAT = 0;
const int RUN = 1;
const int POOL = 2;
const int SMEAR = 3;
const float TRAIL = 30.0;  // m tyres print: AmbientSim.TRAIL

float edge(float inside) {  // m within the shape -> 0 to 1 over three texels
	return clamp(0.5 + inside / (3.0 * job.corner.w), 0.0, 1.0);
}

float ripple(float x, uint seed) {
	float i = floor(x);
	float f = x - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(blood_rand(seed, uint(int(i) + 4096)), blood_rand(seed, uint(int(i) + 4097)), f);
}

float ripple(vec2 p, uint seed) {
	float i = floor(p.y);
	float f = p.y - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(ripple(p.x, seed + uint(int(i) + 512) * 7919u), ripple(p.x, seed + uint(int(i) + 513) * 7919u), f);
}

// x: its edge, y: how thick.
vec2 splat(Mark m, vec3 r) {
	vec3 side = cross(m.up.xyz, m.way.xyz);
	vec2 d = vec2(dot(r, m.way.xyz), dot(r, side));
	float slant = m.way.w;
	float size = m.a.x;
	float spread = m.a.y;
	uint seed = uint(m.a.z);
	float fierce = m.b.x;
	float down = 1.0 / slant;
	vec3 flight = m.way.xyz * sqrt(max(1.0 - down * down, 0.0)) - m.up.xyz * down;
	float far = length(vec2(d.x * down, d.y));
	if (far > spread * 2.2 + size * 16.0) {
		return vec2(0.0);
	}
	float drawn = min(slant, 6.0);
	float tail = clamp((drawn - 1.15) / 2.5, 0.0, 1.0);
	vec2 sum = vec2(0.0);
	for (int k = 0; k < int(m.b.z); k++) {
		vec4 g = blood_drop(seed, k);
		vec3 o = g.xyz * spread;
		o -= flight * (dot(o, m.up.xyz) / dot(flight, m.up.xyz));
		vec2 e = d - vec2(dot(o, m.way.xyz), dot(o, side));
		// It flattens as it hits, the faster the wider, and flat ones are drawn out.
		float wide = size * g.w * (1.3 + 0.9 * fierce) * pow(drawn, -0.25);
		float len = wide * drawn;
		if (abs(e.x) > len * 3.0 + 1.0 || abs(e.y) > wide * 3.0 + 1.0) {
			continue;
		}
		vec2 q = vec2(e.x / len, e.y / wide);
		q.x /= q.x > 0.0 ? 1.0 + 0.7 * tail : 1.0;  // the point is ahead, the round end behind
		q.y /= 1.0 - 0.6 * tail * smoothstep(0.0, 1.0, q.x);
		float l = length(q);
		uint own = blood_hash(seed * 64u + uint(k) + 7u);
		// Rays shoot out of what comes down hard.
		float turn = atan(q.y, q.x) / 6.28318 + 0.5;
		float many = 9.0 + floor(8.0 * blood_rand(own, 1u));
		float i = floor(turn * many);
		float f = turn * many - i;
		float ray = mix(blood_rand(own, 20u + uint(i)), blood_rand(own, 20u + uint(mod(i + 1.0, many))), f * f * (3.0 - 2.0 * f));
		float rim = 0.86 + 0.16 * ray + fierce * (1.0 - tail) * ray * ray * ray * 1.1;
		float inside = (rim - l) * wide;
		if (wide > 2.0 * job.corner.w) {  // and drops leap out ahead of the rays
			for (uint j = 0u; j < 5u; j++) {
				float a = 6.28318 * blood_rand(own, 40u + j);
				float out_r = 1.25 + 1.3 * blood_rand(own, 50u + j) * (0.4 + fierce);
				vec2 leap = vec2(cos(a) + 0.9 * tail, sin(a)) * out_r;
				inside = max(inside, wide * (0.07 + 0.2 * blood_rand(own, 60u + j)) - length((q - leap) * vec2(wide * mix(1.0, drawn, 0.5), wide)));
			}
		}
		float high = m.b.y * (sqrt(max(1.0 - l * l, 0.0)) + 0.5 * fierce * exp(-pow((l - 0.8) * 7.0, 2.0)));
		sum = vec2(max(sum.x, edge(inside)), sum.y + high * min(wide * 2.0, 1.0));
	}
	// The finest of it lies as a dusting, which the overlay breaks up into specks.
	float dust = far / (spread * 0.8 + size * 4.0);
	sum.x = max(sum.x, (0.26 + 0.12 * fierce) * exp(-dust * dust));
	return sum;
}

vec2 run(Mark m, vec3 r) {
	float s = dot(r, m.way.xyz);
	float x = dot(r, cross(m.up.xyz, m.way.xyz));
	uint seed = uint(m.a.z);
	float w = m.a.x;
	float len = m.b.x;
	if (s < -2.0 * w - 1.0 || s > len + 3.0 * w + 1.0 || abs(x) > w * 6.0 + 1.0) {
		return vec2(0.0);
	}
	x -= smoothstep(0.0, 1.5, s) * ((ripple(s * 0.45, seed) - 0.5) * w * 4.0 + (ripple(s * 1.4, seed + 9u) - 0.5) * w * 1.6);
	float stem = w * (0.45 + 0.55 * ripple(s * 0.8, seed + 3u)) * mix(1.0, 0.7, clamp(s / max(len, 0.1), 0.0, 1.0));
	stem = max(stem, 0.75 * job.corner.w);  // finer than this the tile cannot hold: it would come out in dots
	float inside = min(stem - abs(x), min(s + w, len - s));
	float high = m.b.y * 0.5 * smoothstep(0.0, w, inside);
	if (m.b.z > 0.5) {  // where it came to rest it hangs in a drop
		float l = length(vec2(x, (s - len) * 0.7)) / (w * 1.35);
		inside = max(inside, (1.0 - l) * w * 1.35);
		high = max(high, m.b.y * sqrt(max(1.0 - l * l, 0.0)));
	}
	return vec2(edge(inside), high);
}

vec2 pool(Mark m, vec3 r) {
	vec3 side = cross(m.up.xyz, m.way.xyz);
	vec2 d = vec2(dot(r, m.way.xyz), dot(r, side));
	uint seed = uint(m.a.z);
	float wide = m.b.x;
	float l = length(d);
	if (l > wide * 1.6 + 1.0) {
		return vec2(0.0);
	}
	// It creeps ahead where the ground lets it.
	float lobes = ripple(d * 0.6 + 40.0, seed) * 0.6 + ripple(d * 1.7 + 40.0, seed + 5u) * 0.4 - 0.5;
	float inside = wide * (1.0 + 0.75 * lobes * smoothstep(0.0, 0.6, l / wide)) - l;
	return vec2(edge(inside), m.b.y * smoothstep(0.0, 0.35 + 0.08 * wide, inside));
}

vec2 smear(Mark m, vec3 r) {
	float s = dot(r, m.way.xyz);
	float x = dot(r, cross(m.up.xyz, m.way.xyz));
	uint seed = uint(m.a.z);
	float w = m.a.x;
	float len = m.b.x;
	if (s < -1.0 || s > len + 1.0 || abs(x) > w + 1.0) {
		return vec2(0.0);
	}
	float tip = min(min(s, len - s) * 0.8, 0.4) + 0.4;
	if (m.b.z >= 0.0) {  // tyre tracks, fainter with every turn of the wheel
		float gone = m.b.z + s;
		float track = 0.13 - abs(abs(x) - 0.78);
		return vec2(min(edge(track), 1.0) * clamp(1.0 - gone / TRAIL, 0.0, 1.0) * (0.72 + 0.28 * cos(gone * 3.1)) * tip, 0.0);
	}
	// A body dragged: hairs of blood that give out one after another.
	float hair = ripple(vec2(x / w * 7.0 + 40.0, s * 0.35 + 9.0), seed) * 0.6 + ripple(vec2(x / w * 19.0 + 90.0, s * 0.8 + 9.0), seed + 5u) * 0.4;
	float v = clamp(1.25 - 0.85 * s / len - 0.9 * (1.0 - hair), 0.0, 1.0) * edge(w - abs(x)) * tip * 1.3;
	return vec2(min(v, 1.0), m.b.y * 0.3 * max(v - 0.5, 0.0));
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	vec4 v = job.axis.w > 0.5 ? vec4(0.0) : imageLoad(atlas, job.place + at);
	vec3 p = job.corner.xyz + job.right.xyz * float(at.x) + job.down.xyz * float(at.y);
	for (int i = job.first; i < job.first + job.count; i++) {
		Mark m = marks[i];
		float off = dot(m.up.xyz, m.at.xyz - p) / dot(m.up.xyz, job.axis.xyz);
		vec3 r = p + job.axis.xyz * off - m.at.xyz;
		int kind = int(m.at.w);
		vec2 c = kind == SPLAT ? splat(m, r) : (kind == RUN ? run(m, r) : (kind == POOL ? pool(m, r) : smear(m, r)));
		if (v.x < 0.02 || c.x > max(0.4, min(v.x, 1.0) - 0.5)) {
			v.yzw = vec3(m.a.w, off, m.up.w);
		}
		// What spreads is painted again and again: it never adds up with itself.
		float high = max(v.x - 1.0, 0.0);
		high = kind == SPLAT ? min(high + c.y, 4.0) : max(high, c.y);
		float lies = max(min(v.x, 1.0), c.x);
		v.x = lies + (lies >= 1.0 ? high : 0.0);
	}
	imageStore(atlas, job.place + at, v);
}
