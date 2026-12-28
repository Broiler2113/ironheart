shader_type spatial;
// Mech armor on its real texture set (albedo, normal, ORM, emission) tinted by
// the paint; a gun's muzzle glows with its heat. Damage marks (spec v2 14) are
// in object space: dents and cracks darken the surface and tilt it toward the
// bowl's middle, scorches darken and roughen it, chips knock the paint off to
// bare metal, cracks draw dark lines, blood lies on it in the shapes
// its drops leave everywhere (blood_shapes.gdshaderinc) and runs down.

#include "res://shaders/rim_light.gdshaderinc"
#include "res://shaders/caustics.gdshaderinc"
#include "res://shaders/blood_shapes.gdshaderinc"

global uniform float weather_wetness;
global uniform float blood_now;

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D emission_tex : source_color, hint_default_black, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(1.0);
uniform float emission_energy = 1.0;
uniform vec3 blood : source_color;
instance uniform float heat = 0.0;  // how hot the piece is, 1 at most, where its second UV set says; below 0 a plasma coil's blue
uniform int mark_count = 0;
uniform vec4 marks[32];      // xyz position, w radius
uniform vec2 mark_info[32];  // x depth (m; blood: how big its drops are), y type: 0 dent, 1 scorch, 2 crack, 3 chip, from 5 on blood: 5 + when it came (blood_now)

varying vec3 obj_pos;
varying vec3 obj_n;
varying vec3 world_pos;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	obj_pos = VERTEX;
	obj_n = NORMAL;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 orm = texture(orm_tex, UV).rgb;
	vec3 albedo = texture(albedo_tex, UV).rgb;
	vec3 col = albedo * tint;
	float rough = orm.g;
	float metal = orm.b;
	// Dust settled and oil wiped into the paint, never the same twice.
	float worn = noise(obj_pos * 0.55) * 0.6 + noise(obj_pos * 2.1 + 9.0) * 0.4;
	col *= 0.78 + 0.44 * worn;
	rough = clamp(rough + (0.5 - worn) * 0.35, 0.06, 1.0) * (1.0 - 0.4 * weather_wetness);
	vec3 bend = vec3(0.0);
	float texel = length(fwidth(obj_pos)) * 0.6;
	float shine = 0.5;
	for (int i = 0; i < mark_count; i++) {
		vec3 o = obj_pos - marks[i].xyz;
		float d = length(o);
		float r = marks[i].w;
		int t = min(int(mark_info[i].y + 0.5), 5);
		if (d > (t == 5 ? r * 1.6 + 2.5 : r * 1.5)) {
			continue;
		}
		vec3 q = obj_pos + marks[i].xyz * 1.7;
		float f = 1.0 - smoothstep(r * (0.4 + 0.4 * noise(q * 3.0)), r * 1.5, d);
		if (t == 5) {
			// Blood: what a parcel's biggest drops left on the face it met,
			// running down it if it stands.
			vec3 an = abs(obj_n);
			bool lies = an.y > max(an.x, an.z);
			vec2 e = lies ? o.xz : vec2(an.x > an.z ? o.z : o.x, -o.y);
			uint seed = uint(hash(marks[i].xyz * 3.1) * 60000.0);
			float inside = -1.0;
			float thick = 0.0;
			for (int k = 0; k < 12; k++) {  // for all 48, so each is as much bigger
				vec4 g = blood_drop(seed, k * 4);
				vec2 at = g.xy * r;
				float wide = mark_info[i].x * 3.6 * g.w;
				vec2 c = blood_splash(e - at, wide, 1.0 + 0.8 * blood_rand(seed, uint(k)), 0.6, blood_hash(seed + uint(k)), texel);
				if (!lies && wide > 0.12) {
					float len = min(wide * (3.0 + 9.0 * blood_rand(seed, 30u + uint(k))), 2.5);
					float s = clamp((e.y - at.y) / len, 0.0, 1.0);
					float stem = wide * mix(0.3, 0.16, s) * (0.8 + 0.4 * noise(vec3(at, (e.y - at.y) * 5.0)));
					float x = e.x - at.x - (noise(vec3(at.x * 9.0, at.y, (e.y - at.y) * 2.2)) - 0.5) * wide * 0.9;
					float drop = wide * 0.3 - length(vec2(x, (e.y - at.y - len) * 0.7));
					inside = max(inside, max(e.y > at.y ? stem - length(vec2(x, max(e.y - at.y - len, 0.0))) : -1.0, drop));
				}
				inside = max(inside, c.x);
				thick = max(thick, c.y);
			}
			float fb = smoothstep(-texel, texel, inside);
			float dry = smoothstep(6.0, 70.0, blood_now - (mark_info[i].y - 5.0));
			float deep = smoothstep(0.0, 0.08, inside) * (0.5 + 0.5 * thick);
			col = mix(col, blood * mix(0.8, 0.4, deep) * mix(vec3(1.0), vec3(0.55, 1.3, 0.9), dry), fb * 0.97);
			rough = mix(rough, mix(0.2, 0.75, dry), fb);
			metal = mix(metal, 0.0, fb);
			shine = mix(shine, 0.14, fb);
		} else if (t == 1) {
			col = mix(col, vec3(0.035, 0.03, 0.028), f * 0.9);
			rough = mix(rough, 0.95, f);
			metal = mix(metal, 0.2, f);
		} else if (t == 3) {
			float c = step(0.45, noise(q * 6.0)) * f;
			col = mix(col, vec3(0.62, 0.62, 0.64), c);
			metal = mix(metal, 1.0, c);
			rough = mix(rough, 0.3, c);
		} else {
			float g = 1.0 - smoothstep(0.0, r, d);
			col *= 1.0 - 0.35 * f;
			// The bowl's slope faces its middle.
			bend -= (o / max(d, 0.001)) * (mark_info[i].x / r) * 6.0 * g * (1.0 - g);
			if (t == 2) {
				float line = (1.0 - smoothstep(0.0, 0.035, abs(noise(q * 2.5) - 0.5))) * f;
				col = mix(col, vec3(0.02), line);
			}
		}
	}
	SPECULAR = shine;
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * bend);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	AO = orm.r;
	// Hot steel: dull red first, then orange, white-hot last; its scale stays darker.
	vec3 h = vec3(abs(heat) * max(UV2.x, 0.0));
	vec3 hot = heat < 0.0 ? vec3(1.2, 5.0, 9.0) * pow(h, vec3(4.0, 2.4, 2.0)) : vec3(9.0, 4.2, 0.9) * pow(h, vec3(2.2, 3.2, 5.0));
	EMISSION = texture(emission_tex, UV).rgb * emission_energy + hot * orm.r * (0.4 + 6.0 * albedo.g) + rim_glow(NORMAL, VIEW, INV_VIEW_MATRIX)
		+ col * street_glow((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, world_pos.y)
		+ col * caustic_light(world_pos, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, TIME);
}
