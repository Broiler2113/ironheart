shader_type spatial;
render_mode skip_vertex_transform;
// Spec v2.3 4.4: the ambient traffic and its wrecks, moved by the GPU from
// leg to leg (ambient_motion). `look` is its model times 8 plus its paint, plus a
// fifth for each person it has run over; `shape` how high it still is. The
// mesh is only so many vertices: `cars` says where they are in each model, its
// rows made by AmbientLife._car_meshes.
#include "res://shaders/ambient_motion.gdshaderinc"

uniform sampler2D cars : filter_nearest, repeat_disable;
uniform sampler2DArray skins : source_color, filter_linear_mipmap;
uniform vec3 paints[8] : source_color;
uniform float gore = 1.0;  // how bloody they may be shown
uniform sampler2D blood_tex : filter_linear_mipmap, repeat_enable;  // spatter in its alpha
uniform vec3 blood : source_color = vec3(0.3, 0.02, 0.02);
varying flat vec3 paint;
varying flat float hits;
varying flat float layer;
varying vec3 body;  // the model's own space

void vertex() {
	Leg l = ambient_leg(MODEL_MATRIX, TIME);
	int look = int(l.look + 0.01);
	vec4 place = texelFetch(cars, ivec2(VERTEX_ID, look / 8 * 3), 0);
	vec4 normal = texelFetch(cars, ivec2(VERTEX_ID, look / 8 * 3 + 1), 0);
	UV = texelFetch(cars, ivec2(VERTEX_ID, look / 8 * 3 + 2), 0).xy;
	paint = mix(vec3(1.0), paints[look % 8], normal.w);
	layer = place.w;
	hits = fract(l.look + 0.01) * gore;
	body = place.xyz;
	vec4 car = ambient_car(l);
	vec3 size = l.shape < 0.99 ? vec3(1.08, l.shape, 1.04) : vec3(1.0);  // crushed ones spread
	vec3 at = car.xyz + ambient_turn(body * size, car.w);
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(ambient_turn(normal.xyz / size, car.w), 0.0)).xyz);
}

void fragment() {
	vec3 c = texture(skins, vec3(UV, layer)).rgb * paint;
	// Over the bonnet and the front, thinning out towards the roof.
	float front = smoothstep(-0.2, -2.2, body.z) * smoothstep(1.7, 0.5, body.y);
	float wet = hits * front * smoothstep(0.15, 0.5, texture(blood_tex, vec2(body.x, body.y + body.z) * 0.45).a);
	wet = clamp(wet * 1.6, 0.0, 1.0);
	ALBEDO = mix(c, blood, wet);
	ROUGHNESS = mix(0.5, 0.15, wet);
}
