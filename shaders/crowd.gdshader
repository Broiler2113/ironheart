shader_type spatial;
render_mode skip_vertex_transform;
// Spec v2.3 4.4: the crowds and the dead, moved by the GPU from leg to leg
// (ambient_motion). The civilian's poses are baked into `poses` (a column
// per vertex, UV2.x its index; a row per pose: walk 0-3, run 4-7, down 8, falling
// 9-12, crouching, waving twice, kneeling).
// `look` is their row of `styles` plus the cycle's phase times 0.9; `shape`
// the cycle (0 walks, 1 runs, 2 is down, 3 stands; Occupants: 4 falls, going
// up at before.x m/s and turning over at before.y rad/s, 5 crouches, 6 waves,
// 7 kneels, 8 limps). The model's UV.y says
// which part of them it is: skin, shoes, hair, top, trousers.
#include "res://shaders/ambient_motion.gdshaderinc"
#include "res://shaders/blood_shapes.gdshaderinc"

uniform sampler2D poses : filter_nearest, repeat_disable;
uniform sampler2D styles : source_color, filter_nearest;
uniform float walk_rate = 1.0;
uniform float run_rate = 1.6;
uniform float gore = 1.0;  // how bloody the dead may be shown
uniform vec3 blood : source_color;
const float PULL = 14.0;  // Occupants.PULL
const float HIPS = 0.95;  // m: what they turn over about
varying flat float dead;
varying flat float style;
varying vec3 color;
varying vec3 body;

void vertex() {
	Leg l = ambient_leg(MODEL_MATRIX, TIME);
	int col = int(UV2.x);
	float cycle = l.shape;
	bool down = cycle > 1.5 && cycle < 2.5;
	style = floor(l.look + 0.001);
	int part = int(dot(step(vec4(0.1875, 0.344, 0.531, 0.719), vec4(UV.y)), vec4(1.0)));
	color = texelFetch(styles, ivec2(part, int(style)), 0).rgb;
	dead = down ? gore : 0.0;
	vec3 at;
	float over = 0.0;
	float up = 0.0;
	float own = fract(l.look) / 0.9;
	if (cycle > 7.5 || (cycle > 3.5 && cycle < 4.5)) {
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
	float yaw = l.yaw + l.off * (1.0 - smoothstep(0.0, 0.35, l.t));
	vec2 go = l.vel * (down ? clamp(l.t, 0.0, FLUNG) : l.t);
	at = l.at + ambient_turn(at, yaw) + vec3(go.x, up, go.y);
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(ambient_turn(NORMAL, yaw), 0.0)).xyz);
}

void fragment() {
	float wet = dead > 0.0 ? dead * max(blood_spatter(body.xz * 3.0 + style * 37.0, 0.9), blood_spatter(body.xz * 7.0 - style * 23.0, 0.8)) : 0.0;
	ALBEDO = mix(color, blood, wet);
	ROUGHNESS = mix(0.9, 0.3, wet);
}
