shader_type spatial;
render_mode cull_disabled;

#include "tumble.gdshaderinc"

// Flesh and bone torn out of a kaiju. The particles' mesh holds every shape
// there is (tools/derive_gibs.py); each particle shows the one its random
// animation offset (INSTANCE_CUSTOM.z) points at and tumbles, slower and slower
// as it ages. All of it is soaked in the blood it flies with.

uniform float shapes = 5.0;
const vec3 blood = vec3(0.03, 0.0022, 0.0028);  // as on torn_piece: how it looks where it lies thick
uniform vec3 bone : source_color = vec3(0.6, 0.52, 0.39);
uniform vec3 hide : source_color = vec3(0.16, 0.18, 0.18);
uniform sampler2D grain_h : filter_linear_mipmap, repeat_enable;
uniform sampler2D grain_n : hint_normal, filter_linear_mipmap, repeat_enable;

varying flat float matter;
varying vec3 at;

void vertex() {
	matter = fract(UV.x);
	at = VERTEX;
	float n = min(floor(INSTANCE_CUSTOM.z * shapes), shapes - 1.0);
	mat3 turn = tumble(INSTANCE_ID, INSTANCE_CUSTOM.y);
	VERTEX = floor(UV.x) == n ? turn * VERTEX : vec3(0.0);
	TANGENT = turn * normalize(cross(vec3(0.3, 0.9, 0.2), NORMAL) + vec3(0.0001));
	NORMAL = turn * NORMAL;
	BINORMAL = cross(NORMAL, TANGENT);
}

void fragment() {
	vec2 p = at.xz * 1.4 + at.yy;
	float h = smoothstep(0.35, 0.77, texture(grain_h, p).r);
	float soaked = smoothstep(-0.25, 0.1, at.x + (texture(grain_h, p * 0.15 + 0.3).r - 0.59) * 2.0);  // a broken end
	vec3 raw = matter < 0.3 ? blood * mix(0.45, 1.25, h) : (matter < 0.7 ? hide * mix(0.5, 1.2, h) : bone * mix(0.8, 1.0, h));
	ALBEDO = mix(raw, blood * mix(0.45, 0.9, h), matter < 0.3 ? 0.0 : max(soaked, 0.95) * 0.99);
	ROUGHNESS = mix(0.42, 0.24, soaked);
	SPECULAR = 0.1;  // like the blood on it: more and the sky turns it to grey bark
	NORMAL_MAP = texture(grain_n, p).rgb;
	NORMAL_MAP_DEPTH = 0.55;
	BACKLIGHT = matter < 0.3 ? blood * 0.5 : vec3(0.0);
}
