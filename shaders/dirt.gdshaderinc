// Real caked dirt, soot and a film of dust on what was torn out of a building
// (user request: no piece flies off clean). `at`, `facing`: in the piece's own
// space, so that it sticks as the piece tumbles.
#include "res://shaders/noise.gdshaderinc"

global uniform sampler2D dirt_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

void soil(inout vec3 albedo, inout float rough, inout float metal, vec3 at, vec3 facing, float much) {
	if (much < 0.01) {
		return;
	}
	vec3 w = abs(facing);
	vec2 p = w.x > w.y && w.x > w.z ? at.zy : (w.y > w.z ? at.xz : at.xy);
	vec3 crust = texture(dirt_map, p * 0.29).rgb;
	vec3 grain = texture(dirt_map, p.yx * 1.1 + 0.37).rgb;
	float where = mottle(p * 1.1 + 5.0) + (grain.g - 0.07) * 2.5;
	float cake = smoothstep(0.34, 0.72, where) * much;
	float soot = smoothstep(0.38, 0.86, mottle(p * 0.42 + 31.0) + (crust.g - 0.07) * 1.5) * much;
	float film = much * (0.35 + 0.35 * clamp(grain.g * 7.0, 0.0, 1.0));
	albedo = mix(albedo, vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))) * vec3(0.8, 0.68, 0.54), film);
	albedo *= 1.0 - 0.45 * film;
	albedo = mix(albedo, crust * 1.5 + grain * 0.5, cake * 0.8);
	albedo *= 1.0 - 0.7 * soot;
	rough = mix(rough, 0.97, max(film, cake));
	metal *= 1.0 - max(film, max(cake, soot)) * 0.9;
}
