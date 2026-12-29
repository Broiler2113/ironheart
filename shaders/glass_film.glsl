#[compute]
#version 450
// What sticks to the windows (GlassFilm): drops that hit them, what runs down
// and the wiper's strokes, painted into one layer a pane. A texel holds how
// much lies there (0 to 1 its edge, which cockpit_glass cuts at a half, above
// that how thick), when it came, how much the wiper smeared over it, and what
// it is (0 blood, 1 acid, 2 mud, 3 oil; + 4 for what a run left, which thins out).

#include "blood_shapes.gdshaderinc"
#include "wiper.gdshaderinc"

layout(local_size_x = 8, local_size_y = 8) in;

layout(rgba32f, set = 0, binding = 0) uniform restrict image2DArray film;
layout(set = 0, binding = 1) uniform sampler2DArray was;

struct Stamp {
	vec4 a;  // where (m from the pane's top left), what kind, what it is
	vec4 b;  // a drop: which way, how drawn out, half width; a run: to where, half width
	vec4 c;  // how hard it hit, its own number, how thick, when
};
layout(std430, set = 0, binding = 2) restrict readonly buffer Stamps {
	Stamp stamps[];
};
layout(push_constant, std430) uniform Job {
	ivec4 place;  // the tile's first texel, the layer, how many stamps
	ivec4 what;  // the first of them; 1: the blades pass instead; which arms the pane has
	vec4 texel;  // m; now; 1: with the washer on
	vec4 blade;  // from so far round to so far (wiper_polar); the pane's width over its height, its height (m)
} job;

const vec2 DRIES = vec2(18.0, 40.0);  // s after which the dry blade no longer gets it off: GlassFilm.DRIES

float ripple(float x, uint seed) {
	float i = floor(x);
	float f = x - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(blood_rand(seed, uint(int(i))), blood_rand(seed, uint(int(i) + 1)), f);
}

vec4 wipe(vec4 v, vec2 uv, float arms, int arm) {
	float aspect = job.blade.z;
	vec2 q = wiper_polar(uv, aspect, arms, arm);
	float a = q.x;
	float r = q.y;
	float from = job.blade.x;
	float to = job.blade.y;
	if (a < min(from, to) || a > max(from, to) || r > wiper_reach(aspect, arms) || r < 0.1) {
		return v;
	}
	float now = job.texel.z;
	float layer = float(job.place.z);
	// What it has pushed together on its way here, and what it still carried.
	float picked = 0.0;
	for (int i = 0; i < 8; i++) {
		vec4 w = textureLod(was, vec3(wiper_at(vec2(mix(from, a, (float(i) + 0.5) / 8.0), r), aspect, arms, arm), layer), 0.0);
		picked += smoothstep(0.4, 0.6, w.x) * (1.0 - smoothstep(DRIES.x, DRIES.y, now - w.y)) + w.z * 0.3;
	}
	float turned = abs(a - from) * wiper_most(aspect, arms);
	float carried = textureLod(was, vec3(wiper_at(vec2(from - sign(to - from) * 0.01, r), aspect, arms, arm), layer), 0.0).z;
	carried = clamp(carried * exp(-turned * 1.1) + picked / 8.0 * turned * 3.0, 0.0, 1.0);
	// The rubber is nicked: here it wipes clean, there it lets a hair through.
	float m = r * job.blade.w;
	float nicks = ripple(m * 13.0, 3u) * 0.3 + ripple(m * 90.0, 5u) * 0.35 + ripple(m * 260.0, 11u) * 0.35;
	float hair = smoothstep(0.52, 0.8, nicks);
	float old = clamp((now - v.y - DRIES.x) / (DRIES.y - DRIES.x), 0.0, 1.0);
	bool stays = v.x > 0.4 && job.texel.w < 0.5 && old > 0.25 + 0.6 * ripple(m * 40.0, 17u);
	if (stays) {
		v.x = min(v.x, 1.0);
	} else {
		v.x = 0.0;
		v.y = now;
	}
	v.z = job.texel.w > 0.5 ? 0.0 : min(carried * (0.25 + 0.75 * ripple(a * 5.0 + ripple(m * 6.0, 23u) * 4.0, 29u)) + 0.02 * hair, 0.24 + 0.6 * hair);  // much of it at once is only spread out: the next stroke gets that
	return v;
}

void main() {
	ivec2 at = job.place.xy + ivec2(gl_GlobalInvocationID.xy);
	if (job.what.y == 1) {
		vec2 uv = (vec2(at) + 0.5) / vec2(imageSize(film).xy);
		vec4 v = imageLoad(film, ivec3(at, job.place.z));
		vec4 w = v;
		for (int i = 0; i < 2; i++) {
			if (wiper_has(float(job.what.z), i)) {
				w = wipe(w, uv, float(job.what.z), i);
			}
		}
		if (w != v) {
			imageStore(film, ivec3(at, job.place.z), w);
		}
		return;
	}
	ivec3 here = ivec3(at, job.place.z);
	vec4 v = imageLoad(film, here);
	vec2 p = (vec2(at) + 0.5) * job.texel.xy;
	float fine = max(job.texel.x, job.texel.y);
	for (int i = job.what.x; i < job.what.x + job.place.w; i++) {
		Stamp s = stamps[i];
		vec2 d = p - s.a.xy;
		vec2 c;  // its edge, how thick
		float what = s.a.w;
		if (s.a.z < 0.5) {
			c = blood_splash(vec2(dot(d, s.b.xy), dot(d, vec2(-s.b.y, s.b.x))), s.b.w, s.b.z, s.c.x, uint(s.c.y), fine);
			c = vec2(clamp(0.5 + c.x / (3.0 * fine), 0.0, 1.0), c.y * s.c.z);
		} else {
			vec2 way = s.b.xy - s.a.xy;
			float l = length(d - way * clamp(dot(d, way) / max(dot(way, way), 1e-8), 0.0, 1.0)) / s.b.z;
			c = vec2(clamp(1.0 - 0.5 * l, 0.0, 1.0) * step(l, 1.6), sqrt(max(1.0 - l * l, 0.0)) * s.c.z);
			what += 4.0;
		}
		if (c.x > max(0.35, min(v.x, 1.0) - 0.5)) {
			// Where a run crosses a splat that still lies there, that stays as wide as it was.
			v.w = what > 3.5 && v.x > 0.8 && v.w < 3.5 ? what - 4.0 : what;
			v.y = s.c.w;
		}
		float high = max(v.x - 1.0, 0.0);
		float lies = max(min(v.x, 1.0), c.x);
		v.x = lies + (lies >= 1.0 ? (s.a.z < 0.5 ? min(length(vec2(high, c.y)), 4.0) : max(high, c.y)) : 0.0);
	}
	imageStore(film, here, v);
}
