shader_type spatial;
render_mode specular_disabled;
// The real mountains past the map's edge (tools/derive_terrain.py; HorizonWorld):
// the relief map's normals (r across, g outward) and height (b, over TOP m),
// real ground on what lies flat, rock on what is steep, snow from `snow_from`
// up. From a `crater` lava runs down in tongues that cool as they go. UV.x runs round the ring. The mesh is made for a map 1.5 km from
// middle to edge; `wider` moves it out for a larger one.

#include "noise.gdshaderinc"

const float TOP = 1000.0;

uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flat_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D steep_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 flat_tint : source_color = vec3(1.0);
uniform vec3 steep_tint : source_color = vec3(1.0);
uniform float wider = 0.0;
uniform float tall = 1.0;
uniform float snow_from = 9999.0;  // m
uniform vec4 crater = vec4(0.0);  // where, before `wider`, and how wide (m)

varying vec3 v_at;
varying vec3 v_side;  // along the ring
varying float v_shrink;
varying vec2 v_off;  // from the crater

// A set tiled at two scales, so its pattern does not show from afar.
vec3 ground(sampler2D t, vec2 at) {
	vec3 far = texture(t, at / 1370.0).rgb;
	vec3 mean = textureLod(t, vec2(0.5), 12.0).rgb;
	return texture(t, at / 170.0).rgb * mix(vec3(1.0), far / max(mean, vec3(0.01)), 0.8);
}

void vertex() {
	vec2 out_dir = normalize(VERTEX.xz);
	float was = length(VERTEX.xz);
	v_off = VERTEX.xz - crater.xz;
	VERTEX.xz += out_dir * wider / max(abs(out_dir.x), abs(out_dir.y));
	VERTEX.y *= tall;
	v_shrink = was / length(VERTEX.xz);
	v_side = vec3(out_dir.y, 0.0, -out_dir.x);
	v_at = VERTEX;
}

void fragment() {
	vec4 r = texture(relief, UV);
	vec2 g = r.rg * 2.0 - 1.0;
	float up = sqrt(max(1.0 - dot(g, g), 0.02));
	vec3 side = normalize(v_side);
	vec3 n = normalize(side * g.x * v_shrink * tall + vec3(-side.z, 0.0, side.x) * g.y * tall + vec3(0.0, up, 0.0));
	vec2 wall = vec2(dot(v_at, side) + UV.x * 9000.0, v_at.y * 1.4);
	vec3 rock = ground(steep_tex, wall) * steep_tint;
	vec3 flat_c = ground(flat_tex, v_at.xz) * flat_tint;
	float rough_edge = dot(rock, vec3(0.6)) * 0.25;
	vec3 c = mix(flat_c, rock, smoothstep(0.86, 0.66, n.y + rough_edge));
	float h = r.b * TOP * tall;
	c = mix(c, texture(snow_tex, v_at.xz / 90.0).rgb, smoothstep(-60.0, 60.0, h - snow_from + (n.y - 0.75) * 260.0));
	if (crater.w > 0.0) {
		float d = length(v_off);
		float round_it = atan(v_off.y, v_off.x) * 2.6;
		float wind = mottle(vec2(d * 0.006, round_it * 0.7)) * 1.1 + mottle(vec2(d * 0.03, round_it * 3.0)) * 0.16;
		float gully = abs(mottle(vec2(round_it + wind, 3.7)) - 0.5);  // the same few ways down, winding
		float reach = 1.0 - smoothstep(crater.w * 2.0, crater.w * (6.0 + 12.0 * mottle(vec2(floor(round_it + wind) * 7.3, 1.1))), d);
		float runs = (1.0 - smoothstep(0.012, 0.05, gully)) * reach;
		float mouth = 1.0 - smoothstep(crater.w * 0.5, crater.w * (0.8 + 0.5 * mottle(v_off * 0.05)), d);
		float hot = max(mouth, runs * (0.35 + 0.65 * reach)) * (0.35 + 0.9 * mottle(v_off * 0.09));
		c *= 1.0 - 0.7 * max(runs, mouth);
		EMISSION = (vec3(1.0, 0.13, 0.015) * hot + vec3(0.6, 0.42, 0.12) * hot * hot * hot) * 5.0
			+ vec3(1.0, 0.16, 0.03) * 0.05 * exp(-d / (crater.w * 4.0)) * (0.4 + n.y);  // and what lies round it shines back
	}
	ALBEDO = c;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = 1.0;
}
