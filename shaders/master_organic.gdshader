shader_type spatial;
// MasterOrganic (spec v2.2 4.5): every monster surface (hide, belly, plates,
// bone, claws, mouth, wounds, eyes) from an OrganicMaterialDef.
// - A real CC0 PBR set sampled triplanar in object space, with parallax from
//   its height map and Golus-style triplanar normals; a second set's normal
//   layered at a finer scale keeps detail sharp at 60 m.
// - Masks layer scars, dirt and soot, mucus and growths over it.
// - Wetness (base, folds, mucus, wounds, rain on top faces) drops roughness,
//   darkens and raises specular; subsurface scattering and transmittance;
//   rim light from every light (backlit sun, fires).
// - `monster_under_glow` (global, the Monster sets it from nearby fires)
//   lights the underside; `weather_wetness` (global, WeatherView) wets it.
// Wounds as before: `damage` (per instance, 0..1, from the part's HP) opens
// noise-shaped wounds (cracks, then flesh from the flesh set, then glowing
// veins in `vein_color`); damage marks open wounds (type 4) or char (type 1)
// where hits landed. `gore` (0 Off, 0.35 Reduced, 1 Full) scales the organic
// layers; at 0 wounds are cracked, scorched hide only.
// `skinned` (a KaijuModel's meshes, tools/derive_kaiju.py): textures, marks
// and wounds use the bind position (UV, UV2.x) and normal (CUSTOM0) so they
// stay on the skin as it bends; the part (UV2.y) picks its `part_damage`.
// Body horror (art direction after P5c): lumpy tumours pushed out of the
// mesh in bind space that throb with a heartbeat (`pulse_rate`), bruised
// mottling, a dark vessel network, hide cracked open on raw flesh glowing
// in `vein_color` with the beat, flayed patches of fibrous muscle, and
// clusters of pustules.

#include "res://shaders/rim_light.gdshaderinc"
#include "res://shaders/caustics.gdshaderinc"

global uniform float weather_wetness;
global uniform vec4 pilot_at;  // the pilot's eye; w 1: there is one
global uniform vec3 pilot_ahead;  // out of the window
global uniform vec4 monster_under_glow;

uniform vec3 base_color : source_color = vec3(0.15, 0.16, 0.14);
uniform float tint_strength = 0.78;
uniform float base_roughness = 0.85;
uniform float specular_level = 0.5;
uniform float gore = 1.0;
uniform float pattern_scale = 0.22;

group_uniforms maps;
uniform sampler2D skin_albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D skin_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D skin_orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D skin_height_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_skin_tex = false;
uniform bool has_height = false;
uniform float skin_uv_scale = 0.16;
uniform float normal_strength = 1.0;
uniform float parallax_depth = 0.0;
uniform sampler2D detail_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_detail = false;
uniform float detail_uv_scale = 1.2;
uniform float detail_strength = 0.5;
uniform sampler2D flesh_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D flesh_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
const vec3 FLESH = vec3(0.042, 0.0024, 0.0027);  // as dark as the blood (data/vfx/blood_profile.tres)
uniform bool has_flesh = false;
uniform sampler2D bone_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;

group_uniforms layers;
uniform float scar_amount = 0.0;
uniform float dirt_amount = 0.0;
uniform vec3 dirt_color : source_color = vec3(0.12, 0.1, 0.08);
uniform float mucus_amount = 0.0;
uniform float growth_amount = 0.0;
uniform vec3 growth_color : source_color = vec3(0.2, 0.24, 0.1);
uniform float wetness = 0.15;
uniform float cavity_wetness = 0.5;

group_uniforms light;
uniform float sss_strength = 0.4;
uniform vec3 sss_color : source_color = vec3(0.7, 0.18, 0.1);
uniform float sss_depth = 0.6;
uniform float rim_amount = 0.25;
uniform float rim_tint = 0.5;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform bool burns = false;  // a heart: its light comes through in the middle, dies towards its edges
uniform float life = 1.0;  // 0: dead, its heart still, its light out
uniform vec3 vein_color : source_color = vec3(1.0, 0.3, 0.05);
// Thermal vision (module): the body glows hot.
uniform float thermal = 0.0;

group_uniforms horror;
uniform float tumor_amount = 0.0;    // lump height (model units)
uniform float tumor_scale = 0.22;    // lumps per model unit
uniform float pulse_rate = 0.8;      // heartbeats per second
uniform float pulse_swell = 0.0;     // whole-surface swell per beat (model units)
uniform float pulse_glow = 0.0;      // how much the glow follows the beat
uniform float fissure_amount = 0.0;  // share of the hide split open
uniform float fissure_scale = 0.4;   // cracked plates per model unit
uniform float fissure_glow = 0.0;
uniform float flay_amount = 0.0;     // share of the hide peeled off
uniform float vessel_amount = 0.0;
uniform vec3 vessel_color : source_color = vec3(0.1, 0.02, 0.06);
uniform float bruise_amount = 0.0;
uniform vec3 bruise_color : source_color = vec3(0.32, 0.14, 0.2);
uniform float pustule_amount = 0.0;
uniform vec4 loins = vec4(0.0, -1000.0, 0.0, 1.0);  // bind space and how wide: none grow there
uniform vec3 pustule_color : source_color = vec3(0.78, 0.66, 0.35);
group_uniforms;

