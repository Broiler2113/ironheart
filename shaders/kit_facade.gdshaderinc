// Building kit pieces (tools/derive_city_kit.py): every opaque texture set of
// a kit is a slice of these arrays, so a piece is one opaque surface. UV2.x is
// a face's slice, UV2.y what it is (the tool's KIND): 0 painted with the
// building's colour in COLOR (Building.tint; alpha is how much of the
// texture's own is left under it), 1 as it is, 2 a painted wall and 3 a roof,
// one of three slices for the building (Building.look in INSTANCE_CUSTOM.gb),
// 4 a dam's concrete, one of three for the cell (INSTANCE_CUSTOM.r), and what
// ran down its whole face (the last of them again, large; the cell's place in
// INSTANCE_CUSTOM.gb). Snow lies on what is under the sky (INSTANCE_CUSTOM.a).

#include "res://shaders/dirt.gdshaderinc"
#ifndef WRECK
global uniform float ambient_time;
instance uniform float fell_at : instance_index(2) = 1.0e9;  // when it came loose (GameState.shader_time)
#endif
#include "res://shaders/caustics.gdshaderinc"

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float plaster = 0.0;  // 1: people live in it, its walls are plastered inside
uniform float dust = 1.0;  // how much of what falls with it is dust
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float snow_cover;
global uniform float weather_wetness;
const float RAN = 17.0;  // brings the streaked concrete's own brightness (its clean parts are 0.24) squared to one

varying flat float slice;
varying flat float painted;
varying flat float cast;
varying vec2 on_face;  // m along and up a dam
varying float sky;
varying vec3 at;
varying vec3 facing;
varying vec3 own;  // the piece's own space
varying vec3 own_facing;
varying flat float in_room;
#ifdef WRECK
varying float dusty;
varying float soiled;
#endif

void vertex() {
	own = VERTEX;
	own_facing = NORMAL;
	in_room = plaster * step(abs(NORMAL.y), 0.5) * step(dot(NORMAL.xz, VERTEX.xz), -1.7);
#ifdef WRECK
	soiled = wreck_soil(VERTEX, CUSTOM0, INSTANCE_CUSTOM, COLOR);
	float lies = wreck(VERTEX, NORMAL, TANGENT, MODEL_MATRIX, CUSTOM0, CUSTOM1, INSTANCE_CUSTOM, COLOR, TIME);
	bool stands = INSTANCE_CUSTOM.w > STANDS;
	vec4 of = vec4(fract(INSTANCE_CUSTOM.z), stands && fit.w > 0.5 ? COLOR.xy : look.xy, stands ? step(2.0, INSTANCE_CUSTOM.z) : lies);
	COLOR = paint;
	dusty = lies;
#else
	vec4 of = INSTANCE_CUSTOM;
#endif
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
	float kind = floor(1.0 - UV2.y);  // glTF turned it over
	float pick = kind == 2.0 ? of.g : (kind == 3.0 ? of.b : (kind == 4.0 ? of.r : 0.0));
	slice = floor(UV2.x) + floor(pick * 2.999);
	painted = kind == 1.0 || kind == 3.0 ? 0.0 : 1.0;
	cast = kind == 4.0 ? floor(UV2.x) + 2.0 : -1.0;
	on_face = of.gb + (mat3(MODEL_MATRIX) * VERTEX).xy;
	sky = max(of.a, 0.0) * facing.y;  // below 0: the room behind it (room.gdshaderinc)
}

void fragment() {
	// A slab's edge has the floor's UV, seen from above: there none to speak of.
	vec2 u = dFdx(UV);
	vec2 v = dFdy(UV);
	bool edge = abs(u.x * v.y - u.y * v.x) < 0.012 * length(cross(dFdx(VERTEX), dFdy(VERTEX)));
	vec3 on = vec3(edge ? vec2(own.x + own.z, own.y) / 3.0 : UV, slice);
	vec3 c = texture(albedo_tex, on).rgb;
	ALBEDO = mix(c, mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, COLOR.a) * COLOR.rgb, painted);
	if (cast >= 0.0) {
		float ran = texture(albedo_tex, vec3(on_face.x / 47.0, 1.0 - on_face.y / 50.0, cast)).g * texture(albedo_tex, vec3(on_face.x / 19.0 + 0.4, 0.9 - on_face.y / 60.0, cast)).g;
		ALBEDO *= clamp(ran * RAN, 0.35, 1.15);
	}
	// Soot and what the rain washed down, in runs on the walls, in blotches on what lies flat.
	float grime = mottle(abs(facing.y) > 0.5 ? at.xz * 0.35 : vec2(dot(at.xz, vec2(-facing.z, facing.x)) * 0.8, at.y * 0.07));
	ALBEDO *= (0.68 + 0.56 * grime) * (1.0 - 0.3 * weather_wetness);
#ifdef WRECK
	ALBEDO = mix(ALBEDO, WRECK_DUST, dusty * dust * (0.1 + 0.4 * grime) * (1.0 - 0.6 * weather_wetness));
#endif
	vec3 orm = texture(orm_tex, on).rgb;
	if (in_room > 0.5) {
		ALBEDO = vec3(0.5, 0.465, 0.41) * (0.8 + 0.3 * grime);
		orm = vec3(1.0, 0.92, 0.0);
	}
	orm.g = clamp(orm.g + (0.5 - grime) * 0.3, 0.05, 1.0) * (1.0 - 0.45 * weather_wetness);
	vec3 snow = texture(snow_albedo, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz / 11.0).rgb;
	float lies = smoothstep(0.95 - snow_cover * 0.75, 1.1 - snow_cover * 0.75, sky + (snow.g - 0.38) * 0.3) * step(0.01, snow_cover);
	ALBEDO = mix(ALBEDO, snow * 1.6, lies);
	AO = mix(orm.r, 1.0, lies);
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = mix(orm.g, 0.9, lies);
	METALLIC = orm.b * (1.0 - lies);
#ifndef WRECK
	soil(ALBEDO, ROUGHNESS, METALLIC, vec3(UV * 2.3, 0.0), vec3(0.0, 0.0, 1.0), clamp((ambient_time - fell_at) * 0.5, 0.0, 0.8));
#else
	soil(ALBEDO, ROUGHNESS, METALLIC, own, own_facing, soiled * (1.0 - lies));
	float char = look.z * smoothstep(0.15, 0.6, mottle(own.xy * 0.5 + own.z * 0.37));
	ALBEDO *= 1.0 - 0.88 * char;
	METALLIC *= 1.0 - 0.8 * char;
	ROUGHNESS = mix(ROUGHNESS, 0.9, char);
#endif
	NORMAL_MAP = texture(normal_tex, on).rgb;
	NORMAL_MAP_DEPTH = edge || in_room > 0.5 ? 0.0 : 1.0 - 0.7 * lies;
	EMISSION = ALBEDO * caustic_light(at, facing, TIME);
}
