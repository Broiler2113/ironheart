shader_type spatial;
// Spec v2.3 4.4: a crowd drawn as one MultiMesh, moved by the GPU between
// crossings (ambient_motion). The civilian's poses are baked into `poses` (a
// column per vertex, UV2.x its index; a row per pose: walk 0-3, run 4-7,
// down 8). INSTANCE_CUSTOM.w packs the cycle (0 walk, 1 run, 2 down) times
// 10, plus the palette (0 to 2), plus the cycle's phase times 0.9.
#include "res://shaders/ambient_motion.gdshaderinc"

uniform sampler2D poses : filter_nearest;
uniform sampler2D skin0 : source_color, filter_nearest;
uniform sampler2D skin1 : source_color, filter_nearest;
uniform sampler2D skin2 : source_color, filter_nearest;
uniform float walk_rate = 1.0;
uniform float run_rate = 1.6;
varying flat float skin;

void vertex() {
	int col = int(UV2.x);
	float cycle = floor(INSTANCE_CUSTOM.w / 10.0 + 0.001);
	float rest = INSTANCE_CUSTOM.w - cycle * 10.0;
	skin = floor(rest + 0.001);
	if (cycle > 1.5) {
		VERTEX = texelFetch(poses, ivec2(col, 8), 0).xyz;
	} else {
		float rate = cycle > 0.5 ? run_rate : walk_rate;
		float f = fract(ambient_now * rate + fract(rest) / 0.9) * 4.0;
		int a = int(f);
		int start = int(cycle + 0.5) * 4;
		vec3 pa = texelFetch(poses, ivec2(col, start + a), 0).xyz;
		vec3 pb = texelFetch(poses, ivec2(col, start + (a + 1) % 4), 0).xyz;
		VERTEX = mix(pa, pb, fract(f));
	}
	VERTEX += ambient_offset(MODEL_MATRIX, INSTANCE_CUSTOM);
}

void fragment() {
	vec3 c = skin < 0.5 ? texture(skin0, UV).rgb : (skin < 1.5 ? texture(skin1, UV).rgb : texture(skin2, UV).rgb);
	ALBEDO = c;
	ROUGHNESS = 0.9;
}
