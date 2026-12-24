shader_type spatial;
render_mode specular_disabled;
// The real mountains past the map's edge (tools/derive_terrain.py; HorizonWorld):
// the relief map's normals (r across, g outward) and height (b, over TOP m),
// real ground on what lies flat, rock on what is steep, snow from `snow_from`
// up. UV.x runs round the ring. The mesh is made for a map 1.5 km from
// middle to edge; `wider` moves it out for a larger one.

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

varying vec3 v_at;
varying vec3 v_side;  // along the ring
varying float v_shrink;

// A set tiled at two scales, so its pattern does not show from afar.
vec3 ground(sampler2D t, vec2 at) {
	vec3 far = texture(t, at / 1370.0).rgb;
	vec3 mean = textureLod(t, vec2(0.5), 12.0).rgb;
	return texture(t, at / 170.0).rgb * mix(vec3(1.0), far / max(mean, vec3(0.01)), 0.8);
}

void vertex() {
	vec2 out_dir = normalize(VERTEX.xz);
	float was = length(VERTEX.xz);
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
	ALBEDO = c;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = 1.0;
}
