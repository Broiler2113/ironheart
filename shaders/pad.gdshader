shader_type spatial;
// A city block's slab (WorldGen.Pieces.pad): kerb stones, a sidewalk, and
// what fills the block. UV: m in from the nearest kerb and along it,
// COLOR.r: the filling (Ground.Layer / 255).

#include "res://shaders/ground.gdshaderinc"

varying vec2 at;
varying flat int fill;

void vertex() {
	at = VERTEX.xz;
	fill = int(COLOR.r * 255.0 + 0.5);
}

void fragment() {
	vec2 dx = dFdx(at);
	vec2 dy = dFdy(at);
	float broad = slow(at, 230.0);
	vec3 c;
	vec3 n;
	spread(fill, at, dx, dy, smoothstep(0.85, 1.15, broad), c, n);
	float stains = mottle(at / 11.0);
	c *= 0.84 + 0.32 * stains;
	n.z += 0.2 * (0.5 - stains);
	sidewalk(UV.x, UV.y, at, dx, dy, c, n);
	float wet;
	weather(at, dx, dy, broad, fill == GRASS ? 0.0 : 0.9, 1.0, TIME, c, n, wet);
	ALBEDO = c;
	vec3 up = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	bool level = up.y > 0.5;
	NORMAL = level ? normalize((VIEW_MATRIX * vec4(lay(n.xy * 0.5 + 0.5, 1.0), 0.0)).xyz) : NORMAL;
	ROUGHNESS = clamp(n.z, 0.03, 1.0);
	SPECULAR = mix(0.4, 0.65, wet);
	RADIANCE = level ? ground_mirror(SCREEN_UV, n, wet, FRAGCOORD.xy, dot(VIEW, VIEW_MATRIX[1].xyz)) : vec4(0.0);
}
