shader_type spatial;
// Monster hide with wounds. `damage` (per mesh instance, 0..1, set from its
// part's HP) opens noise-shaped wounds in object space: carapace cracks
// first, then raw wet flesh, then glowing internal fluid in the deepest
// parts. `gore` (0 Off, 0.35 Reduced, 1 Full) scales the organic layers;
// at 0 wounds show as cracked, scorched carapace only.

uniform vec3 base_color : source_color = vec3(0.15, 0.16, 0.14);
uniform float base_roughness = 0.85;
uniform float gore = 1.0;
uniform float pattern_scale = 0.22;
instance uniform float damage : hint_range(0.0, 1.0) = 0.0;
instance uniform float seed = 0.0;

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

float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	vec3 p = obj_pos * pattern_scale + vec3(seed * 7.31, seed * 3.17, seed * 5.53);
	float n = fbm(p);
	float detail = noise(p * 6.0);
	// Hide: mottled, slightly bumpy.
	vec3 col = base_color * (0.75 + 0.5 * n) * (0.9 + 0.2 * detail);
	float rough = base_roughness;
	vec3 emit = vec3(0.0);

	float d = clamp(damage, 0.0, 1.0);
	// Wound depth: positive inside a wound. fbm sits around 0.47, so the
	// threshold opens about 2% of the hide at 25% damage, 12% at half and
	// 45% at full.
	float depth = (0.18 + 0.28 * d) - n;
	float has = step(0.03, d);
	// Cracks run ahead of the wound along noise ridges.
	float ridge = abs(noise(p * 2.7 + 4.0) - 0.5);
	float crack = (1.0 - smoothstep(0.0, 0.03, ridge)) * smoothstep(-0.12, -0.02, depth) * step(0.08, d);
	col = mix(col, vec3(0.03, 0.025, 0.02), crack * 0.85);

	float open = smoothstep(0.0, 0.025, depth) * has;
	vec3 flesh = mix(vec3(0.2, 0.02, 0.015), vec3(0.34, 0.035, 0.025), detail);
	vec3 scorch = vec3(0.05, 0.045, 0.04) * (0.8 + 0.4 * detail);
	vec3 inner = mix(scorch, flesh, gore);
	// Dark rim around each wound.
	float rim = smoothstep(-0.05, 0.0, depth) * (1.0 - open) * has;
	col = mix(col, vec3(0.06, 0.015, 0.012) * mix(0.6, 1.0, gore), rim * 0.8);
	col = mix(col, inner, open);
	rough = mix(rough, mix(0.7, 0.22, gore), open);
	// Glowing fluid: thin veins in the open flesh of badly hurt parts, and
	// small pools in the deepest pockets.
	float vein = 1.0 - smoothstep(0.0, 0.035, abs(noise(p * 3.1 + 7.0) - 0.5));
	float glow = clamp(vein * smoothstep(0.45, 0.9, d) + smoothstep(0.15, 0.19, depth), 0.0, 1.0) * open * gore;
	emit = vec3(1.0, 0.3, 0.05) * glow * (0.8 + 0.6 * detail);
	col = mix(col, vec3(0.8, 0.25, 0.04), glow * 0.4);

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = mix(0.3, 0.6, open * gore);
	EMISSION = emit;
}
