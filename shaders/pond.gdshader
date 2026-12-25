shader_type spatial;
// A pond (terrain_kit.glb "lake", UV.x the way to its shore): clear, still
// water that gusts ripple here and there. The ground under it is flat, so its
// bed is drawn here, as far down as the shore is away: bent by the surface,
// its light gone with the depth, the sun's nets of light playing on it.

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/caustics.gdshaderinc"

global uniform vec3 weather_wind;  // m/s (WeatherView)
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform int bed = 5;  // the ground's layer on its floor
uniform float deepest = 6.0;  // m
uniform vec3 murk : source_color = vec3(0.10, 0.115, 0.07);  // what its depth looks like

const vec3 TAKES = vec3(0.42, 0.36, 0.62);  // the share of light a metre of it takes

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 dx = dFdx(at.xz);
	vec2 dy = dFdy(at.xz);
	float way = UV.x + (mottle(at.xz / 26.0) - 0.5) * 0.30 + (mottle(at.xz / 5.0) - 0.5) * 0.05;  // the shore wanders in and out
	float deep = deepest * smoothstep(0.85, 0.45, way);
	float water = smoothstep(0.85, 0.835, way);
	float gust = smoothstep(0.35, 0.8, mottle(at.xz / 47.0 - TIME * weather_wind.xz * 0.012));
	vec2 w = at.xz / 8.0;
	vec3 n = lay(texture(water_normal, w + TIME * 0.022).rg * 0.5 + texture(water_normal, w.yx * 0.71 - TIME * 0.019).rg * 0.5, 0.18 + 0.75 * gust);
	if (weather_wetness > 0.6) {
		vec2 rings = rain_rings(at.xz, TIME) * smoothstep(0.3, 0.05, length(dx) + length(dy)) * 0.12;
		n = normalize(n + vec3(rings.x, 0.0, rings.y));
	}
	vec3 into = refract(normalize(at - CAMERA_POSITION_WORLD), n, 0.752);
	float path = deep / max(-into.y, 0.25);
	vec2 under = at.xz + into.xz * path;
	vec3 c = slice(bed, under, dx, dy) * (0.22 + 0.3 * mottle(under / 3.1));
	c *= 1.0 + 4.0 * caustic(under, TIME) * smoothstep(0.0, 0.7, deep) * exp(-deep * 0.22);
	vec3 left = exp(-(path + deep) * TAKES);
	c = c * left + murk * (1.0 - left);
	// Round it the ground is soaked.
	ALBEDO = mix(vec3(0.02, 0.018, 0.014), c, water);
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(vec3(0.0, 1.0, 0.0), n, water), 0.0)).xyz);
	ROUGHNESS = mix(0.45, 0.04 + 0.05 * gust, water);
	SPECULAR = 0.5;
	RADIANCE = water > 0.02 ? in_mirror(SCREEN_UV, at.y, n.xz * 0.075, 0.0, FRAGCOORD.xy, 0.4 * dot(VIEW, VIEW_MATRIX[1].xyz)) * vec4(vec3(1.0), water) : vec4(0.0);
	ALPHA = mix(0.7 * smoothstep(0.98, 0.86, way) * smoothstep(1.0, 0.95, UV.x), 1.0, water);
}
