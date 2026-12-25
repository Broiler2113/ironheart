shader_type spatial;
// Mech armor on its real texture set (albedo, normal, ORM, emission) tinted by
// the paint; a gun's muzzle glows with its heat. Damage marks (spec v2 14) are
// in object space: dents and cracks darken the surface and tilt it toward the
// bowl's middle, scorches darken and roughen it, chips knock the paint off to
// bare metal, cracks draw dark lines.

#include "res://shaders/rim_light.gdshaderinc"
#include "res://shaders/caustics.gdshaderinc"

global uniform float weather_wetness;

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D emission_tex : source_color, hint_default_black, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(1.0);
uniform float emission_energy = 1.0;
instance uniform float heat = 0.0;  // how hot the piece is, 1 at most, where its second UV set says; below 0 a plasma coil's blue
uniform int mark_count = 0;
uniform vec4 marks[32];      // xyz position, w radius
uniform vec2 mark_info[32];  // x depth (m), y type: 0 dent, 1 scorch, 2 crack, 3 chip, 5 blood

varying vec3 obj_pos;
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
	for (int i = 0; i < mark_count; i++) {
		vec3 o = obj_pos - marks[i].xyz;
		float d = length(o);
		float r = marks[i].w;
		int t = int(mark_info[i].y + 0.5);
		if (d > r * (t == 5 ? 4.5 : 1.5)) {
			continue;
		}
		vec3 q = obj_pos + marks[i].xyz * 1.7;
		float f = 1.0 - smoothstep(r * (0.4 + 0.4 * noise(q * 3.0)), r * 1.5, d);
		if (t == 5) {
			// Blood: a wet splash whose runs stretch down the plate, thinning as they go.
			vec3 ob = vec3(o.x * (1.0 + 2.5 * step(o.y, 0.0) * noise(vec3(q.x * 9.0, 0.0, q.z * 9.0))), max(o.y, 0.0) + min(o.y, 0.0) * 0.3, o.z);
			float fb = 1.0 - smoothstep(r * (0.35 + 0.4 * noise(q * 5.0)), r * 1.2, length(ob));
			col = mix(col, vec3(0.2, 0.012, 0.01), fb * 0.9);
			rough = mix(rough, 0.1, fb);
			metal = mix(metal, 0.0, fb);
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
