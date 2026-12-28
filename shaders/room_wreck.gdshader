shader_type spatial;
// The rooms a breach lays open and what falls out of them (tools/furnish.py,
// Wreckage): a piece's UV2 is what it is made of, a slice of rooms_*.jpg
// (grey) and a column of rooms_palette.png (its colours, a row per look: the
// piece's seed; alpha 0 glows). As room.gdshaderinc shows them behind a window.
#define WRECK
#include "res://shaders/wreck.gdshaderinc"
#include "res://shaders/dirt.gdshaderinc"

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D palette : source_color, filter_nearest, repeat_disable;
instance uniform float lit_chance : instance_index(1) = 0.0;
global uniform vec2 window_light;
global uniform float weather_wetness;

varying flat vec4 made;  // its slice, colour
varying flat float lamp;  // how it glows itself
varying flat vec3 bulb;  // the light of the room's own lamp, under its ceiling
varying vec3 at;
varying vec3 facing;
varying float dusty;
varying float soiled;
varying float shade;  // how far in, 0 to 1

void vertex() {
	float own = fract(INSTANCE_CUSTOM.z) * 8.0;  // the look, and the lamp as behind the pane (room.gdshaderinc: lamp_of)
	vec4 c = texelFetch(palette, ivec2(int(UV2.y + 0.5), int(own)), 0);
	made = vec4(floor(UV2.x + 0.5), c.rgb);
	float h = fract(own);
	bool stands = INSTANCE_CUSTOM.w > STANDS;
	// Some have a loose contact now: they stutter for a moment, then hold again.
	float fits = step(0.72, wreck_hash(floor(TIME * 0.9 + h * 31.0) + h * 57.0)) * step(fract(h * 23.0), 0.4);
	float flicker = 1.0 - fits * step(0.5, wreck_hash(floor(TIME * 13.0) + h * 90.0));
	float on = stands && h >= 1.0 - lit_chance * window_light.y ? flicker * max(window_light.x, 0.25) : 0.0;
	lamp = (1.0 - c.a) * on;
	bulb = on * mix(vec3(1.0, 0.72, 0.42), vec3(0.86, 0.93, 1.0), step(0.55, fract(h * 7.0))) * (0.25 + fract(h * 13.0) * fract(h * 13.0));
	at = VERTEX;
	facing = NORMAL;
	shade = stands ? smoothstep(-2.2, 2.3, VERTEX.z) : 0.0;
	soiled = wreck_soil(VERTEX, CUSTOM0, INSTANCE_CUSTOM, COLOR);
	dusty = wreck(VERTEX, NORMAL, TANGENT, MODEL_MATRIX, CUSTOM0, CUSTOM1, INSTANCE_CUSTOM, COLOR, TIME);
}

void fragment() {
	vec3 on = vec3(UV, made.x);
	vec3 orm = texture(orm_tex, on).rgb;
	vec3 c = min(texture(albedo_tex, on).rgb * 2.0 * made.yzw, vec3(0.9));
	ALBEDO = c * (1.0 - 0.3 * weather_wetness);
	AO = orm.r * (1.0 - 0.75 * shade);
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = orm.g;
	METALLIC = 0.0;
	soil(ALBEDO, ROUGHNESS, METALLIC, at, facing, soiled);
	ALBEDO = mix(ALBEDO, WRECK_DUST, dusty * 0.4 * (1.0 - 0.6 * weather_wetness));
	NORMAL_MAP = texture(normal_tex, on).rgb;
	vec3 to = vec3(0.0, 1.25, 0.0) - at;
	float lit = max(dot(facing, normalize(to)), 0.0) / (1.0 + 0.3 * dot(to, to)) + 0.12;
	EMISSION = ALBEDO * bulb * lit * 1.3 + made.yzw * lamp * 3.0;
}