// What blasts took off (ShellDamage, spec v2.9 6): a texel per cell of the
// surface; CUSTOM1.x is the cell a vertex belongs to, .y how far (m) it may
// sink there, below 0: a wing. What lost its hide sinks into the flesh, what
// lost its flesh too to the floor under it, which nothing takes away; the
// triangles between a cell that is gone and one that stands are the torn wall.
uniform bool has_shell = false;
uniform sampler2D shell_state : filter_nearest, hint_default_black;
const int SHELL_WIDE = 128;
const float HIDE_DEEP = 0.65;
const float FLESH_DEEP = 1.7;

instance uniform float damage : hint_range(0.0, 1.0) = 0.0;
uniform bool skinned = false;
uniform float part_damage[12];
instance uniform float seed = 0.0;
// A cut face (Cap_ and Stump_ meshes): centre in bind space, radius; w = 0 elsewhere.
instance uniform vec4 cap = vec4(0.0);
// Eyes (the eye material): glossy black with a glowing pupil at each
// centre (bind space, w = pupil radius); emission_energy drives the glow.
uniform vec4 pupils[2];
uniform bool has_pupils = false;
uniform float facets = 0.0;  // a compound eye's, across a metre
uniform int mark_count = 0;
uniform vec4 marks[32];      // xyz position, w radius
uniform vec2 mark_info[32];  // x depth, y type

varying vec3 obj_pos;
varying vec3 obj_nrm;
varying vec3 obj_view;
varying float world_y;
varying flat int part;
varying mat3 skin_rot;  // current object space -> bind space
varying float tumor_h;
varying float squash;  // metres the pilot's window pushed this flesh back
varying vec3 shell;  // layers gone here, blood on it, how battered it is
varying float wing;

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

// Distances to the nearest and second-nearest cell points (x, y), the
// vector to the nearest (to_c) and that cell's hash (cell_h).
vec2 voronoi(vec3 x, out vec3 to_c, out float cell_h) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	float d1 = 8.0;
	float d2 = 8.0;
	to_c = vec3(0.0);
	cell_h = 0.0;
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int k = -1; k <= 1; k++) {
				vec3 g = vec3(float(k), float(y), float(z));
				vec3 c = i + g;
				vec3 r = g + vec3(hash(c), hash(c + vec3(7.1, 3.3, 1.9)), hash(c + vec3(2.7, 9.1, 5.3))) - f;
				float d = dot(r, r);
				if (d < d1) {
					d2 = d1;
					d1 = d;
					to_c = r;
					cell_h = hash(c + vec3(4.4, 1.2, 8.8));
				} else if (d < d2) {
					d2 = d;
				}
			}
		}
	}
	return sqrt(vec2(d1, d2));
}

// Two thumps a beat, 0..1.
float beat(float t) {
	float f = fract(t);
	return exp(-f * 11.0) + 0.6 * step(0.24, f) * exp(-(f - 0.24) * 13.0);
}

// Tumours: lumps in clusters, not all over (bind position, model units).
float tumor_field(vec3 bp) {
	vec3 q = bp * tumor_scale + vec3(seed * 3.1, seed * 1.7, seed * 2.3);
	float where = smoothstep(0.42, 0.62, noise(q * 0.23 + 17.0));
	return where * smoothstep(0.4, 0.8, noise(q) * 0.65 + noise(q * 2.2 + 5.0) * 0.35);
}

// Triplanar UVs per axis, mirrored so every side reads the right way round.
void tri_uv(vec3 p, vec3 s, float scale, out vec2 ux, out vec2 uy, out vec2 uz) {
	ux = vec2(p.z * s.x, p.y) * scale;
	uy = vec2(p.x * s.y, p.z) * scale;
	uz = vec2(-p.x * s.z, p.y) * scale;
}

// A macro, not a function: Godot wants every sampler passed to one function
// to share its filter and hint.
#define TRI(tex, ux, uy, uz, b) (texture(tex, ux) * b.x + texture(tex, uy) * b.y + texture(tex, uz) * b.z)

// Whiteout-blended triplanar normal in object space (Ben Golus).
vec3 tri_normal(sampler2D tex, vec2 ux, vec2 uy, vec2 uz, vec3 b, vec3 n, vec3 s, float strength) {
	vec3 tx = texture(tex, ux).xyz * 2.0 - 1.0;
	vec3 ty = texture(tex, uy).xyz * 2.0 - 1.0;
	vec3 tz = texture(tex, uz).xyz * 2.0 - 1.0;
	// Two-channel (BC5) normal maps: rebuild z.
	tx.z = sqrt(max(1.0 - dot(tx.xy, tx.xy), 0.0));
	ty.z = sqrt(max(1.0 - dot(ty.xy, ty.xy), 0.0));
	tz.z = sqrt(max(1.0 - dot(tz.xy, tz.xy), 0.0));
	tx.xy *= strength;
	ty.xy *= strength;
	tz.xy *= strength;
	tx.x *= s.x;
	ty.x *= s.y;
	tz.x *= -s.z;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * b.x + ty.xzy * b.y + tz.xyz * b.z);
}

