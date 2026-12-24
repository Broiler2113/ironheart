shader_type spatial;
// Far buildings (WorldGen "hlod" boxes, the horizon's skyline): the sides
// wear the building kit's facade as rendered from its real panel piece
// (tools/derive_city_kit.py, hlod_facades.png: one 5 x 3 m cell per kit, side
// by side; alpha 0 on the glass), a cell and a floor per UV unit; UV2.x is the
// kit, the vertex colour a quarter of its Building.tint. Windows light up as
// the near ones do.

uniform sampler2D facades : source_color, filter_linear_mipmap;
uniform float kits = 2.0;
global uniform vec2 window_light;  // as in building_facade.gdshader

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 one = vec2(1.0 / kits, 1.0);  // gradients given: fract() jumps between cells
	vec4 c = textureGrad(facades, vec2(UV2.x + fract(UV.x), fract(UV.y)) * one, dFdx(UV) * one, dFdy(UV) * one);
	float own = hash(floor(UV) + 0.5);  // no two windows the same
	ALBEDO = mix(vec3(dot(c.rgb, vec3(0.2126, 0.7152, 0.0722))), c.rgb, COLOR.a * 4.0) * COLOR.rgb * (4.0 + (own - 0.5) * (1.0 - c.a));
	float lit = step(1.0 - 0.3 * window_light.y, hash(floor(UV)));
	// A tower's rooms: dimmer than a drawn curtain, and in colder light too.
	vec3 room = UV2.x < 1.5 ? vec3(1.0, 0.57, 0.17) : mix(vec3(0.3, 0.2, 0.09), vec3(0.2, 0.22, 0.24), own);
	EMISSION = room * window_light.x * lit * (1.0 - c.a);
	ROUGHNESS = mix(0.15, 0.9, c.a);
	SPECULAR = mix(1.0, 0.5, c.a);
}
