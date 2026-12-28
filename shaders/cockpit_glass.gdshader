shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

// Windshield layer (spec 7.2), driven by GlassState through the Cockpit:
// star cracks, dirt / dust films, what sticks to it (GlassFilm's picture of
// blood, acid and mud, as thick as it lies: thin it lets red light through,
// thick none, and each drop is a lens; blood darkens from fresh to dried along
// its FluidProfile), the wiper blade while it sweeps and a reflection of the
// interior light. UV (0,0) is the top left as seen from the seat.

uniform vec4 cracks[8];  // uv.x, uv.y, size, seed
uniform int crack_count = 0;
uniform float dirt = 0.0;
uniform float dust = 0.0;
uniform float wet = 0.0;
uniform float frost = 0.0;
uniform float wipe = -1.0;
uniform float daylight = 1.0;  // how lit what sticks to the glass is
uniform float marks = 1.0;  // and its scratches, which only the day shows
uniform vec3 light_color = vec3(0.75, 0.85, 1.0);
uniform float light_energy = 0.6;
instance uniform float aspect = 2.5;  // the pane's width over its height
instance uniform float tall = 1.9;  // its height (m)
instance uniform float pane = 0.0;  // which one it is
uniform float in_front = 1.0;  // Cockpit.IN_FRONT
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D scratch_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D frost_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D rain_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D crack_tex : hint_default_black, filter_linear_mipmap;  // 2x1 atlas
uniform bool has_glass_maps = false;
uniform sampler2DArray film : hint_default_black, filter_linear, repeat_disable;  // glass_film.glsl
uniform float now = 0.0;  // its clock
uniform vec3 blood_fresh : source_color;
uniform vec3 blood_venous : source_color;
uniform vec3 blood_dried : source_color;
uniform float venous_time = 4.0;
uniform float dry_time = 60.0;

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

// Dirt thrown against the glass: crumbs, one at most in a cell of p.
float crumbs(vec2 p, float share) {
	p += (noise(p * 3.1) - 0.5) * 0.35;  // none is round
	vec2 g = floor(p);
	vec2 off = fract(p) - 0.5 - (vec2(hash(g + 3.1), hash(g + 7.7)) - 0.5) * 0.5;
	float big = hash(g + 1.7);
	float r = 0.07 + 0.3 * big * big;
	return step(hash(g), share) * (1.0 - smoothstep(r * 0.6, r, length(off)));
}

// Lays a film over what is on the glass already.
void over(inout vec4 dst, vec3 col, float a) {
	float sum = a + dst.a * (1.0 - a);
	dst.rgb = mix(dst.rgb * dst.a, col, a) / max(sum, 0.0001);
	dst.a = sum;
}

