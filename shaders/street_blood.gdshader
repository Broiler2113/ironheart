shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx, skip_vertex_transform;
// People's blood on the streets (StreetRemains). A mark's instance holds no
// transform but (yaw, layer, kind, x), (width, length, born, y), (time, gone,
// 0, z). A pool or splat (kind 0) spreads over `time` s; a smear (1) and
// tyre tracks (2, which had printed `gone` m before and fade) are drawn out
// along their length instead. All go from fresh to dried as
// FluidProfile.color_at does, on the crowds' clock.
#include "res://shaders/ambient_motion.gdshaderinc"

uniform sampler2DArray marks : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 fresh : source_color;
uniform vec3 venous : source_color;
uniform vec3 dried : source_color;
uniform vec2 times = vec2(4.0, 60.0);
uniform vec2 gloss = vec2(0.12, 0.6);
uniform float flesh = 12.0;  // from this layer on it has its own colour
uniform float trail = 30.0;  // m tyres print
varying flat float layer;
varying flat float kind;
varying flat float age;
varying flat float grown;
varying flat float gone;
varying flat float len;

void vertex() {
	layer = MODEL_MATRIX[1].x;
	kind = MODEL_MATRIX[2].x;
	len = MODEL_MATRIX[1].y;
	age = ambient_now - MODEL_MATRIX[2].y;
	grown = clamp(age / MODEL_MATRIX[0].z, 0.0, 1.0);
	gone = MODEL_MATRIX[1].z;
	vec3 at = vec3(VERTEX.x * MODEL_MATRIX[0].y, 0.0, VERTEX.z * len);
	if (kind < 0.5) {
		at *= age < 0.0 ? 0.0 : mix(0.3, 1.0, sqrt(grown));
	}
	at = MODEL_MATRIX[3].xyz + ambient_turn(at, MODEL_MATRIX[0].x);
	// Seen as if it lay a little higher, moved along the line of sight: over
	// the ground without fighting it, and the long ones over the kerbs too.
	float up = kind > 0.5 ? 0.2 : 0.04;
	at = mix(at, CAMERA_POSITION_WORLD, clamp(up / max(CAMERA_POSITION_WORLD.y - at.y, 0.5), 0.0, 0.5));
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
}

void fragment() {
	vec4 t = texture(marks, vec3(UV.x, kind > 1.5 ? UV.y * len * 0.5 : UV.y, layer));
	float dry = smoothstep(times.x, times.y, age);
	vec3 c = mix(mix(fresh, venous, smoothstep(0.0, times.x, age)), dried, dry);
	ALBEDO = layer > flesh - 0.5 ? mix(c, t.rgb, smoothstep(0.02, 0.1, abs(t.r - t.b))) : c * t.rgb;
	float a = t.a * mix(1.0, 0.88, dry);
	if (kind > 0.5) {
		a = min(a * 1.6, 0.95) * step(UV.y, grown) * step(0.0, age);
	}
	if (kind > 1.5) {  // fainter with every turn of the wheel, which got it on one side
		float run = gone + UV.y * len;
		a *= clamp(1.0 - run / trail, 0.0, 1.0) * (0.65 + 0.35 * cos(run * 3.1));
	}
	ALPHA = a;
	// Pools gloss; what is only smeared on the asphalt is as rough as that.
	ROUGHNESS = kind > 0.5 ? 0.7 : mix(max(gloss.x, 0.3), gloss.y, dry);
	SPECULAR = kind > 0.5 ? 0.2 : 0.25;
}
