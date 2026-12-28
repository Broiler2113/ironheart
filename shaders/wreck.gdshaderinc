// Spec v2.8: broken pieces of buildings (tools/fracture_bake.py, Wreckage).
// An instance is one cell's piece in fragments, one of two things:
//   what still stands of it: the bits of INSTANCE_CUSTOM.xy say which
//   fragments, those round the wound (COLOR.xyz, in the piece's own space,
//   COLOR.a how badly) hang loose with cracks between them;
//   or fragments on their way: they left at INSTANCE_CUSTOM.w with a speed of
//   COLOR.x (across, two in one: apart()) and COLOR.y (up, m/s), from COLOR.z
//   (the same: m from the building's middle), and lie for good, flat, on the
//   ground, COLOR.a above the piece, or on the heap.
// INSTANCE_CUSTOM.z: the piece's seed, + 2 where it lies under the sky, + 4 x
// the place it has in a stretch of wall or floor that falls as one (Wreckage._let_fly).
// The flight is worked out anew in every frame from these numbers alone.
global uniform float wreck_now;  // s of play
global uniform float ambient_time;  // TIME as wreck_now was taken

uniform float bend = 0.0;  // rad/m: how far its sheets and beams may curl
instance uniform vec4 heap : instance_index(3) = vec4(1.0, 1.0, 0.0, 0.0);  // the rubble heap: its half foot (m), height, turn
instance uniform vec4 lane : instance_index(4) = vec4(0.0);  // the one beside the building: its middle and half foot (m)
instance uniform vec4 fit : instance_index(5) = vec4(1.0, 1.0, 1.0, 0.0);  // the grid's cell in kit cells; w: what stands wears no wound but the dam's streaks
instance uniform vec4 look : instance_index(6) = vec4(0.5, 0.5, 0.0, 0.0);  // Building.look, whether its contents burnt it black
instance uniform vec4 paint : instance_index(7) = vec4(1.0);  // Building.tint

const float STANDS = 1.0e8;  // an INSTANCE_CUSTOM.w beyond this: not on its way
const float PULL = 14.0;  // Wreckage.PULL
const vec3 WRECK_DUST = vec3(0.36, 0.33, 0.29);  // what settles on everything that fell
const vec2 INNER = vec2(-2.35, -1.25);  // in a piece: how deep its wall stands, how high its floor lies
const float MARGIN = 4.0;  // Building.RUBBLE_MARGIN
const float LANE_SLOPE = 0.4;  // Building.LANE_SLOPE

float wreck_hash(float p) {
	return fract(sin(p * 127.1 + 3.7) * 43758.5453);
}

vec3 wreck_turn(vec3 v, vec3 axis, float a) {
	return v * cos(a) + cross(axis, v) * sin(a) + axis * dot(axis, v) * (1.0 - cos(a));
}

// Wreckage._pair: two numbers of -1 to 1 in one.
vec2 apart(float p) {
	return vec2(floor(p / 4096.0), mod(p, 4096.0)) / 2047.5 - 1.0;
}

// How high the heap is at a place (m from the building's middle, its own axes).
float wreck_heap(vec2 at) {
	vec2 up = (heap.xy - abs(at)) / max(heap.xy - (heap.xy - MARGIN) * 0.5, vec2(0.1));
	vec2 by = (lane.zw - abs(at - lane.xy)) / max(lane.zw - (lane.zw - MARGIN) * 0.5, vec2(0.1));
	return max(clamp(min(up.x, up.y), 0.0, 1.0) * heap.z, clamp(min(by.x, by.y), 0.0, 1.0) * min(lane.z, lane.w) * LANE_SLOPE);
}

// How dirty a vertex is: all that came off, and what stands round the wound. Before wreck(), which moves it.
float wreck_soil(vec3 vertex, vec4 shard, vec4 on, vec4 go) {
	if (on.w < STANDS) {
		return 0.7 + 0.3 * wreck_hash(fract(on.z) * 71.0 + shard.x);
	}
	vec3 off = vertex * fit.xyz - go.xyz;
	// It ends before the next cell, whose wall is clean: no straight edge.
	float inside = min(2.5 - abs(vertex.x), 1.5 - abs(vertex.y));
	return fit.w > 0.5 ? 0.0 : min(go.a * 1.6, 1.0) * exp(-dot(off, off) * 0.12) * smoothstep(0.0, 0.8, inside);
}

