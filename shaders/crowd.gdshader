shader_type spatial;
render_mode skip_vertex_transform;
// Spec v2.3 4.4: the crowds and the dead, moved by the GPU from leg to leg
// (ambient_motion). The civilian's poses are baked into `poses` (a column
// per vertex, UV2.x its index; a row per pose: walk 0-3, run 4-7, down 8, falling
// 9-12, crouching, waving twice, kneeling).
// `look` is their row of `styles` plus the cycle's phase times 0.9; `shape`
// the cycle (0 walks, 1 runs, 2 is down, 3 stands; Occupants: 4 falls, going
// up at before.x m/s and turning over at before.y rad/s, 5 crouches, 6 waves,
// 7 kneels, 8 limps, 9 is a limb torn off), plus 16 times what a blast tore off
// (StreetRemains.torn: a bit for each part of the body; for a limb which it
// is). What is not there is drawn together into the joint, which closes the
// stump. The model's UV.y says what they wear there: skin, shoes, hair, top,
// trousers; UV2.y the part of the body.
#include "res://shaders/ambient_motion.gdshaderinc"
#include "res://shaders/blood_shapes.gdshaderinc"

uniform sampler2D poses : filter_nearest, repeat_disable;
uniform sampler2D styles : source_color, filter_nearest;
uniform float walk_rate = 1.0;
uniform float run_rate = 1.6;
uniform float gore = 1.0;  // how bloody the dead may be shown
uniform vec3 blood : source_color;
const float PULL = 14.0;  // Occupants.PULL
const float SKIDS = 0.15;  // s it slides on for at the speed it came down with
const float HIPS = 0.95;  // m: what they turn over about
varying flat float dead;
varying flat float style;
varying vec3 color;
varying vec3 body;
varying vec2 raw;  // the stump's flesh, and how near to it

