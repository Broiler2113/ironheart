// The world upside down in the nearest still water, ice or wet street, as
// MirrorView's camera takes it: seen where it is mirrored, turned left to
// right.

global uniform sampler2D mirror : filter_linear, repeat_disable, hint_default_black;
global uniform vec2 mirror_at;  // how high (m) what it was taken for lies, and how much of it shows

// For RADIANCE: what a level face `height` m up mirrors at the screen's `uv`,
// `push`ed off by its ripples and drawn out up and down by `blur` (shares of the
// screen). `facing` (1: looked straight down at) is where a real one is dull: here it shines.
const float SHINE = 3.0;

vec4 in_mirror(vec2 uv, float height, vec2 push, float blur, vec2 pixel, float facing) {
	float on = mirror_at.y * (1.0 - smoothstep(0.4, 1.2, abs(height - mirror_at.x)));
	if (on <= 0.0) {
		return vec4(0.0);
	}
	vec2 at = vec2(1.0 - uv.x, uv.y) + vec2(-push.x, push.y);
	const vec2 LO = vec2(0.002);
	float shine = mix(1.0, SHINE, clamp(facing, 0.0, 1.0));
	if (blur < 0.009) {
		return vec4(textureLod(mirror, clamp(at, LO, 1.0 - LO), 0.0).rgb * shine, on);
	}
	vec3 c = vec3(0.0);
	float grain = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
	for (int i = 0; i < 5; i++) {
		float k = (float(i) + grain) / 2.5 - 1.0;
		vec2 off = vec2(k * k * k * 0.12, k) * blur;
		c += min(textureLod(mirror, clamp(at + off, LO, 1.0 - LO), 0.0).rgb, vec3(24.0));
	}
	return vec4(c * 0.2 * shine, on);
}
