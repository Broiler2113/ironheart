shader_type spatial;
// Spec v2.3 4.4: the ambient traffic, moved by the GPU between crossings
// (ambient_motion). Painted surfaces take the car's paint (the instance
// colour) over the props' metal plate set, projected in the car's space.
#include "res://shaders/ambient_motion.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform bool painted = true;
uniform float roughness = 0.6;
uniform float metallic = 0.25;
uniform float uv_scale = 0.35;
varying vec3 local;
varying vec3 local_n;
varying vec3 paint;

void vertex() {
	local = VERTEX;
	local_n = abs(NORMAL);
	paint = painted ? pow(COLOR.rgb, vec3(2.2)) : vec3(1.0);
	VERTEX += ambient_offset(MODEL_MATRIX, INSTANCE_CUSTOM);
}

void fragment() {
	vec3 w = local_n / max(local_n.x + local_n.y + local_n.z, 0.001);
	vec2 uv_x = local.zy * uv_scale;
	vec2 uv_y = local.xz * uv_scale;
	vec2 uv_z = local.xy * uv_scale;
	vec3 a = texture(albedo_tex, uv_x).rgb * w.x + texture(albedo_tex, uv_y).rgb * w.y + texture(albedo_tex, uv_z).rgb * w.z;
	vec3 orm = texture(orm_tex, uv_x).rgb * w.x + texture(orm_tex, uv_y).rgb * w.y + texture(orm_tex, uv_z).rgb * w.z;
	ALBEDO = a * tint * paint;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = roughness * orm.g;
	METALLIC = metallic * orm.b;
}
