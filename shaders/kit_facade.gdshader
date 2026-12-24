shader_type spatial;
// Building kit pieces (tools/derive_city_kit.py): every opaque texture set of
// a kit is a slice of these arrays and UV2.x a face's slice, so a piece is
// one opaque surface. COLOR carries the building's paint: alpha is how much of
// the texture's own colour is left under it (Building.tint).

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec3 at = vec3(UV, floor(UV2.x));
	vec3 c = texture(albedo_tex, at).rgb;
	ALBEDO = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, COLOR.a) * COLOR.rgb;
	vec3 orm = texture(orm_tex, at).rgb;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	NORMAL_MAP = texture(normal_tex, at).rgb;
}
