// The light an outline catches (WeatherView.set_rim): the sky's and the low
// sun's, on whatever turns away from the eye, most on the side it comes from.

global uniform vec2 street_light;  // how dark it is (0: day), the fog's density
global uniform vec3 street_up;  // what the lit street throws back up (WeatherView)
global uniform vec3 rim_light;  // its colour times its energy
global uniform vec3 rim_from;  // where it comes from, in the world

vec3 rim_glow(vec3 normal, vec3 view, mat4 to_world) {
	float edge = 1.0 - clamp(dot(normal, view), 0.0, 1.0);
	float lit = clamp(dot((to_world * vec4(normal, 0.0)).xyz, rim_from) * 0.7 + 0.3, 0.0, 1.0);
	edge *= edge;
	return rim_light * edge * edge * edge * lit * 1.6;  // thin: a wide one makes jelly of them
}

// What the lit street throws back up at whatever stands in it at night:
// lamplight on the undersides, less the higher up. Times the albedo.
vec3 street_glow(vec3 world_normal, float high) {
	return street_up * (0.5 - 0.5 * world_normal.y) * exp(-high / 30.0);
}
