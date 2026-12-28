shader_type spatial;
// Loose lumps of rubble (DebrisPool). The mesh holds several (tools/
// fracture_bake.py), UV.x says which a vertex belongs to: a piece shows the one
// its size picks, so it stays the same whether it flies or lies. UV2.x: what it
// is made of, the slices of wreck_*.jpg; UV.y: a broken face, else it wears
// what it was painted.
#include "res://shaders/dirt.gdshaderinc"

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float weather_wetness;
instance uniform vec4 tint : source_color = vec4(1.0);  // a body's; what lies has it in COLOR

const float LUMPS = 4.0;

varying flat float slice;
varying flat float bare;
varying float soiled;
varying vec3 at;
varying vec3 facing;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	if (abs(UV.x - floor(fract(dot(floor(size * 10.0 + 0.5), vec3(0.137, 0.291, 0.573))) * LUMPS)) > 0.5) {
		VERTEX = vec3(0.0);
	}
	TANGENT = normalize(cross(vec3(0.0, 1.0, 0.0) + NORMAL.zxy * 0.01, NORMAL));  // it has no texture of its own to go by
	BINORMAL = cross(NORMAL, TANGENT);
	slice = floor(UV2.x + 0.5);
	at = VERTEX * size;
	facing = NORMAL / size;
	COLOR.rgb = mix(COLOR.rgb / 12.92, pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), step(0.04045, COLOR.rgb)) * tint.rgb;
	soiled = 1.0 - smoothstep(0.6, 0.75, min(COLOR.r, min(COLOR.g, COLOR.b)));  // snow is snow all through
	bare = UV.y * soiled;
}

void fragment() {
	vec3 w = abs(facing);
	vec3 on = vec3((w.x > w.y && w.x > w.z ? at.zy : (w.y > w.z ? at.xz : at.xy)) * 0.8, slice);
	vec3 c = texture(albedo_tex, on).rgb;
	vec3 orm = texture(orm_tex, on).rgb;
	// The paint takes the grain of what it is on, concrete a little of the paint's dust.
	ALBEDO = mix(COLOR.rgb * (0.5 + 1.6 * dot(c, vec3(0.33))), slice > 0.5 ? c : c * mix(vec3(1.0), COLOR.rgb * 2.0, 0.25), bare);
	ALBEDO *= 1.0 - 0.35 * weather_wetness;
	AO = orm.r;
	ROUGHNESS = max(orm.g, 0.6) * (1.0 - 0.4 * weather_wetness);
	METALLIC = orm.b * 0.6;
	soil(ALBEDO, ROUGHNESS, METALLIC, at, facing, soiled * 0.85);
	NORMAL_MAP = texture(normal_tex, on).rgb;
	NORMAL_MAP_DEPTH = 1.4;
}
