shader_type spatial;
// A pond (terrain_kit.glb "lake", UV.x the way to its shore): still, murky
// water that gusts ripple here and there. Its bed is drawn here and only
// shows by the shore, bent by the surface; farther out the water is as deep
// as its silt lets the light in. The sun's nets of light play on both.

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/caustics.gdshaderinc"
#include "res://shaders/ripples.gdshaderinc"

global uniform vec3 weather_wind;  // m/s (WeatherView)
uniform sampler2D water_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform int bed = 5;  // the ground's layer on its floor
uniform float deepest = 6.0;  // m
uniform vec3 murk : source_color = vec3(0.135, 0.145, 0.1);  // what its depth looks like

const vec3 TAKES = vec3(1.5, 1.2, 2.1);  // how fast a metre of it takes the light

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
	vec4 wave = ripple(at.xz, length(dx) + length(dy));
	n = normalize(n - vec3(wave.x, 0.0, wave.y));
	vec3 into = refract(normalize(at - CAMERA_POSITION_WORLD), n, 0.752);
	float path = deep / max(-into.y, 0.25);
	vec2 under = at.xz + into.xz * path;
	vec3 c = slice(bed, under, dx, dy) * (0.22 + 0.3 * mottle(under / 3.1));
	c *= 1.0 + 4.0 * caustic(under, TIME) * smoothstep(0.0, 0.7, deep);
	vec3 left = exp(-(path + deep) * TAKES);
	c = c * left + murk * (1.0 + 0.3 * caustic(at.xz, TIME)) * (1.0 - left);
	c *= clamp(1.0 - 1.2 * wave.z, 0.5, 2.5);  // crests gather the light, troughs spread it
	float foam = froth(at.xz, wave.a);
	c = mix(c, vec3(0.52, 0.55, 0.54), foam);
	// Round it the ground is soaked.
	ALBEDO = mix(vec3(0.02, 0.018, 0.014), c, water);
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(vec3(0.0, 1.0, 0.0), n, water), 0.0)).xyz);
	ROUGHNESS = mix(0.45, mix(0.04 + 0.05 * gust, 0.6, foam), water);
	SPECULAR = 0.5;
	float down = dot(VIEW, VIEW_MATRIX[1].xyz);
	RADIANCE = water > 0.02 ? in_mirror(SCREEN_UV, at.y, n.xz * 0.075 + thrown(wave.xy, VIEW_MATRIX, PROJECTION_MATRIX, down), 0.0, FRAGCOORD.xy, 0.4 * down) * vec4(vec3(1.0), water * (1.0 - foam)) : vec4(0.0);
	ALPHA = mix(0.7 * smoothstep(0.98, 0.86, way) * smoothstep(1.0, 0.95, UV.x), 1.0, water);
}
