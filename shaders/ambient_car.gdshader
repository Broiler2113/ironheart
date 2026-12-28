shader_type spatial;
render_mode skip_vertex_transform;
// Spec v2.3 4.4: the ambient traffic and its wrecks, moved by the GPU from
// leg to leg (ambient_motion). `look` is its model times 8 plus its paint, plus a
// fifth for each person it has run over; `shape` how high it still is, or how
// and where it is dented (AmbientSim.dent). The mesh is only so many vertices:
// `cars` says where they are in each model, its rows made by
// AmbientLife._car_meshes.
#include "res://shaders/ambient_motion.gdshaderinc"
#include "res://shaders/blood_shapes.gdshaderinc"
#include "res://shaders/noise.gdshaderinc"

uniform sampler2D cars : filter_nearest, repeat_disable;
uniform sampler2DArray skins : source_color, filter_linear_mipmap;
uniform vec3 paints[8] : source_color;
uniform float gore = 1.0;  // how bloody they may be shown
uniform sampler2D crack_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 blood : source_color;
varying flat vec3 paint;
varying flat float hits;
varying flat float layer;
varying vec3 body;  // the model's own space
varying float bent;  // how far the metal here is out of shape
varying flat float smashed;
varying flat float roof;

const vec2 BOX = vec2(1.0, 2.3);  // half a car

float crease(vec3 p) {
	return fract(sin(dot(floor(p), vec3(12.99, 78.23, 37.72))) * 43758.55);
}

// Pressed in on the side it was hit, up to a metre, and folded up there.
vec3 dented(vec3 p, float shape, out float how) {
	float deep = (floor(shape) - 1.0) * 0.17;
	float side = fract(shape) * TAU;
	vec2 to = vec2(sin(side), -cos(side));
	vec2 face = abs(to.x) * BOX.y > abs(to.y) * BOX.x ? vec2(sign(to.x), 0.0) : vec2(0.0, sign(to.y));
	vec2 d = p.xz - to / max(abs(to.x) / BOX.x, abs(to.y) / BOX.y);
	float along = dot(d, face.yx);
	how = (1.0 - smoothstep(0.0, 0.9 + deep * 1.6, -dot(d, face))) * exp(-along * along * 0.3);
	float fold = crease(p * 3.0 + 7.0);
	p.xz -= face * how * deep * (0.7 + 0.6 * fold) - face.yx * how * deep * (crease(p * 2.3) - 0.5) * 0.5;
	p.y += how * deep * (crease(p * 2.7 + 3.0) - 0.4) * 0.6 * smoothstep(0.3, 0.8, p.y);
	return p;
}

void vertex() {
	Leg l = ambient_leg(MODEL_MATRIX, TIME);
	int look = int(l.look + 0.01);
	vec4 place = texelFetch(cars, ivec2(VERTEX_ID, look / 8 * 3), 0);
	vec4 normal = texelFetch(cars, ivec2(VERTEX_ID, look / 8 * 3 + 1), 0);
	UV = texelFetch(cars, ivec2(VERTEX_ID, look / 8 * 3 + 2), 0).xy;
	paint = mix(vec3(1.0), paints[look % 8], normal.w);
	layer = place.w;
	hits = fract(l.look + 0.01) * gore;
	roof = step(0.85, abs(normal.y));
	body = place.xyz;
	vec4 car = ambient_car(l);
	vec3 size = l.shape < 0.99 ? vec3(1.08, l.shape, 1.04) : vec3(1.0);  // crushed ones spread
	bent = l.shape < 0.99 ? 0.6 : 0.0;
	smashed = l.shape < 0.99 ? 1.0 : step(3.5, l.shape);
	vec3 at = l.shape < 2.0 ? body : dented(body, l.shape, bent);
	at = car.xyz + ambient_turn(at * size, car.w);
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(ambient_turn(normal.xyz / size, car.w), 0.0)).xyz);
}

void fragment() {
	vec3 bare = texture(skins, vec3(UV, layer)).rgb;
	vec3 c = bare * paint;
	// Over the bonnet and the front, thinning out towards the roof.
	float front = smoothstep(-0.2, -2.2, body.z) * smoothstep(1.7, 0.5, body.y);
	vec2 skin = vec2(body.x, body.y + body.z);
	float much = step(0.1, hits) * front * (0.7 + 1.5 * hits);
	float wet = max(blood_spatter(skin * 1.3, much * 0.8), max(blood_spatter(skin * 2.7 + 11.0, much), blood_spatter(skin * 7.0 + 5.0, much * 0.7)));
	// Bent metal is all facets, its paint comes off, and the glass has gone white.
	vec3 facet = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	facet *= dot(facet, VIEW) < 0.0 ? -1.0 : 1.0;
	NORMAL = normalize(mix(NORMAL, facet, min(bent * 1.6, 1.0)));
	c = mix(c, vec3(0.05, 0.048, 0.045), smoothstep(0.25, 0.9, bent * (0.5 + smoothstep(0.45, 0.6, mottle((body.xz + body.y) * 4.0)))) * 0.75);
	float glass = smoothstep(0.85, 1.05, body.y) * (1.0 - smoothstep(0.03, 0.08, max(bare.r, max(bare.g, bare.b)))) * smashed * (1.0 - roof);
	c = mix(c, vec3(0.42, 0.46, 0.47), glass * min(0.12 + texture(crack_tex, vec2((body.x + body.z) * 0.35, 1.3 - body.y * 0.7)).r, 1.0));
	ALBEDO = mix(c, blood, wet);
	ROUGHNESS = mix(0.5, 0.15, wet);
}