// The rotation taking unit vector a to unit vector b.
mat3 rot_between(vec3 a, vec3 b) {
	vec3 v = cross(a, b);
	float c = dot(a, b);
	float k = 1.0 / max(1.0 + c, 0.0001);
	return mat3(vec3(v.x * v.x * k + c, v.x * v.y * k + v.z, v.x * v.z * k - v.y),
		vec3(v.x * v.y * k - v.z, v.y * v.y * k + c, v.y * v.z * k + v.x),
		vec3(v.x * v.z * k + v.y, v.y * v.z * k - v.x, v.z * v.z * k + c));
}

// How far (m) along `pilot_ahead` flesh at `at` (world) gives way: what comes
// too close flattens on the outside of the pilot's window, 2 m from the eye;
// 3 to 6 m aside it closes round the hull.
float pressed(vec3 at) {
	const float HULL = 5.0;
	vec3 off = at - pilot_at.xyz;
	float along = dot(off, pilot_ahead);
	float edge = mix(2.0, -HULL, smoothstep(3.0, 6.0, length(off - pilot_ahead * along)));
	return max(edge - along, 0.0) * smoothstep(-HULL - 3.0, -HULL, along) * pilot_at.w;
}

void vertex() {
	mat4 to_model = inverse(MODEL_MATRIX);
	vec3 cam = (to_model * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	if (skinned) {
		obj_pos = vec3(UV, UV2.x);
		obj_nrm = normalize(CUSTOM0.xyz);
		part = int(UV2.y + 0.5);
		skin_rot = rot_between(normalize(NORMAL), obj_nrm);
	} else {
		obj_pos = VERTEX;
		obj_nrm = normalize(NORMAL);
		part = -1;
		skin_rot = mat3(1.0);
	}
	tumor_h = 0.0;
	float free = skinned ? CUSTOM0.w : 1.0;  // 0 where an eye, a wound or the mouth is set into the skin
	if (tumor_amount > 0.0 || pulse_swell > 0.0) {
		float bt = beat(TIME * pulse_rate + seed) * life;
		if (tumor_amount > 0.0) {
			// Push the lumps out and tilt the bind normal down their slopes.
			tumor_h = tumor_field(obj_pos) * free;
			float e = 0.12 / tumor_scale;
			vec3 g = vec3(tumor_field(obj_pos + vec3(e, 0.0, 0.0)), tumor_field(obj_pos + vec3(0.0, e, 0.0)),
				tumor_field(obj_pos + vec3(0.0, 0.0, e))) * free - tumor_h;
			g *= tumor_amount / e;
			obj_nrm = normalize(obj_nrm - (g - obj_nrm * dot(g, obj_nrm)));
		}
		VERTEX += normalize(NORMAL) * (tumor_amount * tumor_h * (1.0 + 0.12 * bt) + pulse_swell * bt * free);
	}
	shell = vec3(0.0);
	wing = 0.0;
	if (has_shell) {
		int cell = int(CUSTOM1.x + 0.5);
		shell = texelFetch(shell_state, ivec2(cell % SHELL_WIDE, cell / SHELL_WIDE), 0).rgb * vec3(2.0, 1.0, 1.0);
		wing = step(CUSTOM1.y, -0.5);
		if (shell.x > 0.25 && wing < 0.5) {
			float deep = (shell.x > 1.5 ? FLESH_DEEP : HIDE_DEEP) * (0.7 + 0.6 * noise(obj_pos * 0.9 + 5.0));
			VERTEX -= normalize(NORMAL) * min(deep, CUSTOM1.y);
		}
	}
	squash = pressed((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += mat3(to_model) * pilot_ahead * squash;
	obj_view = skin_rot * (cam - VERTEX);
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

// Raw muscle in the rest pose: bundles a metre thick that run down the body,
// of fibres and strands. x: how light it is, y and z: how far its surface
// leans round the body and up it.
vec3 muscle(vec3 q) {
	float bundle = noise(vec3(q.x * 1.5, q.y * 0.2, q.z * 1.5) + 17.0) - 0.5;
	float fibre = noise(vec3(q.x * 4.5, q.y * 0.55, q.z * 4.5) + 91.0) - 0.5;
	float strand = noise(vec3(q.x * 12.0, q.y * 2.2, q.z * 12.0) + 37.0) - 0.5;
	return vec3((0.85 + 1.1 * fibre + 0.9 * strand) * mix(0.25, 1.1, smoothstep(0.02, 0.14, abs(bundle))),
			bundle * 2.4 + fibre * 2.6 + strand * 2.0, strand * 1.6 - fibre * 0.8);
}


void fragment() {
	if (pressed((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) > 0.2)
		discard;  // skin that runs on behind the pilot is stretched right through the cabin
	float ragged = shell.x + (noise(obj_pos * 2.1 + 61.0) - 0.5) * 0.55 * step(0.02, shell.x);
	if (wing > 0.5 && ragged > 0.5)
		discard;  // a hole in the membrane
	float torn = has_shell && wing < 0.5 ? ragged : ragged * 0.5;
	vec3 p = obj_pos * pattern_scale + vec3(seed * 7.31, seed * 3.17, seed * 5.53);
	float n = fbm(p);
	float detail = noise(p * 6.0);
	vec3 nrm = normalize(obj_nrm);
	vec3 s = mix(vec3(-1.0), vec3(1.0), step(0.0, nrm));
	vec3 b = pow(abs(nrm), vec3(4.0));
	b /= max(b.x + b.y + b.z, 0.0001);
	vec3 view = normalize(obj_view);

	vec3 col = base_color * (0.75 + 0.5 * n) * (0.9 + 0.2 * detail);
	float rough = base_roughness;
	float ao = 1.0;
	vec3 obj_n = nrm;
	if (has_skin_tex) {
		vec2 ux; vec2 uy; vec2 uz;
		tri_uv(obj_pos, s, skin_uv_scale, ux, uy, uz);
		if (has_height && parallax_depth > 0.0) {
			// Simple offset parallax per projection: raised texels shift toward the eye.
			float hx = texture(skin_height_tex, ux).r - 0.5;
			float hy = texture(skin_height_tex, uy).r - 0.5;
			float hz = texture(skin_height_tex, uz).r - 0.5;
			ux += vec2(view.z * s.x, view.y) / max(abs(view.x), 0.35) * hx * parallax_depth;
			uy += vec2(view.x * s.y, view.z) / max(abs(view.y), 0.35) * hy * parallax_depth;
			uz += vec2(-view.x * s.z, view.y) / max(abs(view.z), 0.35) * hz * parallax_depth;
		}
		vec3 alb_t = TRI(skin_albedo_tex, ux, uy, uz, b).rgb;
		vec3 orm_t = TRI(skin_orm_tex, ux, uy, uz, b).rgb;
		// base_color is the set's mean colour: the map's 1x1 mip normalises it.
		float alb_mean = dot(textureLod(skin_albedo_tex, vec2(0.5), 14.0).rgb, vec3(0.3333));
		col = mix(col, base_color * alb_t / max(alb_mean, 0.02), tint_strength);
		rough = clamp(mix(base_roughness * 0.55, 0.96, orm_t.g), 0.08, 0.98);
		ao = mix(1.0, orm_t.r, 0.7);
		obj_n = tri_normal(skin_normal_tex, ux, uy, uz, b, nrm, s, normal_strength);
	}
	if (has_detail) {
		vec2 dx; vec2 dy; vec2 dz;
		tri_uv(obj_pos, s, detail_uv_scale, dx, dy, dz);
		vec3 dn = tri_normal(detail_normal_tex, dx, dy, dz, b, nrm, s, detail_strength);
		obj_n = normalize(obj_n + dn - nrm);
		// The same scales once more, ten times as big: what is left of the
		// hide from a street away.
		tri_uv(obj_pos, s, detail_uv_scale * 0.1, dx, dy, dz);
		vec3 big = tri_normal(detail_normal_tex, dx, dy, dz, b, nrm, s, detail_strength * 2.4);
		float groove = smoothstep(0.03, 0.4, 1.0 - dot(big, nrm));
		obj_n = normalize(obj_n + (big - nrm) * 0.9);
		col *= 1.0 - 0.7 * groove;
		ao *= 1.0 - 0.5 * groove;
	}

	// Layers: scars (pale, smooth ridges), dirt and soot (cavities and the
	// lower body), growths (lichen-like patches), mucus (glossy, folds).
	float scar_line = 1.0 - smoothstep(0.0, 0.025, abs(noise(p * 1.3 + 11.0) - 0.5));
	float scar = scar_line * smoothstep(0.55, 0.62, noise(p * 0.45 + 3.0)) * scar_amount;
	col = mix(col, col * vec3(1.7, 1.35, 1.25) + vec3(0.04, 0.02, 0.02), scar * 0.8);
	rough = mix(rough, 0.45, scar);
	float cavity = 1.0 - ao;
	float low = 1.0 - smoothstep(2.0, 14.0, world_y);
	float dirt = clamp((cavity * 1.6 + low * 0.7) * (0.6 + 0.8 * noise(p * 2.2 + 5.0)) * dirt_amount, 0.0, 1.0);
	col = mix(col, dirt_color * (0.8 + 0.4 * detail), dirt * 0.85);
	rough = mix(rough, 0.95, dirt);
	float growth = smoothstep(0.6, 0.68, noise(p * 0.8 + 21.0) * 0.65 + noise(p * 2.1 + 3.0) * 0.35) * growth_amount;
	col = mix(col, growth_color * (0.7 + 0.6 * noise(p * 9.0)), growth);
	rough = mix(rough, 0.9, growth);
	float mucus = smoothstep(0.55, 0.7, noise(p * 1.7 + 31.0) + cavity * 0.4) * mucus_amount;

	float bt = beat(TIME * pulse_rate + seed);
	vec3 emit = emission_color * emission_energy * mix(1.0, 0.3 + 1.4 * bt, pulse_glow) * smoothstep(0.2, 0.75, n) * 2.0;

	// Body horror. Stretched, paler skin on the tumours; bruises; vessels.
	col = mix(col, col * 1.15 + vec3(0.02, 0.016, 0.016), tumor_h * 0.7);
	if (has_pupils) {
		float pupil = 0.0;
		for (int i = 0; i < 2; i++) {
			pupil = max(pupil, 1.0 - smoothstep(pupils[i].w * 0.6, pupils[i].w, distance(obj_pos, pupils[i].xyz)));
		}
		emit *= pupil;
		if (facets > 0.0) {
			vec3 to_f;
			float cf;
			vec2 vf = voronoi(obj_pos * facets, to_f, cf);
			float seam = 1.0 - smoothstep(0.02, 0.2, vf.y - vf.x);
			float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
			obj_n = normalize(obj_n - to_f * 0.7);  // each a lens of its own
			col = mix(mix(vec3(0.05, 0.004, 0.003), vec3(0.012, 0.03, 0.02), smoothstep(0.3, 0.9, facing + (cf - 0.5) * 0.5)), vec3(0.003), seam);
			rough = mix(0.22 + 0.2 * cf, 0.8, seam);
		}
		col = mix(col, emission_color, pupil * 0.5);
	}
	if (burns) {
		float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
		emit *= mix(vec3(0.05, 0.015, 0.01), vec3(1.5, 1.7, 1.9), facing * facing * facing);
		col *= 0.3 + 0.7 * facing;
	}
	float by_night = mix(0.06, 1.0, street_light.x);  // by day its glow hardly shows
	vec3 side = normalize(vec3(nrm.z, 0.0, -nrm.x) + vec3(0.001));  // round the body
	float bruise = smoothstep(0.45, 0.75, fbm(p * 1.6 + 13.0)) * bruise_amount;
	col = mix(col, bruise_color * (0.6 + 0.8 * detail), bruise);
	if (vessel_amount > 0.0) {
		float v1 = 1.0 - smoothstep(0.01, 0.045, abs(noise(p * 1.8 + 41.0) - 0.5));
		float v2 = 1.0 - smoothstep(0.0, 0.025, abs(noise(p * 4.3 + 43.0) - 0.5));
		float ves = max(v1, v2 * 0.7) * smoothstep(0.3, 0.55, noise(p * 0.7 + 47.0) + tumor_h * 0.3) * vessel_amount;
		col = mix(col, vessel_color, ves);
		emit *= 1.0 - 0.9 * ves;
	}
	// Raw flesh: the hide splits along cell borders (fissures) and peels
	// off in ragged flayed patches on wet, fibrous muscle, which glows deep
	// in the cracks with the beat.
	float fis_open = 0.0;
	float fis_rim = 0.0;
	if (fissure_amount > 0.0 || flay_amount > 0.0) {
		vec3 to_c;
		float ch;
		// Warped cells, and cracks that fade in and out along their length,
		// so they read as tears, not a tiled pattern.
		vec3 fq = obj_pos * fissure_scale;
		vec3 warp = vec3(noise(fq * 0.7 + 3.0), noise(fq * 0.7 + 11.0), noise(fq * 0.7 + 19.0)) - 0.5;
		vec2 vd = voronoi(fq + warp * 1.4 + vec3(seed * 5.0), to_c, ch);
		float edge = vd.y - vd.x;
		// How steeply the crack goes in: one that runs along under the hide would be a pool of light.
		float steep = length(vec2(dFdx(edge), dFdy(edge))) / max(length(vec2(length(dFdx(fq)), length(dFdy(fq)))), 1e-5);
		edge += (detail - 0.5) * 0.09;
		float mask = smoothstep(1.0 - fissure_amount, 1.15 - fissure_amount, noise(p * 0.55 + 51.0) + tumor_h * 0.25);
		float w = mix(0.03, 0.22, noise(fq * 1.7 + 53.0)) * mask * smoothstep(0.38, 0.62, noise(fq * 2.3 + 57.0));
		float crack = 1.0 - smoothstep(w * 0.45, w, edge);
		float fm = fbm(p * 0.45 + 81.0) + (noise(p * 4.0 + 83.0) - 0.5) * 0.1 + tumor_h * 0.08;
		float th = 0.7 - flay_amount * 0.22;
		float flay = smoothstep(th, th + 0.012, fm) * step(0.001, flay_amount);
		fis_open = max(crack, flay);
		fis_rim = max((1.0 - smoothstep(w, w * 2.2 + 0.03, edge)) * mask, smoothstep(th - 0.035, th, fm) * step(0.001, flay_amount)) * (1.0 - fis_open);
		// The torn edge falls away into the crevice.
		col *= 1.0 - fis_rim * 0.6;
		vec3 fl = muscle(obj_pos);
		vec3 raw = FLESH * 0.8 * fl.x;
		if (has_flesh) {
			vec2 fx; vec2 fy; vec2 fz;
			tri_uv(obj_pos, s, skin_uv_scale * 1.5, fx, fy, fz);
			raw = TRI(flesh_albedo_tex, fx, fy, fz, b).rgb / max(dot(textureLod(flesh_albedo_tex, vec2(0.5), 14.0).rgb, vec3(0.3333)), 0.02)
				* FLESH * 0.45 * fl.x;
		}
		obj_n = normalize(obj_n + (side * fl.y + vec3(0.0, fl.z, 0.0)) * flay);
		col = mix(col, mix(vec3(0.05, 0.035, 0.03), raw, gore), fis_open);
		// What glows down there shows in stretches, duller at its edges.
		float deep = 1.0 - smoothstep(0.0, w * 0.4, edge);
		deep *= deep * crack * smoothstep(0.8, 1.5, steep) * smoothstep(0.05, 0.14, w) * smoothstep(0.4, 0.75, noise(p * 1.9 + 71.0));
		emit += vein_color * fissure_glow * by_night * deep * mix(1.0, 0.25 + 1.5 * bt, pulse_glow) * (0.4 + 1.2 * detail);
	}
	// Pustules: glossy domes, yellow at the head, inflamed at the base; a
	// few are eyes: a slit in an iris that glows in the dark.
	float pust = 0.0;
	if (pustule_amount > 0.0) {
		float cluster = smoothstep(0.64, 0.72, noise(p * 0.6 + 61.0) + pustule_amount * 0.2 + tumor_h * 0.25) * (1.0 - fis_open) * smoothstep(loins.w, loins.w * 1.4, distance(obj_pos, loins.xyz));
		if (cluster > 0.0) {
			vec3 to_c;
			float ch;
			vec2 near = voronoi(obj_pos * fissure_scale * 1.5 + vec3(71.0), to_c, ch);
			float r = (0.1 + 0.42 * ch * ch * ch) * step(0.25, ch);  // many small ones, a few big
			float rr = length(to_c) / max(r, 0.001) * (0.75 + 0.5 * noise(p * 5.0 + 17.0));
			pust = (1.0 - smoothstep(0.8, 1.0, rr)) * smoothstep(0.0, 0.14, near.y - near.x) * cluster * gore;  // neighbours meet in a crease
			vec3 out_d = -to_c / max(r, 0.001);
			obj_n = normalize(obj_n + (out_d - nrm * dot(out_d, nrm)) * pust * 1.4);
			vec3 inflamed = vec3(0.16, 0.035, 0.03);
			col = mix(col, inflamed * 0.8, (1.0 - smoothstep(1.0, 1.5, rr)) * (1.0 - pust) * cluster * 0.6 * gore);
			if (ch > 0.86) {
				col = mix(col, vec3(0.05, 0.012, 0.01), pust);
				float iris = (1.0 - smoothstep(0.5, 0.6, rr)) * pust;
				float slit = 1.0 - smoothstep(0.08, 0.16, abs(dot(to_c, side)) / max(r, 0.001));
				vec3 lit = pustule_color * vec3(0.5, 0.3, 0.1) * (0.3 + 1.4 * detail) * iris * (1.0 - slit);
				col = mix(col, lit, iris);
				emit += lit * 2.0 * by_night;
			} else {
				float pus = smoothstep(0.7, 0.2, rr) * (0.35 + 0.65 * smoothstep(0.3, 0.6, noise(p * 4.0 + 29.0)));
				col = mix(col, mix(inflamed, pustule_color * (0.5 + 0.5 * detail), pus) * (1.0 - 0.7 * smoothstep(0.35, 0.0, abs(rr - 0.72))), pust);
			}
		}
	}

	// Marks: the deepest wound opening here, and how charred it is.
	// Blood runs down the hide below it, in lanes of their own length.
	float mark_open = 0.0;
	float charred = 0.0;
	float runs = 0.0;
	float lane = mark_count > 0 ? noise(vec3(obj_pos.x * 1.9, obj_pos.y * 0.09, obj_pos.z * 1.9) + 23.0) : 0.0;
	for (int i = 0; i < mark_count; i++) {
		vec3 off = obj_pos - marks[i].xyz;
		float md = length(off);
		float r = marks[i].w;
		if (off.y < 0.0 && int(mark_info[i].y + 0.5) != 1) {
			runs = max(runs, smoothstep(0.5, 0.58, lane + off.y / (r * 26.0)) * (1.0 - smoothstep(r * 0.6, r * 1.1, length(off.xz))));
		}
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
	charred = max(charred, smoothstep(0.15, 0.9, shell.z + (noise(obj_pos * 1.7 + 77.0) - 0.5) * 0.7) * (1.0 - smoothstep(0.1, 0.4, torn)) * 0.8);
	col = mix(col, vec3(0.03, 0.025, 0.02) * (0.7 + 0.6 * detail), charred * 0.85);
	rough = mix(rough, 0.95, charred);

	float d = clamp(part >= 0 ? part_damage[part] : damage, 0.0, 1.0);
	// Wound depth: positive inside a wound. fbm sits around 0.47, so the
	// threshold opens about 2% of the hide at 25% damage, 12% at half and
	// 45% at full.
	float hp_depth = (0.18 + 0.28 * d) - n;
	float depth = max(hp_depth + mark_open, (torn - 0.22) * 0.105);  // the flesh from 0.08, the floor under it from 0.19
	float has = max(max(step(0.03, d), step(0.01, mark_open)), step(0.05, torn));
	float ridge = abs(noise(p * 2.7 + 4.0) - 0.5);
	float crack = (1.0 - smoothstep(0.0, 0.03, ridge)) * smoothstep(-0.12, -0.02, depth) * max(step(0.08, d), step(0.01, mark_open));
	col = mix(col, vec3(0.03, 0.025, 0.02), crack * 0.85);

	float open = smoothstep(0.0, 0.025, depth) * has;
	float rim_w = smoothstep(-0.05, 0.0, depth) * (1.0 - open) * has;
	// Blood seeps down over the hide from where it was torn off, in lanes.
	if (has_shell && shell.y > 0.02) {
		float run = noise(vec3(obj_pos.x * 1.9, obj_pos.y * 0.16, obj_pos.z * 1.9) + 23.0) * 0.7 + noise(obj_pos * 3.1) * 0.3;
		runs = max(runs, smoothstep(0.86, 1.0, shell.y * 0.72 + run));
	}
	float soaked = max(runs, smoothstep(-0.08, 0.0, depth) * smoothstep(0.35, 0.6, noise(p * 2.3 + 5.0)) * has) * (1.0 - open) * gore;
	col = mix(col, FLESH * 0.55, soaked * 0.9);
	col = mix(col, vec3(0.04, 0.008, 0.007) * mix(0.6, 1.0, gore), rim_w * 0.8);
	if (open > 0.0) {
		vec3 fl = muscle(obj_pos);
		vec3 flesh = FLESH;
		if (has_flesh) {
			vec2 fx; vec2 fy; vec2 fz;
			tri_uv(obj_pos, s, skin_uv_scale * 2.5, fx, fy, fz);
			flesh = TRI(flesh_albedo_tex, fx, fy, fz, b).rgb / max(dot(textureLod(flesh_albedo_tex, vec2(0.5), 14.0).rgb, vec3(0.3333)), 0.02)
				* FLESH * 0.6;
			obj_n = normalize(mix(obj_n, tri_normal(flesh_normal_tex, fx, fy, fz, b, nrm, s, 1.0), open));
		}
		// Layers by depth (spec v2.2 3.4): scraps of yellow fat just under the
		// rim, muscle, darker the deeper, and bone in the deepest wounds of
		// badly hurt parts.
		obj_n = normalize(obj_n + (side * fl.y + vec3(0.0, fl.z, 0.0)) * open);
		fl.x *= mix(0.3, 1.0, smoothstep(0.38, 0.5, noise(p * 3.4 + 27.0)));  // clots
		flesh *= fl.x * mix(0.35, 1.0, smoothstep(0.0, 0.05, depth)) * mix(1.0, 0.4, smoothstep(0.06, 0.2, depth));
		flesh = mix(flesh, vec3(0.16, 0.08, 0.035) * (0.75 + 0.5 * detail), (1.0 - smoothstep(0.012, 0.045, depth)) * smoothstep(0.42, 0.62, noise(p * 5.0 + 9.0)) * 0.7);
		float bone_l = smoothstep(0.17, 0.2, hp_depth) * smoothstep(0.65, 0.9, d);
		if (has_flesh && bone_l > 0.0) {
			vec2 bx; vec2 by; vec2 bz;
			tri_uv(obj_pos, s, skin_uv_scale * 2.0, bx, by, bz);
			flesh = mix(flesh, TRI(bone_albedo_tex, bx, by, bz, b).rgb * mix(vec3(0.07, 0.008, 0.007), vec3(0.24, 0.15, 0.1), smoothstep(0.45, 0.75, noise(p * 2.9 + 33.0))), bone_l);  // bloody
		}
		vec3 scorch = vec3(0.05, 0.045, 0.04) * (0.8 + 0.4 * detail);
		col = mix(col, mix(scorch, flesh, gore), open);
	}
	// A cut's cross-section (spec v2.2 3.5): fat under the hide, muscle,
	// then bone with dark marrow at the middle.
	if (cap.w > 0.0) {
		float r = distance(obj_pos, cap.xyz) / cap.w + (noise(obj_pos * 4.0 / cap.w) - 0.5) * 0.12;
		vec3 cut = mix(col, vec3(0.5, 0.38, 0.17) * (0.75 + 0.5 * detail), smoothstep(0.74, 0.8, r));
		cut = mix(cut, vec3(0.07, 0.055, 0.045), smoothstep(0.94, 1.0, r));
		if (has_flesh) {
			vec2 bx; vec2 by; vec2 bz;
			tri_uv(obj_pos, s, skin_uv_scale * 2.0, bx, by, bz);
			cut = mix(cut, TRI(bone_albedo_tex, bx, by, bz, b).rgb * vec3(0.95, 0.88, 0.75), 1.0 - smoothstep(0.24, 0.28, r));
		}
		cut = mix(cut, FLESH * (0.7 + 0.6 * detail), 1.0 - smoothstep(0.09, 0.13, r));
		col = mix(col, cut, gore);
	}
	// Glowing fluid: thin veins in the open flesh of badly hurt parts.
	float vein = 1.0 - smoothstep(0.0, 0.035, abs(noise(p * 3.1 + 7.0) - 0.5));
	float glow = vein * smoothstep(0.45, 0.9, d) * open * gore * (1.0 - smoothstep(0.02, 0.2, torn));  // what a blast lays bare is only meat
	emit += vein_color * glow * by_night * (0.8 + 0.6 * detail);
	col = mix(col, vein_color * 0.8, glow * 0.4 * by_night * life);

	// Wetness: wet folds, mucus, the edges and insides of wounds, rain on
	// faces that look up. Wet hide darkens, gets glossy and specular.
	vec3 world_n = normalize(MODEL_NORMAL_MATRIX * (transpose(skin_rot) * obj_n));
	if (torn > 0.02 && wing < 0.5) {
		// The torn walls stand across the hide the normals were made for.
		vec3 facet = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		facet = mat3(INV_VIEW_MATRIX) * (dot(facet, VIEW) < 0.0 ? -facet : facet);
		vec3 smooth_n = normalize(MODEL_NORMAL_MATRIX * (transpose(skin_rot) * nrm));
		float wall = smoothstep(0.05, 0.45, 1.0 - dot(facet, smooth_n));
		world_n = normalize(world_n + (facet - smooth_n) * wall);
		ao *= mix(1.0, 0.45, smoothstep(0.6, 2.0, torn));
	}
	// Flesh flat on the window faces the pilot: with the folds' own normals it shone like wobbling chrome.
	float flat_k = smoothstep(0.0, 1.5, squash);
	world_n = normalize(mix(world_n, -pilot_ahead, flat_k));
	float rain = weather_wetness * smoothstep(-0.2, 0.6, world_n.y);
	float wet = clamp(wetness + cavity * cavity_wetness + mucus + (rim_w + soaked + open + fis_open + fis_rim * 0.5 + pust * 0.6) * 0.7 * gore + rain, 0.0, 1.0) * (1.0 - charred) * (1.0 - dirt * 0.6);
	col *= mix(1.0, 0.62, wet * (1.0 - max(open, max(fis_open, pust))));
	col = mix(col, col * vec3(0.95, 1.05, 0.8) + vec3(0.02, 0.025, 0.0), mucus * 0.5);
	rough = mix(mix(rough, mix(0.2, 0.42, max(open, fis_open)), wet), 0.7, flat_k);

	emit *= life;

	// Fire light from below: the underside and the low body glow.
	float under = max(-world_n.y, 0.0) * 0.8 + 0.2;
	emit += col * monster_under_glow.rgb * monster_under_glow.a * under * mix(1.0, 0.35, smoothstep(10.0, 50.0, world_y));

	vec3 shape = NORMAL;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
	// Wet hide shines; ragged wet flesh would only mirror the sky and turn pink.
	SPECULAR = mix(specular_level, mix(0.75, 0.22, max(open, max(fis_open, soaked))), wet) * (1.0 - 0.6 * flat_k) * (1.0 - 0.8 * charred);
	SSS_STRENGTH = sss_strength * (1.0 - charred) * (1.0 - dirt * 0.5) * (1.0 - 0.6 * open);
	SSS_TRANSMITTANCE_COLOR = vec4(sss_color, 1.0);
	SSS_TRANSMITTANCE_DEPTH = sss_depth;
	SSS_TRANSMITTANCE_BOOST = 0.15;
	RIM = rim_amount * (1.0 - 0.8 * max(max(open, fis_open), max(soaked, charred)));
	RIM_TINT = rim_tint;
	EMISSION = emit + vec3(0.9, 0.38, 0.1) * thermal * (0.18 + 0.22 * detail)
		+ rim_glow(normalize(shape * 1.5 + NORMAL), VIEW, INV_VIEW_MATRIX) * (0.6 + 0.8 * wet)
			* min(rim_amount * 4.0, 1.0) * (1.0 - 0.8 * max(open, fis_open)) * (1.0 - flat_k)  // ragged flesh is all outline: it would turn white
		+ col * street_glow(world_n, world_y)
		+ mix(0.02, 0.07, wet) * street_glow((INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz, world_y)  // the wet hide mirrors it
		+ col * caustic_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, world_n, TIME);
}
