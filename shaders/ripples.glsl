#[compute]
#version 450
// One tick of the waves on the water (Ripples): two sheets of them, long ones
// that run and short ones that linger, over a square of cells that wraps
// round, so that it can move over the map without its waves moving.

layout(local_size_x = 8, local_size_y = 8) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict readonly image2D now;  // height and speed of the long ones, then of the short ones
layout(rgba32f, set = 0, binding = 1) uniform restrict writeonly image2D next;
layout(rgba16f, set = 0, binding = 2) uniform restrict image2D shown;  // slope along x and z, curvature, white water

struct Stir {
	vec2 at;
	float radius;
	float lift;
	vec2 push;
	float white;
	float none;
};
layout(std430, set = 0, binding = 3) restrict readonly buffer Stirs {
	Stir stirs[];
};
layout(push_constant, std430) uniform Tick {
	ivec2 from;  // the cell the square starts at, and where it did a tick ago
	ivec2 was;
	int count;
	float dt;
	vec2 none;
} tick;

const int SIZE = 512;
const float CELL = 0.5;  // m
const vec2 SPEED = vec2(8.0, 3.6);  // m/s
const vec2 DRAG = vec2(0.35, 0.5);
const vec2 THICK = vec2(0.15, 0.05);
const float SHORT = 0.55;  // a stir is this much narrower and
const float WEAK = 0.8;  // weaker for the short ones
const float FOAM = 2.6;  // s white water lasts
const float EDGE = 24.0;  // cells over which the waves die out at the square's rim

vec4 cell(ivec2 at) {
	return imageLoad(now, at & (SIZE - 1));
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	ivec2 in_square = (at - tick.from) & (SIZE - 1);
	ivec2 place = tick.from + in_square;  // on the map
	ivec2 before = place - tick.was;
	if (any(lessThan(before, ivec2(0))) || any(greaterThanEqual(before, ivec2(SIZE)))) {  // new to the square
		imageStore(next, at, vec4(0.0));
		imageStore(shown, at, vec4(0.0));
		return;
	}
	vec4 c = cell(at);
	vec4 w = cell(at + ivec2(-1, 0));
	vec4 e = cell(at + ivec2(1, 0));
	vec4 n = cell(at + ivec2(0, -1));
	vec4 s = cell(at + ivec2(0, 1));
	vec4 bend = (4.0 * (w + e + n + s) + cell(at + ivec2(-1, -1)) + cell(at + ivec2(1, -1)) + cell(at + ivec2(-1, 1)) + cell(at + ivec2(1, 1))
		- 20.0 * c) / (6.0 * CELL * CELL);
	vec2 push = vec2(0.0);
	float white = 0.0;
	vec2 here = (vec2(place) + 0.5) * CELL;
	for (int i = 0; i < tick.count; i++) {
		Stir k = stirs[i];
		vec2 off = here - k.at;
		float q = dot(off, off) / (k.radius * k.radius);
		if (q > 9.0) {
			continue;
		}
		float qs = q / (SHORT * SHORT);
		push.x += ((1.0 - q) * k.lift + dot(off, k.push) / k.radius) * exp(-q);
		push.y += ((1.0 - qs) * k.lift + dot(off, k.push) / (k.radius * SHORT)) * exp(-qs) * WEAK;
		white = max(white, k.white * clamp(1.4 - sqrt(q), 0.0, 1.0));
	}
	ivec2 rim = min(in_square, SIZE - 1 - in_square);
	float out_there = clamp(1.0 - float(min(rim.x, rim.y)) / EDGE, 0.0, 1.0);
	float keep = 1.0 - 0.12 * out_there * out_there;
	vec2 speed = (c.yw + tick.dt * (SPEED * SPEED * bend.xz - DRAG * c.yw + THICK * bend.yw + push)) * keep;
	vec2 high = (c.xz + tick.dt * speed) * keep;
	imageStore(next, at, vec4(high.x, speed.x, high.y, speed.y));
	vec2 slope = vec2((e - w).x + (e - w).z, (s - n).x + (s - n).z) / (2.0 * CELL);
	imageStore(shown, at, vec4(slope, bend.x + bend.z, max(imageLoad(shown, at).a * exp(-tick.dt / FOAM), white)));
}
