shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, fog_disabled, shadows_disabled;
// The traffic's lights after dark: a glow in each head and tail lamp, seen from
// its own side and never thinner than a pixel, and the light the head lamps
// throw on the road. A second surface of the cars' mesh (AmbientLife), moved
// with them. VERTEX.xy is a corner (-1 to 1), VERTEX.z which: 0 and 1 the head
// lamps, 2 and 3 the tail lamps, 4 the road.
#include "res://shaders/ambient_motion.gdshaderinc"

global uniform vec2 street_light;  // how dark it is (0: day), the fog's density

uniform float widths[9];  // m from the middle of each model of car to its lamps

const float FRONT = 2.25;  // m: every model is as long
const float LAMP = 0.75;  // m over the road
const float THROW = 20.0;  // m

varying flat vec3 glow;
varying flat float road;
varying vec2 at;

void vertex() {
	Leg l = ambient_leg(MODEL_MATRIX, TIME);
	vec4 car = ambient_car(l);
	int which = int(VERTEX.z + 0.5);
	float hand = which % 2 == 0 ? -1.0 : 1.0;
	bool head = which < 2;
	float strength = street_light.x * step(0.99, l.shape) * step(l.shape, 1.5) * exp(-distance(CAMERA_POSITION_WORLD, car.xyz) * street_light.y);
	vec3 p;
	road = float(which == 4);
	if (which == 4) {
		at = vec2(VERTEX.x * 5.0, (VERTEX.y * 0.5 + 0.5) * THROW);
		glow = vec3(1.0, 0.84, 0.62) * strength * 0.26;
		p = car.xyz + ambient_turn(vec3(at.x, 0.3, -FRONT - at.y), car.w);
	} else {
		at = VERTEX.xy;
		p = car.xyz + ambient_turn(vec3(hand * widths[int(l.look + 0.01) / 8], LAMP, head ? -FRONT : FRONT), car.w);
		vec3 to_eye = CAMERA_POSITION_WORLD - p;
		float far = length(to_eye);
		float facing = dot(ambient_turn(vec3(0.0, 0.0, head ? -1.0 : 1.0), car.w), to_eye / far);
		float size = max(head ? 0.55 : 0.4, 3.0 * far / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y));
		glow = (head ? vec3(1.0, 0.9, 0.74) * 5.0 : vec3(1.0, 0.06, 0.03) * 3.0) * strength * smoothstep(-0.05, 0.45, facing) * min(0.8 / size, 1.0);
		p += (INV_VIEW_MATRIX[0].xyz * at.x + INV_VIEW_MATRIX[1].xyz * at.y) * size;
		p += to_eye / far * min(0.5, far * 0.5);  // before its own lamp
	}
	bool mirrored = (CAMERA_VISIBLE_LAYERS & 16u) != 0u;  // Layers.RENDER_MIRROR: seen from under the road
	if (glow.r <= 0.002 || (mirrored && which == 4)) {
		p = CAMERA_POSITION_WORLD;  // it is off or turned away
	}
	VERTEX = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
}

void fragment() {
	float light;
	if (road > 0.5) {
		float d = at.y / THROW;
		float wide = at.x / (1.1 + 3.2 * d);
		light = exp(-wide * wide * 1.6) * smoothstep(0.0, 0.14, d) * (1.0 - d) * (1.0 - d) * smoothstep(5.0, 4.0, abs(at.x));
	} else {
		float r = min(length(at), 1.0);
		light = exp(-7.0 * r * r) * (1.0 - r);
	}
	ALBEDO = glow * light;
}
