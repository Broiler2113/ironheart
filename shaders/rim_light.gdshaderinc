// The light an outline catches (WeatherView.set_rim): the sky's and the low
// sun's, on whatever turns away from the eye, most on the side it comes from.

global uniform vec3 rim_light;  // its colour times its energy
global uniform vec3 rim_from;  // where it comes from, in the world

vec3 rim_glow(vec3 normal, vec3 view, mat4 to_world) {
	float edge = 1.0 - clamp(dot(normal, view), 0.0, 1.0);
	float lit = dot((to_world * vec4(normal, 0.0)).xyz, rim_from) * 0.5 + 0.5;
	return rim_light * edge * edge * edge * (0.2 + 0.8 * lit * lit);
}
