shader_type spatial;
// Building kit pieces (tools/derive_city_kit.py): every opaque texture set of
// a kit is a slice of these arrays and UV2.x a face's slice, so a piece is
// one opaque surface. COLOR carries the instance tint (building colour,
// damage stages).

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec3 at = vec3(UV, floor(UV2.x));
	ALBEDO = texture(albedo_tex, at).rgb * COLOR.rgb;
	vec3 orm = texture(orm_tex, at).rgb;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	NORMAL_MAP = texture(normal_tex, at).rgb;
}
