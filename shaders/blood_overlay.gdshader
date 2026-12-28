shader_type spatial;
render_mode blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, skip_vertex_transform, specular_schlick_ggx;
// All the blood that lies in the world, over whatever solid thing the screen
// shows there (BloodField): the ground, walls, roofs, rubble, wrecks. A
// texel's edge is broken up by the grain of what it lies on; thin blood lets
// the surface through, thick blood is nearly black, stands up from it and
// shines until it dries.

#include "res://shaders/blood_shapes.gdshaderinc"
#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/rim_light.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;
uniform sampler2D atlas : filter_linear, repeat_disable;
uniform sampler2D book : filter_nearest, repeat_disable;  // BloodField._book: which tile a brick's face has
uniform vec3 origin;  // the map position of the scene's middle
uniform float now;
uniform vec3 fresh : source_color;
uniform vec3 venous : source_color;
uniform vec3 dried : source_color;
uniform vec2 times = vec2(4.0, 60.0);  // s until it is venous, and from then until it is dry
global uniform float weather_wetness;

const float BRICK = 8.0;  // BloodField's
const vec3 LIFT = vec3(0.0, 4.0, 0.0);
const float TEXELS = 64.0;
const float INNER = 62.0;
const float SIDE = 64.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

// The tile of `face` of the brick at `b`, -1: nothing lies there.
float tile_of(ivec3 b, int face) {
	float x = float(b.x + 512 + 1024 * (b.z + 512));
	float y = float((b.y + 16) * 8 + face);
	uint h = blood_hash(uint(x) ^ (uint(y) << 20u));
	for (int i = 0; i < 12; i++) {
		vec4 e = texelFetch(book, ivec2(int(h & 127u), int((h >> 7u) & 127u)), 0);
		if (e.z == 0.0) {
			return -1.0;
		}
		if (e.x == x && e.y == y) {
			return e.z - 1.0;
		}
		h++;
	}
	return -1.0;
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 seen = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 view = seen.xyz / seen.w;
	if (depth <= 0.0 || view.z > -3.0) {  // the sky, the inside of the cabin
		discard;
	}
	vec3 world = (INV_VIEW_MATRIX * vec4(view, 1.0)).xyz;
	vec3 at = world + origin;
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * (texture(normal_tex, SCREEN_UV).xyz * 2.0 - 1.0));
	vec3 big = abs(n);
	int face = n.y > 0.0 && big.y >= max(big.x, big.z) ? 0 : (big.x > big.z ? (n.x > 0.0 ? 1 : 2) : (n.z > 0.0 ? 3 : 4));
	ivec3 brick = ivec3(floor((at + LIFT) / BRICK));
	float tile = tile_of(brick, face);
	if (tile < 0.0) {
		discard;
	}
	vec3 in_it = at + LIFT - vec3(brick) * BRICK;
	vec2 on = face == 0 ? in_it.xz : (face < 3 ? in_it.zy : in_it.xy);
	float along = face == 0 ? in_it.y : (face < 3 ? in_it.x : in_it.z);
	vec2 uv = (vec2(mod(tile, SIDE), floor(tile / SIDE)) * TEXELS + 1.0 + on * INNER / BRICK) / (TEXELS * SIDE);
	vec4 v = textureLod(atlas, uv, 0.0);
	float off = abs(along - v.z);
	if (v.x < 0.02 || off > v.w) {
		discard;
	}
	// m a pixel covers: from afar the grain is too fine to cut an edge with.
	float px = -view.z * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	vec2 q = face == 0 ? at.xz : (face < 3 ? at.zy : at.xy);
	float grain = (blotch(q * 5.0) * 0.5 + blotch(q * 13.0 + 7.0) * 0.5 - 0.5) * clamp(1.6 - px * 6.0, 0.0, 1.0);
	float soft = clamp(px * 1.6, 0.05, 0.4);
	float covers = smoothstep(0.5 - soft, 0.5 + soft, v.x + grain * mix(0.95, 0.3, smoothstep(0.4, 0.6, v.x)) * (1.0 - smoothstep(0.75, 1.0, v.x)));
	// Rain takes the finest of it along: a thin veil that runs, in threads down
	// a wall. What lies there stays.
	float thread = face == 0 ? blotch(q * 0.9) : blotch(vec2(q.x * 3.0, q.y * 0.25));
	float veil = weather_wetness * smoothstep(0.03, 0.3, v.x) * smoothstep(0.3, 0.75, thread) * 0.4 * (1.0 - covers);
	covers = max(covers, veil);
	covers *= 1.0 - smoothstep(v.w * 0.7, v.w, off);
	if (covers < 0.01) {
		discard;
	}
	float age = max(now - v.y, 0.0);
	float dry = clamp((age - times.x) / times.y, 0.0, 1.0);
	vec3 blood = age < times.x ? mix(fresh, venous, age / times.x) : mix(venous, dried, dry);
	float thick = max(v.x - 1.0, 0.0) * mix(1.0, 0.55, dry);  // it soaks in and shrinks
	const float STEP = 1.0 / (TEXELS * SIDE);
	vec2 slope = vec2(textureLod(atlas, uv + vec2(STEP, 0.0), 0.0).x, textureLod(atlas, uv + vec2(0.0, STEP), 0.0).x)
		- vec2(textureLod(atlas, uv - vec2(STEP, 0.0), 0.0).x, textureLod(atlas, uv - vec2(0.0, STEP), 0.0).x);
	slope *= mix(0.55, 0.2, dry);
	vec3 lean = face == 0 ? vec3(slope.x, 0.0, slope.y) : (face < 3 ? vec3(0.0, slope.y, slope.x) : vec3(slope.x, slope.y, 0.0));
	float deep = 1.0 - exp(-thick * 2.6);
	float film = smoothstep(0.5, 1.0, v.x);
	float edge = (1.0 - smoothstep(0.55, 0.95, v.x)) * dry;  // it dries from its edge in, which stays darkest
	vec3 thin = blood * mix(vec3(0.55, 0.56, 0.58), vec3(0.6, 1.4, 1.2), veil * 2.5);  // the user: "make all blood dark"; watered down it pales
	ALBEDO = mix(thin, blood * 0.42, max(deep, edge * 0.7)) * (0.85 + 0.3 * blotch(q * 2.3));
	ALPHA = covers * mix(mix(0.92, 0.96, film), 0.985, deep) * (1.0 - 0.25 * weather_wetness * (1.0 - deep));
	n = normalize(mix(n, face == 0 ? vec3(0.0, 1.0, 0.0) : n, deep * 0.8) - lean * (0.35 + deep));
	NORMAL = normalize(mat3(VIEW_MATRIX) * n);
	ROUGHNESS = mix(mix(0.45, 0.2, deep), 0.72 + 0.2 * grain, dry * (1.0 - 0.6 * weather_wetness));
	SPECULAR = mix(mix(0.28, 0.16, deep), 0.12, dry);
	METALLIC = 0.3 * deep * (1.0 - dry);  // what it mirrors comes back red: thick blood swallows the rest
	EMISSION = ALBEDO * street_glow(n, world.y);
	LIGHT_VERTEX = view;
}
