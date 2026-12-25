shader_type spatial;
render_mode cull_disabled;

// Flesh and bone torn out of a kaiju. The particles' mesh holds every shape
// there is (tools/derive_gibs.py); each particle shows the one its random
// animation offset (INSTANCE_CUSTOM.z) points at and tumbles, slower and slower
// as it ages. All of it is soaked in the blood it flies with.

uniform float shapes = 5.0;
uniform vec3 blood : source_color;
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
	vec3 r = fract(sin(vec3(1.0, 2.0, 3.0) * (float(INSTANCE_ID) + 1.0) * vec3(12.99, 78.23, 37.72)) * 437.58);
	vec3 k = normalize(r - 0.5);
	float age = INSTANCE_CUSTOM.y;
	float a = r.x * TAU + (6.0 + 14.0 * r.y) * (1.0 - (1.0 - age) * (1.0 - age));
	float c = cos(a);
	float s = sin(a);
	mat3 turn = (1.0 - c) * outerProduct(k, k) + mat3(vec3(c, k.z * s, -k.y * s), vec3(-k.z * s, c, k.x * s), vec3(k.y * s, -k.x * s, c));
	VERTEX = floor(UV.x) == n ? turn * VERTEX : vec3(0.0);
	TANGENT = turn * normalize(cross(vec3(0.3, 0.9, 0.2), NORMAL) + vec3(0.0001));
	NORMAL = turn * NORMAL;
	BINORMAL = cross(NORMAL, TANGENT);
}

void fragment() {
	vec2 p = at.xz * 1.4 + at.yy;
	float h = smoothstep(0.35, 0.77, texture(grain_h, p).r);
	float soaked = smoothstep(-0.25, 0.1, at.x + (texture(grain_h, p * 0.15 + 0.3).r - 0.59) * 2.0);  // a broken end
	vec3 raw = matter < 0.3 ? blood * mix(0.5, 1.7, h) : (matter < 0.7 ? hide * mix(0.5, 1.2, h) : bone * mix(0.8, 1.0, h));
	ALBEDO = mix(raw, blood * mix(0.6, 1.2, h), matter < 0.3 ? 0.0 : soaked * 0.97);
	ROUGHNESS = mix(0.5, 0.28, soaked);
	SPECULAR = 0.5;
	NORMAL_MAP = texture(grain_n, p).rgb;
	NORMAL_MAP_DEPTH = 1.2;
	BACKLIGHT = matter < 0.3 ? blood * 0.5 : vec3(0.0);
}
