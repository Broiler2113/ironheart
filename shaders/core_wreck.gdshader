shader_type spatial;
// The inside of a broken piece (surface "core" of tools/fracture_bake.py):
// UV2.x says what it is made of, the slices of wreck_*.jpg: concrete, brick,
// wood, steel (torn bars). Laid on from the piece's own three sides.
#define WRECK
#include "res://shaders/wreck.gdshaderinc"
#include "res://shaders/dirt.gdshaderinc"

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float weather_wetness;

varying flat float slice;
varying vec3 at;
varying vec3 facing;
varying float dusty;
varying float soiled;

void vertex() {
	TANGENT = normalize(cross(vec3(0.0, 1.0, 0.0) + NORMAL.zxy * 0.01, NORMAL));  // it has no texture of its own to go by
	slice = floor(UV2.x + 0.5);
	at = VERTEX;
	facing = NORMAL;
	soiled = wreck_soil(VERTEX, CUSTOM0, INSTANCE_CUSTOM, COLOR);
	dusty = wreck(VERTEX, NORMAL, TANGENT, MODEL_MATRIX, CUSTOM0, CUSTOM1, INSTANCE_CUSTOM, COLOR, TIME);
	BINORMAL = cross(NORMAL, TANGENT);
}

void fragment() {
	vec3 w = abs(facing);
	vec2 uv = w.x > w.y && w.x > w.z ? at.zy : (w.y > w.z ? at.xz : at.xy);
	vec3 on = vec3(uv * (slice > 2.5 ? vec2(2.0) : vec2(0.8)), slice);
	vec3 orm = texture(orm_tex, on).rgb;
	ALBEDO = texture(albedo_tex, on).rgb * (1.0 - 0.35 * weather_wetness);
	AO = orm.r;
	ROUGHNESS = max(orm.g, 0.6) * (1.0 - 0.4 * weather_wetness);
	METALLIC = orm.b * 0.6;
	soil(ALBEDO, ROUGHNESS, METALLIC, at, facing, soiled * 0.85);
	ALBEDO = mix(ALBEDO, WRECK_DUST, dusty * (slice > 2.5 ? 0.0 : (slice > 1.5 ? 0.1 : 0.3)) * (1.0 - 0.6 * weather_wetness));
	NORMAL_MAP = texture(normal_tex, on).rgb;
	NORMAL_MAP_DEPTH = 1.4;
}
