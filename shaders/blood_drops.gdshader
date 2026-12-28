shader_type spatial;
render_mode cull_disabled, shadows_disabled, skip_vertex_transform, depth_draw_opaque, specular_schlick_ggx;
// Blood in the air (BloodGouts): an instance is a parcel, each of its quads a
// drop on the parcel's way and the neck that ties it to the next one behind
// it. The necks part as it flies: a strand near the wound, beads farther on.
// Each drop ends on the plane the parcel lands on, where blood_field.glsl
// paints it.

#include "res://shaders/blood_shapes.gdshaderinc"
#include "res://shaders/rim_light.gdshaderinc"

uniform sampler2D flights : filter_nearest, repeat_disable;  // a row per parcel: BloodGouts._row
uniform float now;
uniform vec3 blood : source_color;
uniform vec3 wind;
uniform float gravity = 24.0;
const float APART = 0.7;  // s until the necks have parted

varying flat float head;  // m: the drop's radius, and the neck's
varying flat float neck;
varying flat float len;
varying flat float odd;
varying flat float tied;  // 1: still one with the next
varying vec2 on;  // m across, and back along it from the drop's middle
varying vec3 across;
varying vec3 ahead;

vec3 way(vec4 from, vec4 speed, float t) {
	vec3 last = wind - vec3(0.0, gravity / speed.w, 0.0);
	return from.xyz + last * t + (speed.xyz - last) * blood_reach(speed.w, t);
}

void vertex() {
	vec4 from = texelFetch(flights, ivec2(0, INSTANCE_ID), 0);
	vec4 speed = texelFetch(flights, ivec2(1, INSTANCE_ID), 0);
	vec4 land = texelFetch(flights, ivec2(2, INSTANCE_ID), 0);
	vec4 what = texelFetch(flights, ivec2(3, INSTANCE_ID), 0);  // drop size, spread (m/s), seed, how long it takes to leave
	int k = VERTEX_ID / 4;
	const float ROW = float(BLOOD_DROPS / BLOOD_STRANDS);
	vec4 g = blood_drop(uint(what.z), k);
	odd = blood_rand(uint(what.z), uint(k) + 100u);
	float gap = what.w / ROW;
	float t = now - from.w - (float(k / BLOOD_STRANDS) + 0.6 * odd) * gap;
	vec3 at = way(from, speed, max(t, 0.0)) + g.xyz * what.y * blood_apart(speed.w, max(t, 0.0));
	vec4 g2 = k + BLOOD_STRANDS < BLOOD_DROPS ? blood_drop(uint(what.z), k + BLOOD_STRANDS) : g;
	float t2 = max(t - gap, 0.0);
	vec3 behind = way(from, speed, t2) + g2.xyz * what.y * blood_apart(speed.w, t2);
	bool gone = t < 0.0 || what.x <= 0.0 || (dot(land.xyz, land.xyz) > 0.5 && dot(land.xyz, at) < land.w);
	float px = distance(CAMERA_POSITION_WORLD, at) * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float apart = smoothstep(0.3, 1.0, t / APART + odd * 0.4);
	// A rope first, as thick where one stretch of it ends as where the next begins, drops later.
	float rope = 1.3 + 0.5 * blood_rand(uint(what.z), uint(k) + 200u);
	float rope2 = 1.3 + 0.5 * blood_rand(uint(what.z), uint(k + BLOOD_STRANDS) + 200u);
	float least = px * 0.7;
	head = what.x * mix(rope, g.w, smoothstep(0.05, 0.75, t));
	// Drops too fine for a pixel: fewer are drawn, as big as one, to cover as much.
	gone = gone || blood_rand(uint(what.z), uint(k) + 300u) > max(1.0 - apart, head * head / (least * least));
	head = max(head, least);
	neck = max(what.x * mix(rope2, g2.w, smoothstep(0.05, 0.75, t2)), least) * (1.0 - apart);
	// What comes by close to the eye is what the air has already torn small.
	float most = distance(CAMERA_POSITION_WORLD, at) * 0.012;
	head = min(head, most);
	neck = min(neck, most);
	tied = 1.0 - apart;
	if (k < BLOOD_STRANDS) {  // the rope's two ends run out thin
		head *= mix(1.0, 0.2, tied);
	}
	neck *= k + BLOOD_STRANDS < BLOOD_DROPS ? 1.0 : 0.1;
	// Once it is on its own it trails a point, the longer the faster.
	vec3 back = behind - at;
	float gone_by = length(back);
	float own = head * (2.0 + 0.06 * length(speed.xyz));
	float reach = mix(gone_by, min(own, max(gone_by, own * 0.6)), apart);
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 dir = gone_by > 0.001 ? back / gone_by : -normalize(speed.xyz + vec3(0.0, 0.001, 0.0));
	vec3 flat_dir = dir - eye * dot(dir, eye);
	float seen = length(flat_dir);
	ahead = seen > 0.05 ? flat_dir / seen : normalize(cross(eye, vec3(0.3, 0.9, 0.2)));
	across = cross(eye, ahead);
	len = max(reach * seen, 0.001);
	vec2 c = UV * 2.0 - 1.0;
	on = vec2(c.x * max(head, neck) * 1.3, UV.y < 0.5 ? -head * 1.05 : len + head * 0.3);
	VERTEX = gone ? vec3(0.0) : (VIEW_MATRIX * vec4(at + across * on.x + ahead * on.y, 1.0)).xyz;
	across = mat3(VIEW_MATRIX) * across;
	ahead = mat3(VIEW_MATRIX) * ahead;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float s = on.y / len;
	float wide = on.y < 0.0 ? sqrt(max(head * head - on.y * on.y, 0.0))
		: mix(head, neck, smoothstep(0.0, mix(0.85, 1.0, tied), s)) * (1.0 - smoothstep(0.8, 1.15, s) * step(neck, head * 0.02));
	float x = on.x + 0.22 * head * sin(on.y / head * 0.9 + odd * 40.0) * sin(clamp(s, 0.0, 1.0) * PI);
	if (abs(x) > wide) {
		discard;
	}
	float side = x / wide;
	float back = on.y < 0.0 ? on.y / head * (1.0 - tied) : 0.0;
	float wave = sin(on.y / head * 1.4 + odd * 50.0) * 0.12;  // smooth: its skin pulls it round
	NORMAL = normalize(across * side + ahead * (back + wave) + vec3(0.0, 0.0, sqrt(max(1.0 - side * side - back * back, 0.02))));
	ALBEDO = blood * mix(0.4, 1.0, side * side);  // the light gets through its thin edges
	BACKLIGHT = blood * 1.2;
	ROUGHNESS = 0.14;
	SPECULAR = mix(0.08, 0.2, tied);  // the sun glints on it; more and the sky turns it grey
	EMISSION = blood * street_glow((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y);
}
