shader_type spatial;
// Monster hide with wounds. `damage` (per mesh instance, 0..1, set from its
// part's HP) opens noise-shaped wounds in object space: carapace cracks
// first, then raw wet flesh, then glowing internal fluid in the deepest
// parts. `gore` (0 Off, 0.35 Reduced, 1 Full) scales the organic layers;
// at 0 wounds show as cracked, scorched carapace only. Damage marks
// (spec v2 14, object space) open wounds where hits landed (type 4) or
// char the hide (type 1).

uniform vec3 base_color : source_color = vec3(0.15, 0.16, 0.14);
uniform float base_roughness = 0.85;
uniform float gore = 1.0;
uniform float pattern_scale = 0.22;
uniform sampler2D skin_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D skin_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D skin_orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_skin_tex = false;
uniform float skin_uv_scale = 0.16;
// Thermal vision (module): the body glows hot.
uniform float thermal = 0.0;
instance uniform float damage : hint_range(0.0, 1.0) = 0.0;
instance uniform float seed = 0.0;
uniform int mark_count = 0;
uniform vec4 marks[32];      // xyz position, w radius
uniform vec2 mark_info[32];  // x depth, y type

varying vec3 obj_pos;
varying vec3 obj_nrm;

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

vec4 tri_sample(sampler2D tex, vec3 pos, vec3 blend) {
	return texture(tex, pos.zy * skin_uv_scale) * blend.x
		+ texture(tex, pos.xz * skin_uv_scale) * blend.y
		+ texture(tex, pos.xy * skin_uv_scale) * blend.z;
}

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = normalize(NORMAL);
}

void fragment() {
	vec3 p = obj_pos * pattern_scale + vec3(seed * 7.31, seed * 3.17, seed * 5.53);
	float n = fbm(p);
	float detail = noise(p * 6.0);
	// Hide: real triplanar PBR organic skin/scales/chitin blended with procedural mottling.
	vec3 col = base_color * (0.75 + 0.5 * n) * (0.9 + 0.2 * detail);
	float rough = base_roughness;
	if (has_skin_tex) {
		vec3 blend = pow(abs(obj_nrm), vec3(4.0));
		blend /= max(blend.x + blend.y + blend.z, 0.0001);
		vec3 alb_t = tri_sample(skin_albedo_tex, obj_pos, blend).rgb;
		vec3 nrm_t = tri_sample(skin_normal_tex, obj_pos, blend).rgb;
		vec3 orm_t = tri_sample(skin_orm_tex, obj_pos, blend).rgb;
		col = mix(col, base_color * (0.45 + 1.35 * alb_t), 0.78);
		rough = clamp(mix(base_roughness * 0.55, 0.96, orm_t.g), 0.18, 0.98);
		AO = mix(1.0, orm_t.r, 0.7);
		NORMAL_MAP = nrm_t;
		NORMAL_MAP_DEPTH = 1.15;
	}
	vec3 emit = vec3(0.0);

	// Marks: the deepest wound opening here, and how charred it is.
	float mark_open = 0.0;
	float charred = 0.0;
	for (int i = 0; i < mark_count; i++) {
		float md = distance(obj_pos, marks[i].xyz);
		float r = marks[i].w;
		if (md > r * 1.4) {
			continue;
		}
		float f = 1.0 - smoothstep(r * (0.3 + 0.5 * noise(obj_pos * 0.9 + marks[i].xyz)), r * 1.4, md);
		if (int(mark_info[i].y + 0.5) == 1) {
			charred = max(charred, f);
		} else {
			mark_open = max(mark_open, f * mark_info[i].x);
		}
	}
	col = mix(col, vec3(0.03, 0.025, 0.02) * (0.7 + 0.6 * detail), charred * 0.85);
	rough = mix(rough, 0.95, charred);

	float d = clamp(damage, 0.0, 1.0);
	// Wound depth: positive inside a wound. fbm sits around 0.47, so the
	// threshold opens about 2% of the hide at 25% damage, 12% at half and
	// 45% at full.
	float hp_depth = (0.18 + 0.28 * d) - n;
	float depth = hp_depth + mark_open;
	float has = max(step(0.03, d), step(0.01, mark_open));
	// Cracks run ahead of the wound along noise ridges.
	float ridge = abs(noise(p * 2.7 + 4.0) - 0.5);
	float crack = (1.0 - smoothstep(0.0, 0.03, ridge)) * smoothstep(-0.12, -0.02, depth) * max(step(0.08, d), step(0.01, mark_open));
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
	float glow = clamp(vein * smoothstep(0.45, 0.9, d) + smoothstep(0.15, 0.19, hp_depth), 0.0, 1.0) * open * gore;
	emit = vec3(1.0, 0.3, 0.05) * glow * (0.8 + 0.6 * detail);
	col = mix(col, vec3(0.8, 0.25, 0.04), glow * 0.4);

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = mix(0.3, 0.6, open * gore);
	EMISSION = emit + vec3(0.9, 0.38, 0.1) * thermal * (0.18 + 0.22 * detail);
}