// Moves a vertex and what goes with it to where its fragment is at `time` (TIME). Returns how settled it is (0 stands, 1 lies).
float wreck(inout vec3 vertex, inout vec3 normal, inout vec3 tangent, mat4 model, vec4 shard, vec4 rest, vec4 on, vec4 go, float time) {
	float id = shard.x;
	float bits = id < 23.5 ? on.x : on.y;
	if (mod(floor(bits / exp2(mod(id, 24.0)) + 0.001), 2.0) < 0.5) {
		vertex = vec3(0.0);  // no triangle left of it
		return 0.0;
	}
	vertex *= fit.xyz;
	vec3 mid = shard.yzw * fit.xyz;
	float seed = fract(on.z) * 71.0 + id;
	float place = floor(on.z * 0.25) - 1.0;
	bool whole = place > -0.5 && on.w < STANDS;
	if (whole) {
		vec2 off = (vec2(mod(place, 8.0), mod(floor(place / 8.0), 8.0)) - 3.0) * 2.5;
		bool slab = place > 63.5;
		mid = (slab ? vec3(off.x, INNER.y, off.y) : vec3(off.x, off.y * 0.6, INNER.x)) * fit.xyz;
		rest = slab ? vec4(0.0, 1.0, 0.0, 0.3) : vec4(0.0, 0.0, 1.0, 0.2);
		seed = fract(on.z) * 71.0;
	}
	vec3 h = vec3(wreck_hash(seed), wreck_hash(seed + 0.37), wreck_hash(seed + 0.71));
	if (on.w > STANDS) {
		if (fit.w < 0.5 && go.a > 0.0) {
			vec3 off = mid - go.xyz;
			float loose = go.a * exp(-dot(off, off) * 0.35);
			vec3 axis = normalize(h - 0.5 + vec3(0.01));
			float a = loose * 0.12 * (h.x + 0.3);
			vertex = mid + wreck_turn(vertex - mid, axis, a) + normalize(off + vec3(0.01)) * loose * 0.09 * (h.y + 0.4);
			normal = wreck_turn(normal, axis, a);
			tangent = wreck_turn(tangent, axis, a);
		}
		return 0.0;
	}
	mat3 m = mat3(model);
	vec3 from = (model * vec4(mid, 1.0)).xyz;
	vec2 across = apart(go.x) * 64.0;
	vec3 v = vec3(across.x, go.y, across.y) * (0.55 + 0.9 * h.x) + (whole ? vec3(0.0) : m * mid * 0.5) + (h - 0.5) * vec3(3.0, 2.0, 3.0);
	float half_t = rest.w * fit.x;
	// Where and when it comes down.
	float ground = model[3].y + go.a;
	float low = ground;
	float t = (v.y + sqrt(max(v.y * v.y + 2.0 * PULL * (from.y - low - half_t), 0.0))) / PULL;
	vec2 slide = v.xz * 0.16;
	vec2 away = from.xz - model[3].xz + v.xz * t + slide;
	low = ground + wreck_heap(apart(go.z) * 256.0 + vec2(away.x * cos(heap.w) - away.y * sin(heap.w), away.x * sin(heap.w) + away.y * cos(heap.w)));
	t = max((v.y + sqrt(max(v.y * v.y + 2.0 * PULL * (from.y - low - half_t), 0.0))) / PULL, 0.12);
	float now = wreck_now - clamp(ambient_time - time, 0.0, 0.1) - on.w - h.z * 0.12;
	float air = clamp(now, 0.0, t);
	float hop = clamp((now - t) / 0.5, 0.0, 1.0);
	vec3 at = from + v * air - vec3(0.0, 0.5 * PULL * air * air, 0.0);
	at.xz += slide * (1.0 - (1.0 - hop) * (1.0 - hop));
	at.y += 4.0 * hop * (1.0 - hop) * min(abs(v.y - PULL * t) * 0.035, 0.7);
	if (now >= t) {
		at.y += low + half_t - (from.y + v.y * t - 0.5 * PULL * t * t);  // it was under what it lies on
	}
	// It tumbles as it flies and comes to lie on its flat side, a little askew.
	vec3 thin = normalize(m * rest.xyz);
	thin *= thin.y < -0.02 ? -1.0 : 1.0;
	float askew = (0.12 + (heap.z > 0.3 ? 0.3 : 0.0)) * (whole ? 0.4 : 1.0);
	vec3 lie = normalize(vec3((h.x - 0.5) * askew * 2.0, 1.0, (h.y - 0.5) * askew * 2.0));
	vec3 fall_axis = cross(thin, lie);
	float fall = asin(clamp(length(fall_axis), 0.0, 1.0));
	fall_axis = normalize(fall_axis + vec3(1.0e-5, 0.0, 0.0));
	vec3 whirl = normalize(vec3(v.z, 0.0, -v.x) + (h - 0.5) * 2.0 + vec3(0.01));
	float share = air / t;
	float turns = whole ? 0.0 : floor(t * (0.25 + 0.7 * h.y) + 0.4 * h.x) * 6.2832 * share;  // what is big turns no more than it must
	float laid = fall * (0.8 * share + 0.2 * hop);
	float curl = bend * (h.x - 0.5) * (whole ? 0.6 : 2.0) * min(air * 3.0, 1.0);
	if (abs(curl) > 0.001) {
		vec3 flat_way = normalize(cross(rest.xyz, h - 0.5) + vec3(1.0e-4));
		float along = dot(vertex - mid, flat_way) * curl;
		vertex += flat_way * (sin(along) - along) / curl + rest.xyz * (1.0 - cos(along)) / curl;
		vec3 about = cross(flat_way, rest.xyz);
		normal = wreck_turn(normal, about, along);
		tangent = wreck_turn(tangent, about, along);
	}
	mat3 back = transpose(m);  // a piece is only ever turned, and a roof's end stretched by a tenth
	vec3 arm = wreck_turn(wreck_turn(m * (vertex - mid), fall_axis, laid), whirl, turns);
	vertex = back * (at + arm - model[3].xyz);
	normal = back * wreck_turn(wreck_turn(m * normal, fall_axis, laid), whirl, turns);
	tangent = back * wreck_turn(wreck_turn(m * tangent, fall_axis, laid), whirl, turns);
	return hop * (0.15 + 0.75 * h.y * h.y);  // some lie under thick dust, most show what they are
}
