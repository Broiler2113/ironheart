shader_type spatial;
// The broken slabs round a hole (crater.sculta): the road's own surface on
// top, the crushed stone it is laid on where it broke; in the wild, clods.

#include "res://shaders/ground.gdshaderinc"

uniform int under = 4;
uniform bool paved = false;

varying vec3 at;
varying vec3 face;
varying flat float own;

void vertex() {
	// No two rings alike: here and there the slabs have gone down the hole or flown off.
	vec2 way = normalize(VERTEX.xz + 1e-4);
	VERTEX.y -= 0.6 * smoothstep(0.42, 0.62, blotch(way * 1.6 + INSTANCE_CUSTOM.z * 7.0));
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = normalize(mat3(MODEL_MATRIX) * NORMAL);
	own = INSTANCE_CUSTOM.z;
}

void fragment() {
	vec2 dx = dFdx(at.xz);
	vec2 dy = dFdy(at.xz);
	vec2 side = vec2(at.x + at.z, at.y) * 1.7;
	float top = paved ? smoothstep(0.55, 0.75, face.y) : 0.0;
	vec3 c = slice(paved ? PAVING : under, mix(side, at.xz, smoothstep(0.4, 0.7, face.y)), dx, dy) * (paved ? 0.62 : 0.8);
	vec3 n = vec3(0.0, 0.0, 0.92);
	if (top > 0.0) {
		vec3 road = slice(YARD, at.xz + own, dx, dy);
		vec3 rn = slope(YARD, at.xz + own, dx, dy);
		c = mix(c, road * (0.8 + 0.25 * mottle(at.xz * 0.4)), top);
		n = mix(n, rn, top);
	}
	c *= 0.72 + 0.28 * smoothstep(0.0, 0.4, at.y + 0.35 * blotch(at.xz * 2.0));  // earth thrown over its foot
	float wet;
	vec3 flat_n = n;
	weather(at.xz, dx, dy, 1.1, 0.4 * face.y, clamp(face.y, 0.0, 1.0), TIME, c, flat_n, wet);
	ALBEDO = c;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (face + vec3(n.x, 0.0, n.y) * 0.7 * face.y));
	ROUGHNESS = clamp(flat_n.z, 0.1, 1.0);
	SPECULAR = 0.35;
}
