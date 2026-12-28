shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled, shadows_disabled;
// A plasma jet (tools/mech/jet.sculta): white-hot where one looks through most
// of it, blue at its rim and towards its end, with the bright knots of a flow
// that leaves its nozzle faster than sound. It streams and never stands still.

#include "res://shaders/noise.gdshaderinc"

global uniform vec2 street_light;

uniform vec2 span = vec2(0.0, 1.0);  // where along Z it leaves the nozzle, how long it is (m)
uniform vec3 rim : source_color = vec3(0.16, 0.42, 1.0);
uniform float energy = 9.0;
uniform float knots = 5.0;

varying float along;
varying float turn;
varying float open;

void vertex() {
	open = 1.0 - smoothstep(0.3, 0.8, -NORMAL.z);  // its mouth is no lid
	along = clamp((VERTEX.z - span.x) / span.y, 0.0, 1.0);
	turn = atan(NORMAL.y, NORMAL.x);
}

void fragment() {
	float through = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float stream = blotch(vec2(along * 7.0 - TIME * 26.0, cos(turn) * 1.6 + 3.0)) * 0.6 + blotch(vec2(along * 19.0 - TIME * 41.0, sin(turn) * 3.1)) * 0.4;
	float left = 1.0 - along;
	// Each knot is a diamond: long on the axis, nothing at the rim, fainter than the one before.
	float beat = abs(fract(along * (1.0 + 0.6 * along) * knots + 0.5) - 0.5) * 2.0;
	float knot = smoothstep(0.75, 0.0, beat + (1.0 - through) * 1.7) * left * left * smoothstep(0.03, 0.12, along);
	float heart = smoothstep(0.3, 0.85, through) * smoothstep(0.8, 0.1, along);
	float body = through * through * left * left * mix(0.25, 1.5, stream);
	vec3 c = rim * body * 1.2 + mix(rim, vec3(1.0), 0.6) * knot * 1.1 + vec3(1.0, 0.98, 0.95) * heart * (0.8 + 0.4 * stream) * 1.5;
	ALBEDO = c * open * smoothstep(0.0, 0.05, along) * energy * exp(VERTEX.z * street_light.y * 0.5);
}
