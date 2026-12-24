shader_type spatial;
// A tower's facade (tools/derive_city_kit.py TOWERS): a sheet of window bays
// with lit rooms behind the glass. A piece's UV is one cell of the sheet; each
// instance shows another one, by its seed. COLOR as in kit_facade.gdshader,
// the lights as in building_facade.gdshader.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D glow_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 cells;  // the sheet's, across and up
instance uniform float lit_chance = 0.3;
global uniform vec2 window_light;

varying flat vec2 cell;
varying flat float lit;

float hash(float p) {
	return fract(sin(p * 127.1) * 43758.5453);
}

void vertex() {
	float seed = INSTANCE_CUSTOM.r;
	cell = floor(vec2(hash(seed + 0.31), hash(seed + 0.73)) * cells) / cells;
	lit = step(1.0 - lit_chance * window_light.y, hash(seed)) * window_light.x;
}

void fragment() {
	vec2 at = UV + cell;
	vec3 c = texture(albedo_tex, at).rgb;
	ALBEDO = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, COLOR.a) * COLOR.rgb;
	vec3 orm = texture(orm_tex, at).rgb;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	SPECULAR = mix(1.0, 0.5, smoothstep(0.05, 0.25, orm.g));  // coated glass mirrors the sky
	NORMAL_MAP = texture(normal_tex, at).rgb;
	EMISSION = texture(glow_tex, at).rgb * lit;
}
