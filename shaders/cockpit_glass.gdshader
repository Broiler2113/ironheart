shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

// Windshield layer (spec 7.2), driven by GlassState through the Cockpit:
// star cracks, acid / dirt / dust films, blood splats (sourced shapes that
// run down the glass and darken from fresh to dried along the blood
// FluidProfile), blood smeared by the wiper (a sourced smear in polar
// coordinates around its pivot), the wiper blade while it sweeps, heat shimmer when overheated, a
// reflection of the interior light and speed lines at high speed (spec v2
// 7.1: streaks rushing out from the screen centre). UV (0,0) is the top left as seen
// from the seat.

uniform vec4 cracks[8];  // uv.x, uv.y, size, seed
uniform int crack_count = 0;
uniform float blood = 0.0;
uniform float acid = 0.0;
uniform float dirt = 0.0;
uniform float dust = 0.0;
uniform float streaks = 0.0;
uniform float wet = 0.0;
uniform float frost = 0.0;
uniform float residue = 0.35;
uniform float wipe = -1.0;
uniform float heat = 0.0;
uniform float speed_lines = 0.0;
uniform float daylight = 1.0;  // how lit what sticks to the glass is
uniform vec3 light_color = vec3(0.75, 0.85, 1.0);
uniform float light_energy = 0.6;
uniform float aspect = 2.5;
uniform float in_front = 1.0;  // Cockpit.IN_FRONT
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform sampler2D scratch_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D frost_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D rain_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D crack_tex : hint_default_black, filter_linear_mipmap;  // 2x1 atlas
uniform bool has_glass_maps = false;
uniform vec4 splats[16];  // uv.x, uv.y, size (UV height), atlas cell
uniform float splat_age[16];
uniform int splat_count = 0;
uniform sampler2D splat_tex : hint_default_black, filter_linear_mipmap;  // 4x4 atlas
uniform sampler2D run_tex : hint_default_black, filter_linear_mipmap;
uniform sampler2D smear_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec3 blood_fresh : source_color = vec3(0.48, 0.04, 0.03);
uniform vec3 blood_venous : source_color = vec3(0.25, 0.02, 0.02);
uniform vec3 blood_dried : source_color = vec3(0.16, 0.065, 0.04);
uniform float venous_time = 4.0;
uniform float dry_time = 60.0;
// A run reaches RUN_LEN splat sizes below its splat after RUN_TIME seconds.
const float RUN_TIME = 8.0;
const float RUN_LEN = 3.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

// A crack: one of two photographed impacts (Keith333's broken glass, crack
// lines cut by tools/fetch_vfx.py), turned and sized by its seed.
float crack(vec2 uv, vec4 c) {
	vec2 d = (uv - c.xy) * vec2(aspect, 1.0);
	float len = 0.12 + 0.5 * c.z;
	if (length(d) > len) {
		return 0.0;
	}
	float a = c.w * 6.28318;
	vec2 q = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * d / len;
	vec2 t = (q * 0.5 + 0.5) * vec2(0.5, 1.0) + vec2(step(0.5, fract(c.w * 7.0)) * 0.5, 0.0);
	return texture(crack_tex, t).r;
}

vec3 blood_at(float age) {
	if (age < venous_time) {
		return mix(blood_fresh, blood_venous, age / venous_time);
	}
	return mix(blood_venous, blood_dried, clamp((age - venous_time) / dry_time, 0.0, 1.0));
}

// Lays a film over what is on the glass already.
void over(inout vec4 dst, vec3 col, float a) {
	float sum = a + dst.a * (1.0 - a);
	dst.rgb = mix(dst.rgb * dst.a, col, a) / max(sum, 0.0001);
	dst.a = sum;
}

void vertex() {
	Z_CLIP_SCALE = in_front;
}

