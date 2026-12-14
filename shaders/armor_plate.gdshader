shader_type spatial;
// Mech armor plate with damage marks (spec v2 14), object space: dents and
// cracks push the subdivided surface in and tilt its normals, scorches
// darken and roughen it, chips knock the paint off to bare metal, cracks
// draw dark lines across the dent.

uniform vec3 base_color : source_color = vec3(0.32, 0.34, 0.36);
uniform float base_roughness = 0.55;
uniform float base_metallic = 0.6;
uniform int mark_count = 0;
uniform vec4 marks[32];      // xyz position, w radius
uniform vec2 mark_info[32];  // x depth (m), y type: 0 dent, 1 scorch, 2 crack, 3 chip

varying vec3 obj_pos;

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
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	for (int i = 0; i < mark_count; i++) {
		int t = int(mark_info[i].y + 0.5);
		if (t != 0 && t != 2) {
			continue;
		}
		vec3 o = v - marks[i].xyz;
		float d = length(o);
		float r = marks[i].w;
		if (d >= r) {
			continue;
		}
		float f = 1.0 - smoothstep(0.0, r, d);
		float dep = mark_info[i].x;
		VERTEX -= NORMAL * dep * f;
		// The bowl's slope faces its middle.
		n -= (o / max(d, 0.001)) * (dep / r) * 6.0 * f * (1.0 - f);
	}
	NORMAL = normalize(n);
	obj_pos = v;
}

void fragment() {
	vec3 col = base_color * (0.9 + 0.2 * noise(obj_pos * 1.3));
	float rough = base_roughness;
	float metal = base_metallic;
	for (int i = 0; i < mark_count; i++) {
		vec3 o = obj_pos - marks[i].xyz;
		float d = length(o);
		float r = marks[i].w;
		if (d > r * 1.5) {
			continue;
		}
		int t = int(mark_info[i].y + 0.5);
		vec3 q = obj_pos + marks[i].xyz * 1.7;
		float f = 1.0 - smoothstep(r * (0.4 + 0.4 * noise(q * 3.0)), r * 1.5, d);
		if (t == 1) {
			col = mix(col, vec3(0.035, 0.03, 0.028), f * 0.9);
			rough = mix(rough, 0.95, f);
			metal = mix(metal, 0.2, f);
		} else if (t == 3) {
			float c = step(0.45, noise(q * 6.0)) * f;
			col = mix(col, vec3(0.62, 0.62, 0.64), c);
			metal = mix(metal, 1.0, c);
			rough = mix(rough, 0.3, c);
		} else {
			col *= 1.0 - 0.3 * f;
			if (t == 2) {
				float line = (1.0 - smoothstep(0.0, 0.035, abs(noise(q * 2.5) - 0.5))) * f;
				col = mix(col, vec3(0.02), line);
			}
		}
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
}
