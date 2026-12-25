shader_type spatial;
// The swamp's bog (terrain_kit.glb "pool", UV.x the way to the shore): still,
// slimy water, wet mud round it, thinning out into the ground.

#include "res://shaders/terrain.gdshaderinc"
#include "res://shaders/mirror.gdshaderinc"
#include "res://shaders/ripples.gdshaderinc"

uniform sampler2D slime_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slime_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 u = at.xz / 7.0;
	vec3 mud = texture(mud_albedo, u).rgb;
	float high = dot(texture(mud_albedo, u * 0.23).rgb + mud, vec3(1.6)) - 0.9;
	float bank = smoothstep(0.5, 0.72, UV.x + high * 0.35);
	vec2 us = at.xz / vec2(16.0, 11.0);
	ALBEDO = mix(texture(slime_albedo, us).rgb * 0.8, mud * 0.55, bank);
	vec3 n = mix(lay(texture(slime_normal, us).rg, 0.5), lay(texture(mud_normal, u).rg, 1.0), bank);
	vec4 wave = ripple(at.xz, length(fwidth(at.xz))) * (1.0 - bank);
	n = normalize(n - vec3(wave.x, 0.0, wave.y));
	ALBEDO = mix(ALBEDO, vec3(0.17, 0.16, 0.11), froth(at.xz, wave.a));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = mix(0.06, 0.4, bank);
	SPECULAR = 0.6;
	RADIANCE = bank < 0.98 ? in_mirror(SCREEN_UV, at.y, n.xz * 0.06 + thrown(wave.xy, VIEW_MATRIX, PROJECTION_MATRIX, dot(VIEW, VIEW_MATRIX[1].xyz)), 0.0, FRAGCOORD.xy, dot(VIEW, VIEW_MATRIX[1].xyz)) * vec4(vec3(1.0), 1.0 - bank) : vec4(0.0);
	ALPHA = 1.0 - smoothstep(0.8, 1.0, UV.x + high * 0.3);
}
