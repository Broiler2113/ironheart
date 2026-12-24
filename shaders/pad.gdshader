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
	vec2 n;
	spread(fill, at, dx, dy, smoothstep(0.85, 1.15, broad), c, n);
	sidewalk(UV.x, UV.y, at, dx, dy, c, n);
	float rough;
	weather(at, dx, dy, broad, fill == GRASS ? 0.0 : 1.0, 1.0, c, n, rough);
	ALBEDO = c;
	vec3 up = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	NORMAL = up.y > 0.5 ? normalize((VIEW_MATRIX * vec4(lay(n * 0.5 + 0.5, 1.0), 0.0)).xyz) : NORMAL;
	ROUGHNESS = rough;
	SPECULAR = 0.4;
}
