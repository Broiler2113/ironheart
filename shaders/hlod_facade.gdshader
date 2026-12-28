shader_type spatial;
// Far buildings (WorldGen "hlod" boxes, the horizon's skyline): the sides
// wear the building kit's facade as rendered from its real panel piece
// (tools/derive_city_kit.py, hlod_facades.png: one 5 x 3 m cell per kit, side
// by side, then the houses' roofs; alpha 0 on the glass), a cell and a floor
// per UV unit; UV2.x is the kit, the vertex colour a quarter of its
// Building.tint. Windows light up as the near ones do; snow lies on top.

#include "res://shaders/noise.gdshaderinc"

uniform sampler2D facades : source_color, filter_linear_mipmap;
uniform float kits = 2.0;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap, repeat_enable;
global uniform vec2 window_light;  // as in building_facade.gdshader
global uniform float snow_cover;

varying float up;

void vertex() {
	up = (mat3(MODEL_MATRIX) * NORMAL).y;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 one = vec2(1.0 / kits, 1.0);  // gradients given: fract() jumps between cells
	vec4 c = textureGrad(facades, vec2(UV2.x + fract(UV.x), fract(UV.y)) * one, dFdx(UV) * one, dFdy(UV) * one);
	float own = hash(floor(UV) + 0.5);  // no two windows the same
	ALBEDO = mix(vec3(dot(c.rgb, vec3(0.2126, 0.7152, 0.0722))), c.rgb, COLOR.a * 4.0) * COLOR.rgb * (4.0 + (own - 0.5) * (1.0 - c.a));
	ALBEDO *= 0.72 + 0.5 * mottle(vec2(UV.x * 1.3 + UV2.x * 19.0, UV.y * 0.2));  // as grimy as the near ones
	NORMAL = normalize(NORMAL + (vec3(own, hash(floor(UV) + 1.5), hash(floor(UV) + 2.5)) - 0.5) * 0.08 * (1.0 - c.a));
	float busy = hash(vec2(floor(UV.x / 40.0), floor(UV.y)) + 3.5);  // whole storeys work late (Building._own)
	float lit = step(1.0 - (busy < 0.12 ? 0.8 : busy < 0.3 ? 0.35 : 0.08) * window_light.y, hash(floor(UV)));
	// A tower's rooms: dimmer than a drawn curtain, and in colder light too.
	vec3 room = UV2.x < 1.5 || UV2.x > 4.5 ? vec3(1.0, 0.57, 0.17) : mix(vec3(0.3, 0.2, 0.09), vec3(0.2, 0.22, 0.24), own);
	EMISSION = room * window_light.x * lit * (1.0 - c.a);
	float lies = smoothstep(0.5, 0.7, up) * smoothstep(0.0, 0.5, snow_cover);
	ALBEDO = mix(ALBEDO, texture(snow_albedo, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz / 11.0).rgb * 1.6, lies);
	ROUGHNESS = mix(0.15, 0.9, c.a);
	SPECULAR = mix(1.0, 0.5, c.a);
}
