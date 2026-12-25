// The nets of light rippled water bends the sun into (BiomeWorld sets the
// water's place, WeatherView its light): on what lies under it, and thrown
// back up on what stands in it or by it.

global uniform sampler2D caustic_net : filter_linear_mipmap, repeat_enable;  // fetch_world.py: rays through the real ripples
global uniform vec4 water_area;  // m: x and z where it starts, x and z where it ends
global uniform vec4 water_glint;  // the light on it, and how high it stands (m)

// Two layers sliding over each other; `at` in metres, about 0 to 4.
float caustic(vec2 at, float t) {
	float a = texture(caustic_net, at / vec2(14.0, 27.0) + t * vec2(0.021, 0.013)).r;  // the wind draws the ripples out one way
	float b = texture(caustic_net, at.yx / vec2(11.0, 21.0) - t * vec2(0.017, 0.019)).r;
	float net = min(a, b);
	return net * net * 9.0;
}

vec3 caustic_light(vec3 at, vec3 normal, float t) {
	vec2 in_from = at.xz - water_area.xy;
	vec2 in_to = water_area.zw - at.xz;
	float inside = min(min(in_from.x, in_from.y), min(in_to.x, in_to.y));
	float over = at.y - water_glint.a;
	if (inside < -18.0 || over > 18.0 || water_glint.r + water_glint.b <= 0.0) {
		return vec3(0.0);
	}
	float k = over < 0.0 ? exp(over * 0.12) * (0.35 + 0.65 * max(normal.y, 0.0))
		: (1.0 - over / 18.0) * (0.55 - 0.45 * normal.y) * smoothstep(-18.0, 0.0, inside);
	return water_glint.rgb * k * caustic(at.xz + at.y * vec2(0.55, 0.35), t);
}
