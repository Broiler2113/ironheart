shader_type spatial;
render_mode cull_disabled, blend_premul_alpha, depth_draw_never, shadows_disabled;

// A splinter of window glass (tools/city/glass.sculta; the particles' mesh holds
// every shape, as the gibs' does). It is all but clear seen flat on, mirrors the
// sky seen from the side and flashes when it turns the sun or a lamp to the eye.

#include "tumble.gdshaderinc"

uniform float shapes = 6.0;

void vertex() {
	mat3 turn = tumble(INSTANCE_ID, INSTANCE_CUSTOM.y);
	VERTEX = floor(UV.x) == min(floor(INSTANCE_CUSTOM.z * shapes), shapes - 1.0) ? turn * VERTEX : vec3(0.0);
	NORMAL = turn * NORMAL;
}

void fragment() {
	float side = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	ALPHA = mix(0.3, 0.75, side);
	ALBEDO = vec3(0.10, 0.15, 0.15) * ALPHA;  // the green of its edge
	SPECULAR = 1.0;
	ROUGHNESS = 0.12;
}