// How thick it lies there, the trail behind a run thinned out.
float film_high(vec3 at, float gone) {
	float x = textureLod(film, at, 0.0).x;
	return smoothstep(0.35, 1.0, x) * 0.5 + max(x - 1.0, 0.0) * (1.0 - 0.75 * gone);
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
		blade = (1.0 - smoothstep(0.008, 0.016, abs(q.x * dir.y - q.y * dir.x))) * step(0.1, along) * step(along, max(1.7, length(vec2(aspect * 0.5, 1.08))));  // glass_film.glsl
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
		float thick = dirt * smoothstep(0.25, 0.7, fbm(p * 3.0 + 5.3));  // it comes in sprays, not as a sheet
		float mud = max(crumbs(p * 38.0, thick * 0.4), crumbs(p * 95.0 + 9.0, thick * 0.7)) * keep;
		over(c, vec3(0.07, 0.05, 0.03) * (0.5 + noise(p * 60.0)), mud * 0.9);
	}
	float gore = 0.0;  // the glass's own marks hardly show on it
	c.rgb *= daylight;
	vec3 at = vec3(uv, pane);
	vec4 f = texture(film, at);
	// Only on glass one can see out through, not where it lies on the frame.
	vec4 out_there = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	if (max(f.x, f.z) > 0.01 && (out_there.w <= 0.0 || -out_there.z / out_there.w > 3.2)) {
		vec2 texel = 1.0 / vec2(textureSize(film, 0).xy);
		vec4 own = texelFetch(film, ivec3(ivec2(uv / texel), int(pane)), 0);
		vec2 m = uv * vec2(aspect, 1.0) * tall;  // m
		float run = step(3.5, own.w);
		float kind = own.w - 4.0 * run;
		float age = max(now - own.y, 0.0);
		// The head of a run is thick; behind it a trail thins out and breaks up.
		float gone = run * (1.0 - exp(-age * 5.0));
		float narrow = gone * (0.18 + 0.42 * smoothstep(0.3, 0.75, noise(m * vec2(30.0, 13.0))));
		vec2 step_by = texel * 1.5;
		vec2 slope = vec2(film_high(at + vec3(step_by.x, 0.0, 0.0), gone) - film_high(at - vec3(step_by.x, 0.0, 0.0), gone),
			film_high(at + vec3(0.0, step_by.y, 0.0), gone) - film_high(at - vec3(0.0, step_by.y, 0.0), gone));
		vec2 rises = vec2(texture(film, at + vec3(texel.x, 0.0, 0.0)).x - texture(film, at - vec3(texel.x, 0.0, 0.0)).x,
			texture(film, at + vec3(0.0, texel.y, 0.0)).x - texture(film, at - vec3(0.0, texel.y, 0.0)).x) * 0.5;
		float soft = clamp(length(rises) * length(dFdx(uv / texel)), 0.03, 0.4);  // a pixel's worth
		float lies = smoothstep(0.5 - soft, 0.5 + soft, f.x - narrow);
		float dry = clamp((age - venous_time) / dry_time, 0.0, 1.0);
		float deep = 0.2 + 0.5 * smoothstep(0.5, 0.72, f.x - narrow) + max(f.x - 1.0, 0.0) * mix(0.8, 0.3, max(gone, 1.0 - exp(-age * 0.5)));
		deep += run * (1.0 - gone) * 1.6 * smoothstep(0.5, 0.95, f.x);  // a run is as thick as it is wide
		deep = mix(deep, 1.1 + 1.6 * exp(-pow((f.x - 0.75) * 5.0, 2.0)), dry * dry) * lies;  // it dries to a crust, thickest at its rim
		float smear = f.z * (0.6 + 0.4 * noise(vec2(length(q) * 190.0, ang * 4.0)));
		vec3 takes = kind < 0.5 ? vec3(3.7, 7.8, 8.4) : (kind < 1.5 ? vec3(1.9, 1.5, 7.0) : vec3(6.0, 6.5, 7.5));  // of each colour, per unit of depth
		vec3 own_color = kind < 0.5 ? blood_at(age) : (kind < 1.5 ? vec3(0.17, 0.2, 0.012) : vec3(0.07, 0.05, 0.03) * (0.5 + noise(m * 32.0)));
		vec3 through = exp(-(takes * deep + vec3(1.7, 2.6, 2.8) * smear));
		vec3 behind = textureLod(screen, SCREEN_UV - slope * 0.045 * (1.0 - dry), 0.0).rgb;
		float least = min(through.g, min(through.r, through.b));
		vec3 col = own_color * daylight * (1.0 - through.r) * 0.6 + behind * (through - least);
		float a = 1.0 - least;
		// A lens turns the sky over: its lower edge is lit, its upper one dark.
		col += behind * mix(0.16, 0.05, smoothstep(0.6, 2.5, deep)) * clamp(slope.y, 0.0, 1.0) * lies * (1.0 - dry) * vec3(1.0, 0.24, 0.2);
		// It is wet, and its skin is never even: where that leans to the sky it
		// glints, here a point, there a thread, never a whole edge.
		vec2 skin = vec2(noise(m * 31.0), noise(m * 31.0 + 17.3)) + 0.5 * vec2(noise(m * 83.0), noise(m * 83.0 + 5.1)) - 0.75;
		vec2 lean = slope * 0.7 + skin * smoothstep(0.4, 1.1, deep);
		float glint = smoothstep(0.42, 0.7, lean.y) * smoothstep(0.35, 0.1, abs(lean.x - 0.12));
		col += daylight * light_color * (glint * 0.3 + smoothstep(0.0, 0.5, lean.y) * 0.012) * smoothstep(0.5, 0.8, deep) * lies * (1.0 - dry);
		over(c, col / max(a, 0.001), a);
		gore = lies;
	}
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
		over(c, vec3(0.84, 0.88, 0.92) * marks, sc * (0.05 + light_energy * 0.12) * (1.0 - 0.8 * gore));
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
	// Interior light reflected near the top of the glass.
	float refl = exp(-dot((uv - vec2(0.5, 0.1)) * vec2(aspect * 0.6, 2.4), (uv - vec2(0.5, 0.1)) * vec2(aspect * 0.6, 2.4))) * light_energy * 0.16 * (1.0 - 0.7 * gore);
	c.rgb += light_color * refl;
	c.a = max(c.a, refl);
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
