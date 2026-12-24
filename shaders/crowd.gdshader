shader_type spatial;
render_mode skip_vertex_transform;
// Spec v2.3 4.4: the crowds and the dead, moved by the GPU from leg to leg
// (ambient_motion). The civilian's poses are baked into `poses` (a column
// per vertex, UV2.x its index; a row per pose: walk 0-3, run 4-7, down 8).
// `look` is their row of `styles` plus the cycle's phase times 0.9; `shape`
// the cycle (0 walks, 1 runs, 2 is down, 3 stands). The model's UV.y says
// which part of them it is: skin, shoes, hair, top, trousers.
#include "res://shaders/ambient_motion.gdshaderinc"

uniform sampler2D poses : filter_nearest, repeat_disable;
uniform sampler2D styles : source_color, filter_nearest;
uniform float walk_rate = 1.0;
uniform float run_rate = 1.6;
uniform float gore = 1.0;  // how bloody the dead may be shown
uniform sampler2D blood_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 blood : source_color = vec3(0.3, 0.02, 0.02);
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
	if (cycle > 1.5) {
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
	at = l.at + ambient_turn(at, yaw) + vec3(go.x, 0.0, go.y);
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(ambient_turn(NORMAL, yaw), 0.0)).xyz);
}

void fragment() {
	float wet = dead > 0.0 ? dead * smoothstep(0.1, 0.4, texture(blood_tex, body.xz * 0.6 + style * 0.37).a) : 0.0;
	ALBEDO = mix(color, blood, wet);
	ROUGHNESS = mix(0.9, 0.3, wet);
}
