// A tower's facade (tools/derive_city_kit.py TOWERS): a sheet of window bays
// whose glass shows the rooms behind (room.gdshaderinc). A piece's UV is one
// cell of the sheet; each instance shows another one, by its seed. COLOR as in
// kit_facade.gdshader, the lights as in building_facade.gdshader.

#include "res://shaders/dirt.gdshaderinc"
#ifndef WRECK
global uniform float ambient_time;
instance uniform float fell_at : instance_index(2) = 1.0e9;  // when it came loose (GameState.shader_time)
#define CLOCK
#include "res://shaders/room.gdshaderinc"
#endif

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 cells;  // the sheet's, across and up
instance uniform float lit_chance : instance_index(1) = 0.3;
global uniform vec2 window_light;
global uniform float weather_wetness;

varying flat vec2 cell;
varying flat float lit;
varying flat float broken;
varying vec2 wall;  // m along it and up
varying flat float back;  // its inside: glass, but no room
#ifdef WRECK
varying float dusty;
varying float soiled;
varying vec3 own;  // the piece's own space
varying vec3 own_facing;
#endif

float hash(float p) {
	return fract(sin(p * 127.1) * 43758.5453);
}

void vertex() {
#ifdef WRECK
	float seed = fract(INSTANCE_CUSTOM.z);
	broken = 1.0;
#else
	float seed = fract(INSTANCE_CUSTOM.r);
	broken = step(1.0, INSTANCE_CUSTOM.r);  // Building._shatter
#endif
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 out_of = normalize(mat3(MODEL_MATRIX) * NORMAL);
#ifndef WRECK
	LOOK_IN(seed);
#endif
	wall = vec2(dot(at.xz, vec2(-out_of.z, out_of.x)), at.y);
	// No two bays hang quite true: each mirrors its own piece of the sky.
	NORMAL = normalize(NORMAL + (vec3(hash(seed + 0.17), hash(seed + 0.57), hash(seed + 0.91)) - 0.5) * 0.05);
	cell = floor(vec2(hash(seed + 0.31), hash(seed + 0.73)) * cells) / cells;
	back = step(dot(NORMAL.xz, VERTEX.xz), 0.0);
#ifndef WRECK
	lit = step(1.0 - lit_chance * window_light.y, lamp_of(seed)) * max(window_light.x, 0.2) * (1.0 - back);
#else
	lit = 0.0;
	soiled = wreck_soil(VERTEX, CUSTOM0, INSTANCE_CUSTOM, COLOR);
	own = VERTEX;
	own_facing = NORMAL;
	dusty = wreck(VERTEX, NORMAL, TANGENT, MODEL_MATRIX, CUSTOM0, CUSTOM1, INSTANCE_CUSTOM, COLOR, TIME);
	COLOR = paint;
#endif
}

void fragment() {
	vec2 at = UV + cell;
	vec3 c = texture(albedo_tex, at).rgb;
	ALBEDO = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, COLOR.a) * COLOR.rgb;
	vec3 orm = texture(orm_tex, at).rgb;
	float grime = mottle(wall * vec2(0.7, 0.06));
	ALBEDO *= (0.76 + 0.44 * grime) * (1.0 - 0.2 * weather_wetness);
	orm.g = clamp(orm.g + smoothstep(0.55, 0.85, grime) * 0.12, 0.03, 1.0) * (1.0 - 0.3 * weather_wetness);
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	SPECULAR = mix(1.0, 0.5, smoothstep(0.05, 0.25, orm.g));  // coated glass mirrors the sky
	NORMAL_MAP = texture(normal_tex, at).rgb;
	float glass = 1.0 - smoothstep(0.2, 0.3, texture(orm_tex, at).g);  // not its frame
	vec2 left = broken > 0.0 ? shattered(wall * 1.4) : vec2(1.0, 0.0);
#ifdef WRECK
	if ((1.0 - left.x) * glass > 0.5) {
		discard;
	}
	ALBEDO += left.y * glass * 0.2;
#else
	if (glass > 0.01) {
		vec3 there;
		vec3 glow;
		light_room(back > 0.5 ? vec4(0.05, 0.05, 0.055, 0.0) : room(length(VERTEX)), lit, there, glow);
		glow *= 0.85;
		ALBEDO = mix(ALBEDO, there * 0.8 + left.y * left.x * 0.2, glass);
		EMISSION = glow * glass;
		METALLIC *= 1.0 - glass;
		float gone = (1.0 - left.x) * glass;
		ROUGHNESS = mix(ROUGHNESS, 1.0, gone);
		SPECULAR *= 1.0 - gone;
		NORMAL_MAP = mix(NORMAL_MAP, vec3(0.5, 0.5, 1.0), gone);
	}
#endif
#ifndef WRECK
	soil(ALBEDO, ROUGHNESS, METALLIC, vec3(UV * 9.0 + cell * 31.0, 0.0), vec3(0.0, 0.0, 1.0), clamp((ambient_time - fell_at) * 0.5, 0.0, 0.8));
#else
	soil(ALBEDO, ROUGHNESS, METALLIC, own, own_facing, soiled);
	ALBEDO = mix(ALBEDO, WRECK_DUST, dusty * (0.1 + 0.4 * grime) * (1.0 - 0.6 * weather_wetness));
	ROUGHNESS = mix(ROUGHNESS, 0.95, dusty * 0.6);
	METALLIC *= 1.0 - dusty * 0.6;
#endif
}
