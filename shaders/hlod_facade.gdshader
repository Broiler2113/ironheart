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
	vec4 c = texture(facades, vec2((UV2.x + fract(UV.x)) / kits, fract(UV.y)));
	ALBEDO = mix(vec3(dot(c.rgb, vec3(0.2126, 0.7152, 0.0722))), c.rgb, COLOR.a * 4.0) * COLOR.rgb * 4.0;
	float lit = step(1.0 - 0.3 * window_light.y, hash(floor(UV)));
	EMISSION = vec3(1.0, 0.57, 0.17) * window_light.x * lit * (1.0 - c.a);
	ROUGHNESS = 0.9;
}