void vertex() {
	Leg l = ambient_leg(MODEL_MATRIX, TIME);
	int col = int(UV2.x);
	float cycle = mod(l.shape, 16.0);
	int torn = int(l.shape / 16.0);
	bool down = cycle > 1.5 && cycle < 2.5;
	bool limb = cycle > 8.5;
	int own_part = int(1.0 - UV2.y);
	int joints = textureSize(poses, 0).x - 20;
	int joint = own_part > 1 && (torn >> (own_part & ~1) & 1) == 1 ? own_part & ~1 : own_part;
	bool gone = gore > 0.0 && (torn >> joint & 1) == 1;
	if (limb) {
		gone = gore <= 0.0 || !(own_part == torn || ((torn & 1) == 0 && own_part == torn + 1));
		joint = torn;
	}
	if (gone) {
		col = joints + joint;
	}
	style = floor(l.look + 0.001);
	int wears = int(dot(step(vec4(0.1875, 0.344, 0.531, 0.719), vec4(UV.y)), vec4(1.0)));
	color = texelFetch(styles, ivec2(wears, int(style)), 0).rgb;
	dead = down || torn > 0 ? gore : 0.0;
	vec3 at;
	float over = 0.0;
	float up = 0.0;
	float own = fract(l.look) / 0.9;
	if (limb) {
		at = texelFetch(poses, ivec2(col, 8), 0).xyz;
	} else if (cycle > 7.5 || (cycle > 3.5 && cycle < 4.5)) {
		bool falls = cycle < 4.5;
		float f = fract(ambient_clock(TIME) * (falls ? 1.7 : walk_rate * 0.6) + own) * 4.0;
		int start = falls ? 9 : 0;
		at = mix(texelFetch(poses, ivec2(col, start + int(f)), 0).xyz, texelFetch(poses, ivec2(col, start + (int(f) + 1) % 4), 0).xyz, fract(f));
		if (falls) {
			over = l.before.y * l.t;
			up = l.before.x * l.t - 0.5 * PULL * l.t * l.t;
			float c = cos(over);
			float s = sin(over);
			at = vec3(at.x, HIPS + c * (at.y - HIPS) - s * at.z, s * (at.y - HIPS) + c * at.z);
			NORMAL = vec3(NORMAL.x, c * NORMAL.y - s * NORMAL.z, s * NORMAL.y + c * NORMAL.z);
		} else {
			at = mix(at, texelFetch(poses, ivec2(col, 13), 0).xyz, 0.4);
		}
	} else if (cycle > 4.5) {
		int row = cycle < 5.5 ? 13 : (cycle < 6.5 ? 14 : 16);
		at = texelFetch(poses, ivec2(col, row), 0).xyz;
		if (row == 14) {
			at = mix(at, texelFetch(poses, ivec2(col, 15), 0).xyz, 0.5 + 0.5 * sin(ambient_clock(TIME) * 7.0 + own * 6.3));
		}
	} else if (cycle > 1.5) {
		at = texelFetch(poses, ivec2(col, down ? 8 : 0), 0).xyz;
	} else {
		float f = fract(ambient_clock(TIME) * (cycle > 0.5 ? run_rate : walk_rate) + fract(l.look) / 0.9) * 4.0;
		int a = int(f);
		int start = int(cycle + 0.5) * 4;
		at = mix(texelFetch(poses, ivec2(col, start + a), 0).xyz, texelFetch(poses, ivec2(col, start + (a + 1) % 4), 0).xyz, fract(f));
	}
	body = at;
	raw = vec2(float(gone), 0.0);
	if (torn > 0 && !gone && gore > 0.0) {
		int row = limb || down ? 8 : 0;
		vec3 me = texelFetch(poses, ivec2(col, row), 0).xyz;
		for (int k = 1; k < 10; k++) {
			if (limb ? k == torn : (torn >> k & 1) == 1) {
				raw.y = max(raw.y, 1.0 - distance(me, texelFetch(poses, ivec2(joints + k, row), 0).xyz) / 0.4);
			}
		}
	}
	float yaw = l.yaw + (limb ? 0.0 : l.off * (1.0 - smoothstep(0.0, 0.35, l.t)));
	vec2 go = l.vel * (down ? clamp(l.t, 0.0, FLUNG) : l.t);
	if (limb) {  // up at before.x, down after before.y s; turning over at `off` rad/s it comes to lie as the dead do, a hop further on
		float fall = l.before.y;
		float past = max(l.t - fall, 0.0);
		float on = min(l.t, fall) + SKIDS * (1.0 - exp(-past * 5.0));
		float hop = clamp(past / 0.3, 0.0, 1.0);
		up = l.t < fall ? (l.t - fall) * (l.before.x - 0.5 * PULL * (l.t + fall)) : hop * (1.0 - hop);
		go = l.vel * on;
		over = l.off * (fall + SKIDS - on);
		vec3 middle = texelFetch(poses, ivec2(joints + 10 + torn, 8), 0).xyz;
		float c = cos(over);
		float s = sin(over);
		at -= middle;
		at = vec3(at.x, middle.y + c * at.y - s * at.z, s * at.y + c * at.z);
		NORMAL = vec3(NORMAL.x, c * NORMAL.y - s * NORMAL.z, s * NORMAL.y + c * NORMAL.z);
	}
	at = l.at + ambient_turn(at, yaw) + vec3(go.x, up, go.y);
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(ambient_turn(NORMAL, yaw), 0.0)).xyz);
}

void fragment() {
	float wet = dead > 0.0 ? dead * max(blood_spatter(body.xz * 3.0 + style * 37.0, 0.9), blood_spatter(body.xz * 7.0 - style * 23.0, 0.8)) : 0.0;
	wet = max(wet, dead * smoothstep(0.35, 0.6, raw.y + 0.25 * sin(body.x * 90.0 + style) * sin(body.z * 70.0 + body.y * 80.0)));
	float flesh = smoothstep(0.02, 0.12, raw.x);
	wet = max(wet, flesh);
	ALBEDO = mix(mix(color, blood, wet), vec3(0.42, 0.34, 0.25), 0.8 * smoothstep(0.74, 0.8, raw.x));
	ROUGHNESS = mix(0.9, 0.3, wet);
}
