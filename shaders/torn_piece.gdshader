shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;
// A shred blown off a kaiju (tools/derive_gibs.py's torn.glb, ShredFlight):
// the fraction of UV.x says what it is made of (.1 flesh, .5 hide, .9 horn).
// Whatever it is, it is soaked in the blood it came off with. In the air it
// flies along the arc its instance holds and tumbles until it lies.

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/rim_light.gdshaderinc"

global uniform float weather_wetness;
global uniform vec4 pilot_at;

uniform bool flying = false;  // COLOR: how long it flies (s), and how far off its arc it comes to lie; INSTANCE_CUSTOM: its speed, and when it left
uniform float now;
uniform vec3 base_color : source_color = vec3(0.15, 0.16, 0.14);
uniform sampler2D skin_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D flesh_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D flesh_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
const vec3 BLOOD = vec3(0.03, 0.0022, 0.0028);  // as it looks where it lies thick
const float GRAVITY = 24.0;  // BloodGouts'
const float CABIN = 5.0;  // m round the pilot no shred is seen in

varying vec3 at;  // m, on the shred
varying vec3 way;  // its normal there
varying mat3 turn;  // shred -> view
varying float world_y;
varying flat float odd;

void vertex() {
	vec3 size = max(vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)), vec3(1e-5));
	mat3 lies = mat3(MODEL_MATRIX[0].xyz / size.x, MODEL_MATRIX[1].xyz / size.y, MODEL_MATRIX[2].xyz / size.z);
	vec3 middle = MODEL_MATRIX[3].xyz;
	at = VERTEX * size;
	way = normalize(NORMAL / size);  // the engine only gets this right for one instance, not for a MultiMesh
	odd = fract(size.x * 91.7 + size.z * 37.3);
	if (flying) {
		float t = clamp(now - INSTANCE_CUSTOM.w, 0.0, COLOR.r);
		middle += INSTANCE_CUSTOM.xyz * t - vec3(0.0, 0.5 * GRAVITY * t * t, 0.0) + COLOR.gba * smoothstep(COLOR.r - 0.15, COLOR.r, t);
		vec3 k = normalize(vec3(odd, fract(odd * 7.3), fract(odd * 31.7)) - 0.47);
		float a = (min(COLOR.r, 8.0) - t) * mix(4.0, 14.0, fract(odd * 13.1));
		lies = mat3(1.0) * cos(a) * lies + (1.0 - cos(a)) * outerProduct(k, k) * lies + sin(a) * mat3(vec3(0.0, k.z, -k.y), vec3(-k.z, 0.0, k.x), vec3(k.y, -k.x, 0.0)) * lies;
		if (distance(middle, pilot_at.xyz) * pilot_at.w < CABIN * pilot_at.w) {
			at = vec3(0.0);
		}
	}
	vec3 world = middle + lies * at;
	world_y = world.y;
	turn = mat3(VIEW_MATRIX) * lies;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = turn * way;
}

void fragment() {
	float matter = fract(UV.x);
	vec2 p = at.xz + vec2(at.y, -at.y) * 0.7 + odd * 9.0;
	float meat = min(texture(flesh_albedo_tex, p * 0.9).r / max(textureLod(flesh_albedo_tex, vec2(0.5), 14.0).r, 0.02), 1.6);
	vec3 skin = texture(skin_albedo_tex, p * 0.5).rgb / max(dot(textureLod(skin_albedo_tex, vec2(0.5), 14.0).rgb, vec3(0.3333)), 0.02);
	// Fibres along it, dark between them, all under one coat of blood.
	float strand = blotch(vec2(p.x * 1.3, (at.y - at.z) * 11.0) + odd * 40.0);
	vec3 raw = BLOOD * mix(0.5, 1.0, meat) * mix(0.25, 1.0, smoothstep(0.25, 0.75, strand));
	float dry = smoothstep(0.6, 0.72, blotch(p * 1.9 + 5.0)) * step(0.3, matter);  // where hide or horn still shows
	ALBEDO = mix(raw, mix(base_color * skin * 0.5, BLOOD, 0.45), dry);
	ROUGHNESS = mix(mix(0.5, 0.3, smoothstep(0.4, 0.7, blotch(p * 2.3 + 60.0))), 0.6, dry) - 0.1 * weather_wetness;
	SPECULAR = 0.16;  // wet, but more would mirror the sky and turn it grey
	vec3 n = normalize(way);
	vec2 bump = texture(flesh_normal_tex, p * 1.3).xy * 2.0 - 1.0;
	vec3 lean = vec3(bump.x, (strand - 0.5) * 1.5, bump.y) * 1.2;
	NORMAL = normalize(turn * (n + lean - n * dot(lean, n))) * (FRONT_FACING ? 1.0 : -1.0);
	EMISSION = ALBEDO * street_glow((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, world_y);
}
