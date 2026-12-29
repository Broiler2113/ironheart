shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

#include "wiper.gdshaderinc"

// The windows (spec 7.2, v2.5 chapter 2), one pass, driven by GlassState
// through the Cockpit. From the outside in: what has settled on them (dust,
// dirt, soot, snow, the wiper's smears, frost ferns), what sticks to them
// (GlassFilm's picture of blood, acid, mud and oil, as thick as it lies: thin
// it lets red light through, thick none, and each drop is a lens; blood darkens
// from fresh to dried along its FluidProfile), rain, scratches, etching and
// cracks, and the fog and the cabin's light on the inside. Every pattern is a
// photograph (tools/derive_glass.py); the code only says how much of it shows.
// UV (0,0) is the top left as seen from the seat.

uniform vec4 cracks[8];  // uv.x, uv.y, size, the pane + a seed
uniform int crack_count = 0;
uniform vec4 etches[12];
uniform int etch_count = 0;
uniform vec3 coats[6];  // GlassState.Coat; x where no blade comes, y ahead of the blade, z behind it
uniform float frost = 0.0;
uniform float fog = 0.0;
uniform float scratched = 0.0;
uniform float density = 1.0;  // GlassState.density
uniform float stroke = -1.0;  // how far round the blades are, below 0 at rest
uniform float homeward = 0.0;  // 1 on the way back
uniform vec4 web = vec4(0.0);  // the last blow's stress: uv.x, uv.y, size, the pane
uniform float web_left = 0.0;
uniform float refraction = 1.0;  // the governor's: how finely drops and cracks bend the view
uniform float wear = 1.0;  // and how many layers of drops and frost there are
uniform float dim = 0.0;  // the polarised glass darkens against the glare
uniform float white = 0.0;  // a blast right beside it
uniform float rinse = 0.0;  // the washer's water still runs
uniform float slid = 0.0;  // m the rain has run down
uniform float runs = 1.0;  // and how much of it runs: the air holds it up at speed
uniform vec3 dust_color : source_color = vec3(0.42, 0.35, 0.26);
uniform float daylight = 1.0;  // how lit what sticks to the glass is
uniform float marks = 1.0;  // and its scratches, which only the day shows
uniform vec3 light_color = vec3(0.75, 0.85, 1.0);
uniform float light_energy = 0.6;
instance uniform float aspect = 2.5;  // the pane's width over its height
instance uniform float tall = 1.9;  // its height (m)
instance uniform float pane = 0.0;  // which one it is
instance uniform float arms = 3.0;  // its wipers (GlassFilm.Arms)
uniform float in_front = 1.0;  // Cockpit.IN_FRONT
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D frost_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D drops_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D drops_when : hint_default_black, filter_nearest, repeat_enable;
uniform sampler2D grime_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D wear_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cracks_tex : hint_default_black, filter_linear_mipmap;  // 2x1 atlas
uniform sampler2DArray film : hint_default_black, filter_linear, repeat_disable;  // glass_film.glsl
uniform float now = 0.0;  // its clock
uniform vec3 blood_fresh : source_color;
uniform vec3 blood_venous : source_color;
uniform vec3 blood_dried : source_color;
uniform float venous_time = 4.0;
uniform float dry_time = 60.0;

