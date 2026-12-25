shader_type spatial;
render_mode cull_disabled, shadows_disabled, skip_vertex_transform, depth_draw_opaque;
// A gout of blood in the air (BloodGouts): a strip bent along the way its
// blood flies, wearing one of the splat atlas's long drawn shapes, heavy end
// first. An instance's transform holds no transform but (its speed), (size,
// how long behind its head it starts and ends, s), (seed, age, 0) and where
// its head is. Never shorter than it is wide: one flying at the eye is a splat
// that grows.

#include "res://shaders/rim_light.gdshaderinc"
#include "res://shaders/blood.gdshaderinc"

uniform vec3 blood : source_color;
uniform vec3 fall;  // m/s2, the wind in it
const float WIDE = 2.4;  // the shape's cell over the size of its heavy end
const float HEART = 0.78;  // where along the cell that is
varying flat float thin;
varying flat float seed;
varying float along;  // from its head, in widths
varying vec3 across;  // the strip's axes as the camera sees them
varying vec3 ahead;

void vertex() {
	vec3 head = MODEL_MATRIX[3].xyz;
	vec3 size = MODEL_MATRIX[1].xyz;
	seed = MODEL_MATRIX[2].x;
	float age = MODEL_MATRIX[2].y;
	float t = mix(size.z, size.y, UV.y);
	vec3 at = head - MODEL_MATRIX[0].xyz * t + 0.5 * fall * t * t;
	vec3 way = MODEL_MATRIX[0].xyz - fall * t;
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 seen = way - eye * dot(way, eye);
	// Coming straight at the eye it has no way to lie: its seed picks one.
	vec3 up = normalize(seen + normalize(cross(eye, vec3(sin(seed * 40.0), cos(seed * 40.0), 0.3))) * length(way) * 0.05);
	vec3 side = cross(eye, up);
	float wide = max(size.x * WIDE, distance(CAMERA_POSITION_WORLD, at) * 0.012);  // seen from afar too
	at += up * (UV.y - HEART) * max(wide - length(seen) * (size.z - size.y), 0.0);
	along = length(way) * (t - size.y) / wide;
	wide *= 0.8 + 0.3 * sin(along * 1.3 + seed * 50.0);
	// What left the wound a moment later drifts off a little, more and more.
	float late = age - t;
	at += side * ((UV.x - 0.5) * wide + (sin(t * 37.0 + seed * 70.0) + 0.5 * sin(t * 83.0 + seed * 31.0)) * 0.6 * max(late, 0.0));
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	across = mat3(VIEW_MATRIX) * side;
	ahead = mat3(VIEW_MATRIX) * up;
	float cell = floor(seed * 3.999);
	UV = (vec2(cell, 2.0) + clamp(UV, vec2(0.01), vec2(0.99))) * 0.25;
	thin = smoothstep(0.15, 1.4, age);
}

void fragment() {
	// It thins as it flies, then parts into beads.
	float neck = sin(along * 1.9 + seed * 40.0) + sin(along * 0.83 + seed * 17.0);
	float edge = 0.5 + thin * (0.08 + 0.2 * max(neck, 0.0));
	float m = texture(splat_tex, UV).r;
	if (m < edge) {
		discard;
	}
	const float D = 0.006;
	vec2 slope = vec2(texture(splat_tex, UV + vec2(D, 0.0)).r - texture(splat_tex, UV - vec2(D, 0.0)).r,
		texture(splat_tex, UV + vec2(0.0, D)).r - texture(splat_tex, UV - vec2(0.0, D)).r);
	NORMAL = normalize(vec3(0.0, 0.0, 1.0) - (across * slope.x + ahead * slope.y) * 2.5);
	ALBEDO = blood * 0.55;  // as dark in the light as what sticks to the glass
	BACKLIGHT = blood * 0.25;
	ROUGHNESS = 0.28;
	SPECULAR = 0.18;
	EMISSION = rim_glow(NORMAL, VIEW, INV_VIEW_MATRIX) * 0.2
		+ blood * street_glow((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y);
}
