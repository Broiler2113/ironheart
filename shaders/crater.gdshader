shader_type spatial;
// The hole a shell or a stomp leaves (CraterField): a flat square on the
// ground, in which every pixel follows its line of sight down into a bowl. In
// the city the road breaks off in a ragged lip with earth below it, elsewhere
// it is earth all through. INSTANCE_CUSTOM: its radius and depth (m), a
// number of its own, how burnt it is.

#include "res://shaders/ground.gdshaderinc"

uniform int under = 4;  // Ground.Layer below the road
uniform bool paved = false;

const int STEPS = 14;

varying vec3 at;
varying flat vec3 mid;
varying flat vec4 hole;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mid = MODEL_MATRIX[3].xyz;
	hole = INSTANCE_CUSTOM;
}

// How deep it lies at `q` (m from its middle), below 0; 0: the ground is whole.
float bed(vec2 q, float lip) {
	float edge = hole.x * (0.99 - 0.13 * blotch(q / hole.x * 2.3 + hole.z) - 0.07 * blotch(q * 1.1 + hole.z));
	float into = 1.0 - length(q) / edge;
	if (into <= 0.0) {
		return 0.0;
	}
	float up = 1.0 - into;
	float lumps = (blotch(q * 0.9 + hole.z) - 0.5) * 0.5 + (blotch(q * 2.7 - hole.z) - 0.5) * 0.18;
	return min(-lip - (hole.y - lip) * (1.0 - up * up) + lumps * smoothstep(0.0, 0.3, into) * min(hole.y, 1.5) * 0.5, -0.01);
}

void fragment() {
	float lip = paved ? min(0.42, hole.y * 0.3) : 0.0;
	vec2 q = at.xz - mid.xz;
	if (bed(q, lip) >= 0.0) {
		discard;
	}
	vec3 ray = mat3(INV_VIEW_MATRIX) * -VIEW;
	vec2 run = ray.xz / max(-ray.y, 0.05);  // m across for each m down
	float deepest = hole.y * 1.25;
	float above = 0.0;
	float s = deepest;
	for (int i = 1; i <= STEPS; i++) {
		s = deepest * float(i) / float(STEPS);
		if (-s <= bed(q + run * s, lip)) {
			break;
		}
		above = s;
	}
	for (int i = 0; i < 5; i++) {
		float m = (above + s) * 0.5;
		if (-m <= bed(q + run * m, lip)) {
			s = m;
		} else {
			above = m;
		}
	}
	vec2 p = q + run * s;
	vec2 dx = dFdx(at.xz);
	vec2 dy = dFdy(at.xz);
	float e = max(0.12, (length(dx) + length(dy)) * 0.7);
	vec2 rise = vec2(bed(p + vec2(e, 0.0), lip) - bed(p - vec2(e, 0.0), lip), bed(p + vec2(0.0, e), lip) - bed(p - vec2(0.0, e), lip)) / (2.0 * e);
	vec2 map = at.xz + p - q;
	float down = s / hole.y;
	vec3 c = slice(under, map + vec2(s), dx, dy);
	if (paved) {
		c = mix(vec3(dot(c, vec3(0.33))), c, 0.6) * vec3(0.66, 0.58, 0.5) * (0.7 + 0.6 * mottle(map * 0.7));  // mud and crushed stone, never two holes the same
	}
	c *= mix(0.85, 0.42, clamp(down, 0.0, 1.0));
	vec3 n = slope(under, map + vec2(s), dx, dy);
	float crust = paved ? smoothstep(lip * 1.1, lip * 0.85, s + 0.05 * blotch(map * 3.0)) : 0.0;  // what the road is laid on, cut through
	vec3 cut = slice(PAVING, vec2(p.x + p.y, s) * 1.7, dx, dy) * mix(0.35, 0.8, smoothstep(0.25, 0.4, s / max(lip, 0.01)));
	c = mix(c, cut, crust);
	c *= mix(1.0, 0.3, hole.w * smoothstep(1.1, 0.35, length(p) / hole.x));
	n.xy = n.xy * 1.2 - rise;
	float wet;
	weather(map, dx, dy, 1.12 - 0.62 * down, 0.9, 1.0, TIME, c, n, wet);
	ALBEDO = c;
	AO = 1.0 - 0.65 * clamp(down, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.45;
	NORMAL = normalize(mat3(VIEW_MATRIX) * vec3(n.x, 1.0, n.y));
	ROUGHNESS = clamp(n.z, 0.05, 1.0);
	SPECULAR = mix(0.3, 0.6, wet);
}