const int WATER = 0;
const int SNOW = 1;
const int DUST = 2;
const int DIRT = 3;
const int SOOT = 4;
const int SMEAR = 5;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// A crack: one of two photographed impacts (Keith333's broken glass, crack
// lines cut by tools/fetch_vfx.py), turned and sized by its seed.
vec3 crack(vec2 uv, vec4 c, float soft) {  // its line, and which way the glass beside it leans
	if (floor(c.w) != pane) {
		return vec3(0.0);
	}
	vec2 d = (uv - c.xy) * vec2(aspect, 1.0);
	float len = 0.12 + 0.5 * c.z;
	if (length(d) > len) {
		return vec3(0.0);
	}
	float a = c.w * 6.28318;
	vec2 q = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * d / len;
	vec2 t = (q * 0.5 + 0.5) * vec2(0.5, 1.0) + vec2(step(0.5, fract(c.w * 7.0)) * 0.5, 0.0);
	vec2 e = vec2(0.006, 0.0);
	vec2 lean = vec2(textureLod(cracks_tex, t + e.xy, 2.5 + soft).r - textureLod(cracks_tex, t - e.xy, 2.5 + soft).r,
		textureLod(cracks_tex, t + e.yx * 2.0, 2.5 + soft).r - textureLod(cracks_tex, t - e.yx * 2.0, 2.5 + soft).r);
	return vec3(soft > 0.0 ? textureLod(cracks_tex, t, soft).r : texture(cracks_tex, t).r, lean);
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

// How thick it lies there, the trail behind a run thinned out.
float film_high(vec3 at, float gone) {
	float x = textureLod(film, at, 0.0).x;
	return smoothstep(0.35, 1.0, x) * 0.5 + max(x - 1.0, 0.0) * (1.0 - 0.75 * gone);
}

// How much of a coat lies here. `where`: x in a blade's way, y it has passed.
float lies(int coat, vec2 where) {
	vec3 c = coats[coat];
	return mix(c.x, mix(c.y, c.z, where.y), where.x);
}

// Frost creeps in from an edge `far` m away, `along` m down it: its ferns, and
// the rime behind them. Nowhere does it come equally far.
vec2 ferns(float along, float far, float reach) {
	reach *= 0.55 + 0.9 * textureLod(grime_tex, vec2(along * 0.23, 0.37), 5.5).a;
	if (far > min(reach * 1.3, 0.99)) {
		return vec2(0.0);
	}
	far = max(abs(far), 0.005);  // the picture wraps
	vec3 f = texture(frost_tex, vec2(along * 0.5, far)).rgb;
	vec3 e = wear < 0.4 ? vec3(1.0, 0.0, 0.0) : texture(frost_tex, vec2(along * 1.13 + 0.4, min(far * 2.1, 0.99))).rgb;  // small ones between them
	float x = max(smoothstep(0.0, 0.04, reach - f.r) * f.g, smoothstep(0.0, 0.04, reach * 1.3 - e.r) * e.g * 0.8);
	return vec2(x, smoothstep(0.0, 0.3, reach * 0.9 - far + (f.b - 0.5) * 0.25));
}

// A layer of rain drops: how they lean, how thick.
vec3 rain_drops(vec2 m, float much, float turn) {
	vec4 d = texture(drops_tex, m);
	float when = fract(texture(drops_when, m).b + now * 0.023 + turn);  // each falls when its turn comes, and is gone one day
	return vec3((d.rg * 2.0 - 1.0), d.a) * step(when, much);
}

// Runs: one a lane at most, its head a drop, behind it a thread that thins out.
vec3 rain_runs(vec2 m, float much) {
	const float LANE = 0.085;
	float lane = floor(m.x / LANE);
	float own = hash(vec2(lane, 4.0 + pane));
	if (own > much) {
		return vec3(0.0);
	}
	float down = slid * (0.55 + 0.9 * hash(vec2(lane, 9.0)));
	down += 0.05 * sin(down * 11.0 + own * 40.0);  // it sticks, then lets go
	float span = tall * (1.3 + own);
	float behind = fract((down - m.y) / span + own * 7.0) * span;  // m above its head
	float x = (lane + 0.5) * LANE + 0.016 * sin(m.y * 9.0 + own * 30.0) + 0.007 * sin(m.y * 31.0 + own * 11.0);
	float big = 0.006 + 0.007 * hash(vec2(lane, 2.0));
	float dx = m.x - x;
	float head = max(span - behind, 0.0);  // m below it: the front of the drop
	vec2 q = vec2(dx, behind < span * 0.5 ? -behind * 0.45 : head) / big;
	float r = dot(q, q);
	if (r < 1.0) {
		return vec3(-q, 1.0);
	}
	float thin = big * 0.55 * exp(-behind * 2.2);
	float t = dx / max(thin, 0.0005);
	return behind < span * 0.5 && abs(t) < 1.0 ? vec3(-t * 0.8, 0.0, (1.0 - t * t) * 0.8) : vec3(0.0);
}

void vertex() {
	Z_CLIP_SCALE = in_front;
}

void fragment() {
	vec2 uv = UV;
	vec2 p = uv * vec2(aspect, 1.0);
	vec2 m = p * tall;  // m from the top left
	vec4 grime = texture(grime_tex, m * 0.62);
	vec4 fine = texture(grime_tex, m * 1.9 + 0.37);
	// The wipers: whether a blade comes by here, has passed, and where on its way this is.
	vec2 where = vec2(0.0);
	vec2 arc = vec2(0.0);  // m along its way, m from its axle
	for (int i = 0; i < 2; i++) {
		if (wiper_has(arms, i)) {
			vec2 w = wiper_polar(uv, aspect, arms, i);
			float reach = wiper_reach(aspect, arms);
			if (w.x < 1.0 && w.y < reach) {
				where.x = max(where.x, smoothstep(0.0, 0.012, reach - w.y + (fine.b - 0.5) * 0.016));
				where.y = max(where.y, stroke >= 0.0 && (homeward > 0.5 ? w.x > stroke : w.x < stroke) ? 1.0 : 0.0);
				arc = vec2(w.x * wiper_most(aspect, arms) * w.y, w.y + 3.3 * float(i)) * tall;
			}
		}
	}
	vec4 c = vec4(0.6, 0.72, 0.78, 0.012);  // more of it milks the blacks outside
	float edge = max(abs(uv.x - 0.5) * 2.0, abs(uv.y - 0.5) * 2.0);
	over(c, vec3(0.02, 0.022, 0.02), smoothstep(0.86, 0.99, edge) * (0.35 + 0.35 * fine.r));  // grime along the frame
	c.rgb *= daylight;
	// What has settled, each skipped while there is none of it. It is lit by what
	// is out there: the whole view, and what lies right behind it, both blurred.
	vec4 g = vec4(0.0);
	vec3 day = textureLod(screen, vec2(0.5, 0.35), 7.0).rgb + 0.004;
	vec3 beyond = textureLod(screen, SCREEN_UV, 4.5).rgb;
	float dust = lies(DUST, where);
	if (dust > 0.002) {
		float haze = dust * (0.15 + 0.65 * smoothstep(0.1, 0.9, grime.r) + 0.4 * fine.r) * (0.7 + 0.6 * grime.a);
		over(g, dust_color * day * 2.6 * (0.8 + 0.4 * fine.r) + beyond * 0.15, clamp(haze * 1.05, 0.0, 0.92));
	}
	float soot = lies(SOOT, where);
	if (soot > 0.002) {
		float cloud = 0.5 * textureLod(grime_tex, m * 0.31 + 0.2, 4.0).a + 0.35 * grime.r + 0.3 * edge;
		over(g, vec3(0.03, 0.027, 0.024) * day + beyond * 0.04, clamp(soot * smoothstep(0.12, 0.85, cloud) * (0.85 + 0.3 * fine.r), 0.0, 0.93));
	}
	float smear = lies(SMEAR, where);
	if (smear > 0.002) {
		float s = texture(grime_tex, vec2(arc.x * 0.55, arc.y * 1.5)).b;
		over(g, mix(dust_color, vec3(0.05, 0.045, 0.04), min(soot * 2.0, 1.0)) * day * 1.6 + beyond * 0.2, smear * where.x * smoothstep(0.2, 0.95, s) * 0.75);
	}
	float dirt = lies(DIRT, where);
	if (dirt > 0.002) {
		float s = max(smoothstep(1.0 - dirt * 0.6, 1.3 - dirt * 0.6, grime.g), smoothstep(1.02 - dirt * 0.66, 1.3 - dirt * 0.66, fine.g));
		over(g, vec3(0.1, 0.07, 0.045) * day * (0.5 + 0.9 * fine.r) + beyond * 0.07, s * 0.92);
	}
	float snow = lies(SNOW, where);
	if (snow > 0.002) {
		float lump = 0.45 * grime.a + 0.3 * fine.a + 0.35 * fine.r;
		float heap = snow * (0.1 + 0.42 * snow * (0.4 + grime.a)) + 0.34 - (1.0 - uv.y) * tall;  // it slides down and piles up; the console hides the lowest third of a metre
		float thick = max(smoothstep(0.98 - snow * 0.75, 1.35 - snow * 0.75, lump), smoothstep(-0.03, 0.2, heap - 0.12 * (1.0 - fine.r)));
		float grain = 0.88 + 0.3 * (fine.r - 0.4) + 0.25 * (lump - texture(grime_tex, (m - vec2(0.0, 0.012)) * 1.9 + 0.37).r * 0.35 - 0.3);
		// Seen from inside the light comes through it: the thicker, the darker and bluer.
		over(g, mix(beyond, day, 0.5) * mix(vec3(1.9), vec3(1.0, 1.08, 1.2), smoothstep(0.1, 1.0, thick)) * grain, smoothstep(0.02, 0.4, thick) * 0.97);
	}
	if (frost > 0.002) {
		float k = 2.0 / tall;  // small panes, small ferns
		float reach = frost * 0.9;
		vec2 f = max(max(ferns(m.x * k, m.y * k, reach), ferns(m.x * k + 0.7, (tall - m.y) * k - 0.2, reach)),
			max(ferns(m.y * k + 1.3, m.x * k, reach), ferns(m.y * k + 0.4, (aspect * tall - m.x) * k, reach)));
		vec3 through = mix(beyond, day, 0.35);
		over(g, through * vec3(1.15, 1.22, 1.3), f.y * 0.7);
		over(g, through * vec3(1.85, 2.0, 2.15) + daylight * 0.03, smoothstep(0.08, 0.85, f.x) * 0.88);
	}
	over(c, g.rgb, g.a * density);
	float gore = 0.0;  // the glass's own marks hardly show on it
	vec3 at = vec3(uv, pane);
	vec4 f = texture(film, at);
	// Only on glass one can see out through, not where it lay on the frame.
	vec4 out_there = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	if (max(f.x, f.z) > 0.01 && (out_there.w <= 0.0 || -out_there.z / out_there.w > 3.2)) {
		vec2 texel = 1.0 / vec2(textureSize(film, 0).xy);
		vec4 own = texelFetch(film, ivec3(ivec2(uv / texel), int(pane)), 0);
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
		float lay = smoothstep(0.5 - soft, 0.5 + soft, f.x - narrow);
		float dry = clamp((age - venous_time) / dry_time, 0.0, 1.0);
		float deep = 0.2 + 0.5 * smoothstep(0.5, 0.72, f.x - narrow) + max(f.x - 1.0, 0.0) * mix(0.8, 0.3, max(gone, 1.0 - exp(-age * 0.5)));
		deep += run * (1.0 - gone) * 1.6 * smoothstep(0.5, 0.95, f.x);  // a run is as thick as it is wide
		deep = mix(deep, 1.1 + 1.6 * exp(-pow((f.x - 0.75) * 5.0, 2.0)), dry * dry) * lay;  // it dries to a crust, thickest at its rim
		float smear = f.z * (0.6 + 0.4 * noise(vec2(arc.y * 95.0, arc.x * 2.0)));
		vec3 takes = kind < 0.5 ? vec3(3.7, 7.8, 8.4) : (kind < 1.5 ? vec3(1.9, 1.5, 7.0) : (kind < 2.5 ? vec3(6.0, 6.5, 7.5) : vec3(2.6, 3.4, 5.5)));  // of each colour, per unit of depth
		vec3 own_color = kind < 0.5 ? blood_at(age) : (kind < 1.5 ? vec3(0.17, 0.2, 0.012) : (kind < 2.5 ? vec3(0.07, 0.05, 0.03) * (0.5 + noise(m * 32.0)) : vec3(0.03, 0.02, 0.008)));
		vec3 through = exp(-(takes * deep + vec3(1.7, 2.6, 2.8) * smear));
		vec3 behind = textureLod(screen, SCREEN_UV - slope * 0.045 * (1.0 - dry), 0.0).rgb;
		float least = min(through.g, min(through.r, through.b));
		vec3 col = own_color * daylight * (1.0 - through.r) * 0.6 + behind * (through - least);
		float a = 1.0 - least;
		// A lens turns the sky over: its lower edge is lit, its upper one dark.
		col += behind * mix(0.16, 0.05, smoothstep(0.6, 2.5, deep)) * clamp(slope.y, 0.0, 1.0) * lay * (1.0 - dry) * vec3(1.0, 0.24, 0.2);
		// It is wet, and its skin is never even: where that leans to the sky it
		// glints, here a point, there a thread, never a whole edge.
		vec2 skin = vec2(noise(m * 31.0), noise(m * 31.0 + 17.3)) + 0.5 * vec2(noise(m * 83.0), noise(m * 83.0 + 5.1)) - 0.75;
		vec2 lean = slope * 0.7 + skin * smoothstep(0.4, 1.1, deep);
		float glint = smoothstep(0.42, 0.7, lean.y) * smoothstep(0.35, 0.1, abs(lean.x - 0.12));
		col += daylight * light_color * (glint * 0.3 + smoothstep(0.0, 0.5, lean.y) * 0.012) * smoothstep(0.5, 0.8, deep) * lay * (1.0 - dry);
		over(c, col / max(a, 0.001), a);
		gore = lay;
	}
	float wet = lies(WATER, where);
	if (wet > 0.002) {
		// Every drop is a lens: it shows the world upside down, dark at its rim,
		// and catches the sky on its shoulder.
		vec3 d = rain_drops(m * 1.15, wet, 0.0);
		vec3 e = wear < 0.7 ? vec3(0.0) : rain_drops(m.yx * 0.71 + 0.31, wet * 0.8, 0.5).yxz;
		vec3 r = rain_runs(m, smoothstep(0.35, 1.0, wet) * 0.8 * runs);
		d = r.z > 0.05 ? r : (e.z > d.z ? e : d);
		float sheet = rinse * (0.5 + 0.5 * grime.r);
		vec2 lean = d.xy + sheet * (vec2(grime.a, fine.a) - vec2(0.3)) * 0.5;
		float a = max(smoothstep(0.12, 0.45, d.z), sheet * 0.55);
		if (a > 0.004) {
			vec3 seen = refraction < 0.6 ? beyond : textureLod(screen, SCREEN_UV + lean * vec2(0.05, -0.05) * vec2(VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, 1.0), 0.0).rgb;
			float steep = length(d.xy);
			seen *= 1.06 - 0.62 * smoothstep(0.55, 1.0, steep) * smoothstep(-0.2, 0.6, d.y + 0.3);
			seen += light_color * daylight * 0.3 * smoothstep(0.7, 1.0, dot(d.xy, vec2(-0.42, 0.9)));
			over(c, seen, a * 0.96);
		}
	}
	// What stays: hairlines, the blades' arcs, what acid ate, cracks.
	vec3 worn = texture(wear_tex, m * 0.7).rgb;
	float hair = worn.r * 0.3;
	if (scratched > 0.002) {
		hair += texture(wear_tex, vec2(arc.x * 0.35, arc.y * 1.4)).g * scratched * where.x * 2.2;
	}
	over(c, vec3(0.84, 0.88, 0.92) * marks, clamp(hair, 0.0, 1.0) * (0.09 + light_energy * 0.12) * (1.0 - 0.8 * gore));
	for (int i = 0; i < etch_count; i++) {
		vec4 e = etches[i];
		vec2 d = (uv - e.xy) * vec2(aspect, 1.0) * tall;
		float r = 0.03 + 0.13 * e.z;
		if (floor(e.w) == pane && dot(d, d) < r * r * 1.5) {
			float eaten = smoothstep(1.2, 0.35, length(d) / r + (grime.a - 0.4) * 0.9) * (0.35 + 0.65 * worn.b);
			over(c, vec3(0.62, 0.64, 0.5) * daylight, eaten * 0.62);
		}
	}
	vec3 k = vec3(0.0);
	for (int i = 0; i < crack_count; i++) {
		vec3 one = crack(uv, cracks[i], 0.0);
		k = vec3(max(k.x, one.x), k.yz + one.yz);
	}
	float bent = length(k.yz);
	if (bent > 0.01) {  // the splinters lean: each shows the world a little beside where it is, its colours apart
		vec2 off = k.yz * vec2(0.05, 0.08);
		vec3 seen = textureLod(screen, SCREEN_UV + off, 0.0).rgb;
		if (refraction > 0.3) {
			seen = vec3(textureLod(screen, SCREEN_UV + off * 1.35, 0.0).r, seen.g, textureLod(screen, SCREEN_UV + off * 0.65, 0.0).b);
		}
		over(c, seen * 0.96, smoothstep(0.01, 0.08, bent) * 0.85);
	}
	over(c, vec3(0.9, 0.95, 1.0) * daylight, k.x * 0.75);
	if (web_left > 0.0) {  // the glass whitens under a blow, before it has settled into a crack or none
		vec3 w = crack(uv, vec4(web.xyz * vec3(1.0, 1.0, 1.4) + vec3(0.0, 0.0, 0.25), web.w + 0.35), 3.0);
		over(c, vec3(0.85, 0.92, 1.0) * daylight * 1.2, smoothstep(0.02, 0.4, w.x) * web_left * web_left * 0.7);
	}
	if (fog > 0.002) {  // breath on the inside: a blurred, milky view, thickest low and at the frame
		float mist = smoothstep(1.0 - fog, 1.7 - fog, 0.25 + 0.4 * edge + 0.3 * uv.y + 0.35 * textureLod(grime_tex, m * 0.31, 4.0).r);
		vec3 milk = mix(textureLod(screen, SCREEN_UV, 5.0).rgb, day, 0.45) * 1.15 + light_color * light_energy * 0.02;
		over(c, milk * (0.96 + 0.1 * fine.r), mist * 0.88 * density);
	}
	// Interior light reflected near the top of the glass.
	float refl = exp(-dot((uv - vec2(0.5, 0.1)) * vec2(aspect * 0.6, 2.4), (uv - vec2(0.5, 0.1)) * vec2(aspect * 0.6, 2.4))) * light_energy * 0.16 * (1.0 - 0.7 * gore);
	c.rgb += light_color * refl;
	c.a = max(c.a, refl);
	over(c, vec3(0.0, 0.002, 0.004), dim);
	over(c, vec3(5.0, 4.7, 4.2), white);
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
