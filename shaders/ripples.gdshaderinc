// The waves whatever moves in the water makes (Ripples, ripples.glsl).

global uniform sampler2D ripple_map : filter_linear, repeat_enable, hint_default_black;
global uniform vec4 ripple_area;  // m: the middle of the square they run in, how far it reaches (0: they do not), how wide it is
uniform sampler2D water_foam : filter_linear_mipmap_anisotropic, repeat_enable;

// At `at` (m, x and z): their slope along x and z, how they curve and how white
// the water is. `span`: the m a pixel covers, over which steep ones blur out.
vec4 ripple(vec2 at, float span) {
	vec2 off = abs(at - ripple_area.xy);
	float on = 1.0 - smoothstep(ripple_area.z * 0.88, ripple_area.z, max(off.x, off.y));
	if (ripple_area.z <= 0.0 || on <= 0.0) {
		return vec4(0.0);
	}
	float blur = span * 1.4;
	return textureLod(ripple_map, at / ripple_area.w, 0.0) * vec4(vec3(on / (1.0 + blur * blur)), on);
}

// Where their slope throws the mirrored world on the screen, in_mirror's `push`:
// `view` and `lens` are the camera's matrices, `down` how steeply it looks at
// the water (1: straight down). Up and down much more than sideways.
vec2 thrown(vec2 slope, mat4 view, mat4 lens, float down) {
	vec3 s = mat3(view) * vec3(slope.x, 0.0, slope.y);
	vec2 push = vec2(-s.x * lens[0][0] * down, -s.z * lens[1][1]);
	return push / (1.0 + 2.5 * length(push));
}

// How much of the water at `at` is foam, `white` as ripple() says: a sheet
// with holes that thins out into lace.
float froth(vec2 at, float white) {
	if (white < 0.02) {
		return 0.0;
	}
	float net = texture(water_foam, at / 4.3).r * 0.5 + texture(water_foam, at.yx / 1.7 + 0.3).r * 0.5;
	return smoothstep(0.05, 0.9, white) * mix(0.05, 0.65, smoothstep(0.32, 0.86, net));
}
