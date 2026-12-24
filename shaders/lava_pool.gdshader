shader_type spatial;
// Lava round a vent (terrain_kit.glb "pool" and "vent_lava"; UV.x the way to
// the shore): the glowing set wells out from the middle, slows under a
// cracked skin and ends in crust.

uniform sampler2D flow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flow_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flow_emission : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crust_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crust_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crust_emission : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float energy = 5.0;
uniform float cooled = 0.55;  // how far out the skin starts

const float TILE = 13.0;  // m
const float PERIOD = 16.0;  // s
const float SPEED = 0.45;  // m/s

varying vec3 at;
varying vec3 middle;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	middle = MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec2 way = (at.xz - middle.xz) / max(length(at.xz - middle.xz), 0.5);
	float a = fract(TIME / PERIOD);
	float b = fract(a + 0.5);
	float k = abs(a * 2.0 - 1.0);  // the copy that jumps back is the one not shown
	vec2 ua = (at.xz - way * a * PERIOD * SPEED) / TILE;
	vec2 ub = (at.xz - way * b * PERIOD * SPEED) / TILE + 0.37;
	vec2 uc = at.xz / 9.0;
	vec3 skin = texture(crust_albedo, uc).rgb;
	float rough = dot(texture(crust_albedo, uc * 0.37).rgb, vec3(0.9)) - 0.6;
	float cold = smoothstep(cooled - 0.15, cooled + 0.2, UV.x + rough * 0.4);
	ALBEDO = mix(mix(texture(flow_albedo, ua).rgb, texture(flow_albedo, ub).rgb, k), skin, cold);
	vec3 hot = mix(texture(flow_emission, ua).rgb, texture(flow_emission, ub).rgb, k);
	float beat = 0.9 + 0.1 * sin(TIME * 0.7 + at.x * 0.13);
	EMISSION = mix(hot * hot * 1.6, texture(crust_emission, uc).rgb * (1.1 - UV.x), cold) * energy * beat;
	NORMAL_MAP = mix(mix(texture(flow_normal, ua).rgb, texture(flow_normal, ub).rgb, k), texture(crust_normal, uc).rgb, cold);
	ROUGHNESS = mix(0.55, 0.95, cold);
	ALPHA = 1.0 - smoothstep(0.84, 1.0, UV.x + rough * 0.25);
}
