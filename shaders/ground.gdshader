shader_type spatial;
// The ground a map stands on (Ground): one plane round the map's middle, two
// real sets on it in slow patches (the city's yards within `limit`), and the
// `street`s that lie on it (WorldGen.Pieces.street): roads of real asphalt
// with worn lane paint and a zebra where they end on another, or, in the
// wild, vehicle tracks. A street's UV: m right of its middle and along it,
// UV2: m to its two ends, COLOR: its width (m / 100), its own number and
// its direction (x and z, 0 to 1).

#include "res://shaders/ground.gdshaderinc"

uniform sampler2DArray marks : filter_linear_mipmap_anisotropic, repeat_enable;  // 0: 22 x 30 m of street, 1: the 34 m round a crossing
uniform int base = 4;
uniform int over = 2;
uniform float over_share : hint_range(0.0, 1.0) = 0.5;
uniform bool paved = false;
uniform bool street = false;
uniform float limit = 100000.0;  // the city's reach from the middle

const vec3 PAINT = vec3(0.50, 0.49, 0.46);

varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	vec2 dx = dFdx(at);
	vec2 dy = dFdy(at);
	vec2 sx = dFdx(UV);
	vec2 sy = dFdy(UV);
	float width = COLOR.r * 100.0;
	float broad = slow(at, 410.0);
	float patchy = slow(TURN * at + 71.0, 130.0);
	vec3 c;
	vec2 n;
	float sealed = 0.25;
	float thin = 1.0;
	if (street ? paved : paved && max(abs(at.x), abs(at.y)) < limit) {
		spread(YARD, at, dx, dy, smoothstep(0.9, 1.1, patchy), c, n);
		c *= mix(1.0, broad, 0.5);
		sealed = 1.0;
		thin = 0.85;
		if (street) {
			thin = 0.6;
			const vec2 LANES = vec2(22.0, 30.0);
			const float CROSSING = 34.0;
			float fit = LANES.x / width;
			float end = min(UV2.x, UV2.y);
			float worn = end < 6.0
				? textureGrad(marks, vec3(vec2(UV.x * fit, end + LANES.x * 0.5) / CROSSING + 0.5, 1.0), sx * vec2(fit, 1.0) / CROSSING, sy * vec2(fit, 1.0) / CROSSING).r
				: textureGrad(marks, vec3(vec2(UV.x * fit, UV.y) / LANES + vec2(0.5, 0.0), 0.0), sx * vec2(fit, 1.0) / LANES, sy * vec2(fit, 1.0) / LANES).r;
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
		if (street) {
			// Its ruts across the whole width, the edges broken by the ground's grain.
			float rim = width * 0.5 - abs(UV.x) + sin(UV.y * 0.23 + COLOR.g * 50.0) * 0.4;
			float driven = smoothstep(0.2, 2.2, rim - (dot(c, vec3(1.0)) - 0.3) * 1.5);
			float fit = TILE[TRACK] / width;
			vec2 w = vec2(UV.y, UV.x * fit);
			vec2 tx = vec2(sx.y, sx.x * fit);
			vec2 ty = vec2(sy.y, sy.x * fit);
			vec2 along = COLOR.ba * 2.0 - 1.0;
			vec2 tn = slope(TRACK, w, tx, ty);
			c = mix(c, c * slice(TRACK, w, tx, ty) / mean_of(TRACK) * 0.85, driven);
			n = mix(n, along * tn.x + vec2(-along.y, along.x) * tn.y, driven);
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
