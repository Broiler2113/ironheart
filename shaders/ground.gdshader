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
	vec3 n;
	float high = broad * 0.5 + patchy * 0.5;
	float sealed = 0.25;
	float thin = 1.0;
	if (street ? paved : paved && max(abs(at.x), abs(at.y)) < limit) {
		spread(YARD, at, dx, dy, smoothstep(0.9, 1.1, patchy), c, n);
		c *= mix(1.0, broad, 0.5);
		sealed = 1.0;
		thin = 0.85;
		float stains = mottle(at / 13.0);
		c *= 0.86 + 0.28 * stains;
		n.z += 0.24 * (0.5 - stains);
		if (street) {
			thin = 0.6;
			const vec2 LANES = vec2(22.0, 30.0);
			const float CROSSING = 34.0;
			const float LANE = 4.5;
			float fit = LANES.x / width;
			float end = min(UV2.x, UV2.y);
			float u = UV.x * fit;
			// Wheels polish two tracks a lane, engines drip between them; dug-up
			// squares are filled with darker, smoother asphalt.
			float lane = abs(mod(u, LANE) - LANE * 0.5);
			float used = smoothstep(9.6, 8.6, abs(u)) * smoothstep(4.0, 10.0, end);
			float track = smoothstep(0.65, 0.15, abs(lane - 0.95)) * used;
			float oil = smoothstep(0.55, 0.1, lane) * smoothstep(0.5, 0.85, blotch(vec2(u, UV.y * 0.31))) * used;
			c *= 1.0 + 0.10 * track - 0.42 * oil;
			n.z -= 0.16 * track + 0.22 * oil;
			vec2 dug = vec2(u / LANE, UV.y / 13.0 + COLOR.g * 97.0);
			vec2 hole = floor(dug);
			float pick = grit(hole + 3.7);
			if (pick < 0.14) {
				vec2 room = vec2(0.12 + 1.6 * pick, 0.08 + 0.3 * grit(hole + 8.1));
				vec2 edge = min(dug - hole, 1.0 - dug + hole) - room;
				float filled = smoothstep(0.0, 0.02, edge.x) * smoothstep(0.0, 0.007, edge.y);
				c *= 1.0 - filled * (0.16 + 1.6 * pick);
				n = mix(n, vec3(n.xy * 0.6, n.z - 0.12), filled);
			}
			high -= 0.05 * track + 0.14 * smoothstep(2.2, 0.4, width * 0.5 - abs(UV.x));  // the ruts and the gutter fill first
			float worn = end < 6.0
				? textureGrad(marks, vec3(vec2(UV.x * fit, end + LANES.x * 0.5) / CROSSING + 0.5, 1.0), sx * vec2(fit, 1.0) / CROSSING, sy * vec2(fit, 1.0) / CROSSING).r
				: textureGrad(marks, vec3(vec2(UV.x * fit, UV.y) / LANES + vec2(0.5, 0.0), 0.0), sx * vec2(fit, 1.0) / LANES, sy * vec2(fit, 1.0) / LANES).r;
			c = mix(c, PAINT * (0.7 + 2.0 * c), worn * 0.85);
			n.z -= 0.2 * worn;
		}
	} else {
		// Each set is read only where it can show: its grain moves the border by up to 0.45.
		float lean = over_share + (broad - 1.0) * 1.6 + (patchy - 1.0) * 1.2;
		vec3 oc = vec3(0.0);
		vec3 on = vec3(0.0);
		c = vec3(0.0);
		n = vec3(0.0);
		if (lean < 1.15) {
			spread(base, at, dx, dy, smoothstep(0.85, 1.15, patchy), c, n);
		}
		if (lean > -0.15) {
			spread(over, at, dx, dy, smoothstep(0.85, 1.15, broad), oc, on);
		}
		float edge = clamp(dot(oc - c, vec3(1.2)) * 0.6, -0.45, 0.45);  // the lighter one's grain breaks the border
		float share = lean >= 1.15 ? 1.0 : (lean <= -0.15 ? 0.0 : smoothstep(0.3, 0.7, lean + edge));
		float damp = mottle(at / 37.0);
		c = mix(c, oc, share) * mix(1.0, broad, 0.35) * (0.8 + 0.4 * damp);
		n = mix(n, on, share);
		n.z -= 0.25 * smoothstep(0.55, 0.2, damp);  // darker where it stays damp, and smoother
		if (street) {
			// Its ruts across the whole width, the edges broken by the ground's grain.
			float rim = width * 0.5 - abs(UV.x) + sin(UV.y * 0.23 + COLOR.g * 50.0) * 0.4;
			float driven = smoothstep(0.2, 2.2, rim - (dot(c, vec3(1.0)) - 0.3) * 1.5);
			float fit = TILE[TRACK] / width;
			vec2 w = vec2(UV.y, UV.x * fit);
			vec2 tx = vec2(sx.y, sx.x * fit);
			vec2 ty = vec2(sy.y, sy.x * fit);
			vec2 along = COLOR.ba * 2.0 - 1.0;
			vec3 tn = slope(TRACK, w, tx, ty);
			c = mix(c, c * slice(TRACK, w, tx, ty) / mean_of(TRACK) * 0.85, driven);
			n = mix(n, vec3(along * tn.x + vec2(-along.y, along.x) * tn.y, tn.z * 0.9), driven);
			thin = 1.0 - 0.45 * driven;
		}
	}
	float wet;
	weather(at, dx, dy, high, sealed, thin, TIME, c, n, wet);
	ALBEDO = c;
	NORMAL = normalize((VIEW_MATRIX * vec4(lay(n.xy * 0.5 + 0.5, 1.0), 0.0)).xyz);
	ROUGHNESS = clamp(n.z, 0.03, 1.0);
	SPECULAR = mix(0.4, 0.65, wet);
	RADIANCE = ground_mirror(SCREEN_UV, n, wet, FRAGCOORD.xy, dot(VIEW, VIEW_MATRIX[1].xyz));
}
