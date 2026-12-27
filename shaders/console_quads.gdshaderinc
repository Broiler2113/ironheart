// The cockpit's console screens (or their frames) as the camera sees them, four
// corners each in screen UV, and its clear glass (PostFx sends them every frame).

uniform vec2 screens[32];
uniform int screen_count = 0;
uniform mat3 to_canvas; // screen UV to the glass HUD's canvas UV (homogeneous)
uniform vec4 panes[8]; // the clear glass, two boxes a pane: canvas UV corners (left, top, right, bottom)

// Inside the convex quad a, b, c, d (either winding).
bool in_quad(vec2 p, vec2 a, vec2 b, vec2 c, vec2 d) {
	vec4 s = vec4(cross(vec3(b - a, 0.0), vec3(p - a, 0.0)).z, cross(vec3(c - b, 0.0), vec3(p - b, 0.0)).z,
		cross(vec3(d - c, 0.0), vec3(p - c, 0.0)).z, cross(vec3(a - d, 0.0), vec3(p - d, 0.0)).z);
	return all(greaterThanEqual(s, vec4(0.0))) || all(lessThanEqual(s, vec4(0.0)));
}

bool on_console(vec2 p) {
	for (int i = 0; i < screen_count; i++) {
		if (in_quad(p, screens[i * 4], screens[i * 4 + 1], screens[i * 4 + 2], screens[i * 4 + 3])) {
			return true;
		}
	}
	return false;
}
