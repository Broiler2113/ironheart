shader_type spatial;
// Far buildings (WorldGen "hlod" boxes): the sides wear the building kit's
// facade as rendered from its real panel piece (tools/derive_city_kit.py,
// hlod_facades.png: one 5 x 3 m cell per kit, side by side), a cell and a
// floor per UV unit; UV2.x is the kit, the vertex colour its tint.

uniform sampler2D facades : source_color, filter_linear_mipmap;
uniform float kits = 2.0;

void fragment() {
	vec2 t = vec2((UV2.x + fract(UV.x)) / kits, fract(UV.y));
	ALBEDO = texture(facades, t).rgb * COLOR.rgb;
	ROUGHNESS = 0.9;
}
