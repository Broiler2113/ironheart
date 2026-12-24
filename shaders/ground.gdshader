shader_type spatial;
// The ground a map stands on (Ground): one plane round the map's middle. Two
// real sets lie on it in slow patches; along the block grid's streets run
// roads (real asphalt with worn lane paint, zebras at the crossings, a
// sidewalk along the open blocks) or, in the wild, vehicle tracks.

#include "res://shaders/ground.gdshaderinc"

uniform sampler2DArray marks : filter_linear_mipmap_anisotropic, repeat_enable;  // 0: 22 x 30 m of street, 1: the 34 m round a crossing
uniform int base = 4;
uniform int over = 2;
uniform float over_share : hint_range(0.0, 1.0) = 0.5;
uniform bool paved = false;
uniform float pitch = 78.0;  // m from block to block
uniform float block = 56.0;
uniform float offset = 0.5;  // blocks centre on whole + offset pitches
uniform float limit = 100000.0;  // the streets' reach from the middle

const vec3 PAINT = vec3(0.50, 0.49, 0.46);

varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	vec2 dx = dFdx(at);
	vec2 dy = dFdy(at);
	float broad = slow(at, 410.0);
	float patchy = slow(TURN * at + 71.0, 130.0);
	vec2 d = at / pitch - offset;
	vec2 s = (d - floor(d) - 0.5) * pitch;  // m from the nearest street's middle, along x and z
	vec2 a = abs(s);
	bool town = max(abs(at.x), abs(at.y)) < limit;
	float half_street = (pitch - block) * 0.5;
	float rim = min(a.x, a.y) - half_street;  // m into a block
	vec3 c;
	vec2 n;
	float sealed = 0.25;
	float thin = 1.0;
	if (paved && town) {
		spread(YARD, at, dx, dy, smoothstep(0.9, 1.1, patchy), c, n);
		c *= mix(1.0, broad, 0.5);
		sealed = 1.0;
		thin = 0.85;
		if (rim > 0.0) {
			sidewalk(rim, a.x < a.y ? at.y : at.x, at, dx, dy, c, n);
		} else {
			thin = 0.6;
			bool along_z = a.x < a.y;
			vec2 across = along_z ? vec2(s.x, at.y) : vec2(s.y, at.x);
			vec2 ax = along_z ? dx : dx.yx;
			vec2 ay = along_z ? dy : dy.yx;
			float worn = max(a.x, a.y) < 17.0 ? textureGrad(marks, vec3(s / 34.0 + 0.5, 1.0), dx / 34.0, dy / 34.0).r
				: textureGrad(marks, vec3(across / vec2(22.0, 30.0) + vec2(0.5, 0.0), 0.0), ax / vec2(22.0, 30.0), ay / vec2(22.0, 30.0)).r;
			c = mix(c, PAINT * (0.7 + 2.0 * c), worn * 0.85);
		}
	} else {
		vec3 oc;
		vec2 on;
		spread(base, at, dx, dy, smoothstep(0.85, 1.15, patchy), c, n);
		spread(over, at, dx, dy, smoothstep(0.85, 1.15, broad), oc, on);
		float edge = dot(oc - c, vec3(1.2));  // the lighter one's grain breaks the border
		float share = smoothstep(0.3, 0.7, over_share + (broad - 1.0) * 1.6 + (patchy - 1.0) * 1.2 + edge * 0.6);
		c = mix(c, oc, share) * mix(1.0, broad, 0.35);
		n = mix(n, on, share);
		if (town) {
			// Tracks wander along one street in a few, the middle one first.
			vec2 m = floor(d) + offset + 0.5;
			vec2 off = s + sin(at.yx * 0.019 + m * 2.1) * 3.5 + sin(at.yx * 0.047 + m * 5.3) * 1.3;
			vec2 on_it = (1.0 - smoothstep(vec2(2.6), vec2(4.8), abs(off) + (dot(c, vec3(1.0)) - 0.3) * 1.5)) * step(fract(m * 0.618034 + vec2(0.0, 0.4)), vec2(0.22));
			bool along_z = on_it.x > on_it.y;
			float driven = max(on_it.x, on_it.y);
			vec2 w = along_z ? vec2(at.y, off.x) : vec2(at.x, off.y);
			vec2 tx = along_z ? dx.yx : dx;
			vec2 ty = along_z ? dy.yx : dy;
			vec2 tn = slope(TRACK, w, tx, ty);
			c = mix(c, c * slice(TRACK, w, tx, ty) / mean_of(TRACK) * 0.85, driven);
			n = mix(n, along_z ? tn.yx : tn, driven);
			thin = 1.0 - 0.45 * driven;
		}
	}
	float rough;
	weather(at, dx, dy, broad * 0.5 + patchy * 0.5, sealed, thin, c, n, rough);
	ALBEDO = c;
	NORMAL = normalize((VIEW_MATRIX * vec4(lay(n * 0.5 + 0.5, 1.0), 0.0)).xyz);
	ROUGHNESS = rough;
	SPECULAR = 0.4;
}