void fragment() {
	vec2 uv = UV;
	vec2 p = uv * vec2(aspect, 1.0);
	// Wiper: pivot under the bottom centre, sweeps right to left and back.
	vec2 q = vec2((uv.x - 0.5) * aspect, 1.08 - uv.y);
	float ang = atan(q.y, q.x);
	float keep = 1.0;
	float blade = 0.0;
	if (wipe >= 0.0) {
		float t = wipe < 0.5 ? wipe * 2.0 : 2.0 - wipe * 2.0;
		float theta = t * 3.14159;
		keep = wipe < 0.5 ? step(theta, ang) : 0.0;
		vec2 dir = vec2(cos(theta), sin(theta));
		float along = dot(q, dir);
		blade = (1.0 - smoothstep(0.008, 0.016, abs(q.x * dir.y - q.y * dir.x))) * step(0.1, along) * step(along, 1.7);
	}
	vec4 c = vec4(0.6, 0.72, 0.78, 0.012);  // more of it milks the blacks outside
	float edge = max(abs(uv.x - 0.5) * 2.0, abs(uv.y - 0.5) * 2.0);
	over(c, vec3(0.02, 0.022, 0.02), smoothstep(0.86, 0.99, edge) * (0.35 + 0.35 * noise(p * 22.0)));  // grime along the frame
	// Films, each skipped while its amount is zero (uniform branches cost
	// nothing; the noise behind them is most of this shader).
	if (dust > 0.001) {
		float haze = dust * keep * (0.6 + 0.4 * fbm(p * 10.0)) * (0.75 + 0.25 * noise(vec2(p.x * 60.0, p.y * 2.0)));
		over(c, vec3(0.3, 0.24, 0.17), haze * 0.5);
	}
	if (dirt > 0.001) {
		float mud = smoothstep(1.0 - dirt * 0.75, 1.08 - dirt * 0.75, fbm(p * 5.0 + 5.3)) * keep;
		over(c, vec3(0.08, 0.055, 0.03), mud * 0.65);
	}
	float resid = streaks + (1.0 - keep) * blood * residue;
	if (resid > 0.001) {
		float sm = texture(smear_tex, vec2(length(q) / 1.7, ang / 3.14159)).r;
		over(c, blood_dried, clamp(resid, 0.0, 1.0) * smoothstep(0.15, 0.7, sm) * 0.6);
	}
	if (acid > 0.001) {
		float am = smoothstep(1.0 - acid * 0.8, 1.06 - acid * 0.8, fbm(p * 3.5 + 11.7)) * keep;
		over(c, vec3(0.1, 0.42, 0.012), am * 0.6);
	}
	for (int i = 0; i < splat_count; i++) {
		vec4 s = splats[i];
		vec2 d = (uv - s.xy) * vec2(aspect, 1.0) / s.z;
		if (abs(d.x) > 0.5 || d.y < -0.5 || d.y > 0.8 + RUN_LEN) {
			continue;
		}
		float age = splat_age[i];
		float m = 0.0;
		if (d.y < 0.5) {
			vec2 cell = vec2(mod(s.w, 4.0), floor(s.w / 4.0));
			m = texture(splat_tex, (cell + d + 0.5) * 0.25).r;
		}
		// Two drips per splat, each a narrow strip of the sourced run that
		// slides further down as the splat ages.
		for (int k = 0; k < 2; k++) {
			float hk = hash(s.xy + float(k) * 3.7);
			float w = 0.04 + 0.05 * hk;
			float dx = d.x - (hk - 0.5) * 0.5;
			float len = RUN_LEN * clamp(age / RUN_TIME, 0.0, 1.0) * (0.25 + 0.75 * hash(s.yx + float(k) * 1.3));
			if (abs(dx) < w && d.y > 0.0 && d.y < len) {
				float r = texture(run_tex, vec2(dx / (2.0 * w) + 0.5, 0.1 + 0.8 * d.y / RUN_LEN)).r;
				m = max(m, r * (1.0 - smoothstep(len * 0.8, len, d.y)));
			}
		}
		// Thin film glows red against the light, thick blood goes dark.
		over(c, blood_at(age) * mix(1.0, 0.35, smoothstep(0.5, 1.0, m)), smoothstep(0.08, 0.35, m) * keep * 0.94);
	}
	c.rgb *= daylight;
	if (wet > 0.001) {
		// Rain: small beads that flip the view behind them, and a few runs
		// sliding down.
		vec2 g = p * vec2(80.0, 56.0);
		vec2 cell = floor(g);
		vec2 off = fract(g) - 0.5 + (vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5) * 0.4;
		float size = 0.1 + 0.16 * hash(cell + 1.3);
		float bead = step(0.62, hash(cell)) * (1.0 - smoothstep(size * 0.6, size, length(off)));
		float lane = floor(p.x * 60.0);
		float run = step(0.93, hash(vec2(lane, 7.0))) * (1.0 - smoothstep(0.15, 0.45, abs(fract(p.x * 60.0) - 0.5)))
			* smoothstep(0.55, 1.0, fract(p.y * 1.2 + TIME * (0.25 + 0.3 * hash(vec2(lane, 2.0)))));
		vec2 tex_off = vec2(0.0);
		float tex_drop = 0.0;
		if (has_glass_maps) {
			vec3 rn = texture(rain_normal_tex, uv * vec2(2.0, 1.4) + vec2(0.0, -TIME * 0.14)).rgb * 2.0 - 1.0;
			tex_off = rn.xy * 0.015;
			tex_drop = clamp(length(rn.xy) * 1.6, 0.0, 0.85);
		}
		float m = clamp(bead + run * 0.7 + tex_drop * 0.45, 0.0, 1.0) * wet * keep;
		if (m > 0.001) {
			vec3 refr = textureLod(screen, SCREEN_UV - off * 0.03 + tex_off, 0.0).rgb;
			over(c, refr * 1.1 + 0.02, m * 0.8);
		}
	}
	if (frost > 0.001) {
		float fm = has_glass_maps ? texture(frost_tex, uv).r : 0.0;
		float f = smoothstep(1.0 - frost, 1.15 - frost, edge * 0.75 + fbm(p * 7.0) * 0.45 + fm * 0.45);
		over(c, vec3(0.86, 0.92, 0.97) * daylight, f * 0.75);
	}
	if (has_glass_maps) {
		float sc = texture(scratch_tex, uv).r;
		over(c, vec3(0.84, 0.88, 0.92) * daylight, sc * (0.05 + light_energy * 0.12));
	}
	// Cracks.
	float k = 0.0;
	for (int i = 0; i < 8; i++) {
		if (i >= crack_count) {
			break;
		}
		k = max(k, crack(uv, cracks[i]));
	}
	over(c, vec3(0.9, 0.95, 1.0) * daylight, k * 0.75);
	over(c, vec3(0.03, 0.03, 0.035), blade * 0.95);
	if (speed_lines > 0.001) {
		vec2 s = (SCREEN_UV - 0.5) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0);
		float r = length(s);
		float lanes = atan(s.y, s.x) / 6.28318 * 140.0;
		float h = hash(vec2(floor(lanes), 3.7));
		float thin = 1.0 - smoothstep(0.08, 0.3, abs(fract(lanes) - 0.5) * 2.0);
		float run = fract(r * 1.3 - TIME * (1.6 + 1.6 * h) + h * 9.0);
		float dash = smoothstep(0.0, 0.06, run) * (1.0 - smoothstep(0.18, 0.32, run));
		float lit = step(1.0 - 0.15 - 0.5 * speed_lines, h);
		over(c, vec3(0.92, 0.96, 1.0), thin * dash * lit * smoothstep(0.2, 0.6, r) * speed_lines * 0.4);
	}
	// Interior light reflected near the top of the glass.
	float refl = exp(-dot((uv - vec2(0.5, 0.1)) * vec2(aspect * 0.6, 2.4), (uv - vec2(0.5, 0.1)) * vec2(aspect * 0.6, 2.4))) * light_energy * 0.16;
	c.rgb += light_color * refl;
	c.a = max(c.a, refl);
	if (heat > 0.001) {
		vec2 o = vec2(noise(p * 9.0 + vec2(0.0, TIME * 3.0)), noise(p * 9.0 + vec2(7.0, TIME * 2.5))) - 0.5;
		vec3 behind = textureLod(screen, SCREEN_UV + o * 0.014 * heat, 0.0).rgb;
		behind += vec3(0.1, 0.035, 0.0) * heat * smoothstep(0.3, 1.0, uv.y);
		ALBEDO = mix(behind, c.rgb, c.a);
		ALPHA = 1.0;
	} else {
		ALBEDO = c.rgb;
		ALPHA = c.a;
	}
}
