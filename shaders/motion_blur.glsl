#[compute]
#version 450
// A film camera's shutter (MotionBlur): each pixel of the solid world is
// smeared along the way it moved on the screen. The cabin keeps out of it
// (Cockpit.IN_FRONT puts it into the near end of the depth), and so does what is
// drawn later: the glass with all that sticks to it, smoke and fire.

layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0) uniform sampler2D from;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(set = 0, binding = 2) uniform sampler2D velocity_tex;
layout(rgba16f, set = 0, binding = 3) uniform restrict writeonly image2D to;

layout(push_constant, std430) uniform Shot {
	mat4 before;  // clip space now to clip space a frame ago
	vec2 size;
	float open;  // the shutter's share of a frame
	float most;  // of the picture's height
	float cabin;  // nearer than this (depth) is the cabin
	float phase;
	float copy;  // the second pass only brings the picture back
	float none;
} shot;

const int TAPS = 9;

vec2 moved(vec2 uv, float d) {
	vec2 v = textureLod(velocity_tex, uv, 0.0).xy;
	if (d == 0.0 || (v.x <= -1.0 && v.y <= -1.0)) {  // stands still in the world: only the camera moved
		vec4 p = shot.before * vec4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 1.0 - 2.0 * d, 1.0);
		v = vec2(p.x, -p.y) / p.w * 0.5 + 0.5 - uv;
	}
	return v;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(px, ivec2(shot.size)))) {
		return;
	}
	vec4 here = texelFetch(from, px, 0);
	vec2 uv = (vec2(px) + 0.5) / shot.size;
	float d = texelFetch(depth_tex, px, 0).r;
	if (shot.copy > 0.5 || d > shot.cabin) {
		imageStore(to, px, here);
		return;
	}
	vec2 v = moved(uv, d);
	// What swings past in front smears over what is behind it.
	// ponytail: four looks 12 px out; a tile-max pass if an arm's edge ever shows
	vec2 out_there = 12.0 / shot.size;
	for (int i = 0; i < 4; i++) {
		vec2 at = uv + vec2((i & 1) * 2 - 1, (i & 2) - 1) * out_there;
		float o = textureLod(depth_tex, at, 0.0).r;
		if (o > d * 1.1 && o < shot.cabin) {
			vec2 w = moved(at, o);
			v = dot(w, w) > dot(v, v) ? w : v;
		}
	}
	v *= shot.open;
	float far = length(v * vec2(shot.size.x / shot.size.y, 1.0));
	v *= min(1.0, shot.most / max(far, 1e-6));
	if (far * shot.size.y < 1.0) {
		imageStore(to, px, here);
		return;
	}
	float shift = fract(52.9829189 * fract(dot(vec2(px) + shot.phase * 5.588238, vec2(0.06711056, 0.00583715))));
	vec4 sum = vec4(here.rgb, 1.0);
	for (int i = 0; i < TAPS; i++) {
		vec2 at = uv + v * ((float(i) + shift) / float(TAPS) - 0.5);
		float o = textureLod(depth_tex, at, 0.0).r;
		if (any(notEqual(at, clamp(at, 0.0, 1.0))) || o > shot.cabin) {
			continue;
		}
		// Something nearer that stands still keeps its edge.
		vec2 w = o > d * 1.1 ? moved(at, o) * shot.open : v;
		if (dot(w, w) > 0.2 * dot(v, v)) {
			sum += vec4(min(textureLod(from, at, 0.0).rgb, vec3(24.0)), 1.0);
		}
	}
	imageStore(to, px, vec4(sum.rgb / sum.a, here.a));
}
