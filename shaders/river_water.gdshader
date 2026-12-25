shader_type spatial;
render_mode depth_draw_always;
// The dam valley's water on terrain_kit.glb "lake" (UV.x the way to its edge):
// two sheets of real ripples running down the valley, silty colour by depth,
// foam in streaks and wherever something stands in it. On an upright sheet it
// falls.

#include "res://shaders/terrain.gdshaderinc"
#include "res://shaders/mirror.gdshaderinc"
#include "res://shaders/caustics.gdshaderinc"
#include "res://shaders/ripples.gdshaderinc"

uniform sampler2D water_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform vec3 shallow : source_color = vec3(0.29, 0.25, 0.17);
uniform vec3 deep : source_color = vec3(0.10, 0.10, 0.075);
uniform float speed = 6.0;  // m/s
uniform float churn;  // how white it is all over
// The box it stands in (m from the sheet's middle), over how many m it ends there.
uniform vec3 lo = vec3(-1e5);
uniform vec3 hi = vec3(1e5);
uniform float soft = 0.05;

varying vec3 at;
varying vec3 off;
varying flat float falls;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	off = at - MODEL_MATRIX[3].xyz;
	falls = step(normalize(mat3(MODEL_MATRIX) * NORMAL).y, 0.5);
}

void fragment() {
	vec3 inside = smoothstep(lo - soft, lo, off) * (1.0 - smoothstep(hi, hi + soft, off));
	float shown = (1.0 - smoothstep(0.93, 1.0, UV.x)) * inside.x * inside.y * inside.z;
	if (shown < 0.01) {
		discard;  // or it would hide what is under it: its depth is drawn
	}
	vec2 p = mix(at.xz, vec2(at.x * 3.0, -at.y * 0.6), falls);
	vec2 run = vec2(0.0, TIME * speed);
	vec3 n = lay(texture(water_normal, (p - run) / vec2(38.0, 25.0)).rg * 0.5
		+ texture(water_normal, (p.yx * 0.8 - run.yx * 0.6) / vec2(17.0, 25.0) + 0.3).rg * 0.5, 1.6);
	vec4 wave = ripple(at.xz, length(fwidth(at.xz))) * (1.0 - falls);
	n = normalize(n - vec3(wave.x, 0.0, wave.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(n, vec3(n.x, -n.z, n.y), falls), 0.0)).xyz);
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(scene_depth, SCREEN_UV).r, 1.0);
	float under = max(VERTEX.z - behind.z / behind.w, 0.0);  // m of water along the view
	float foam = texture(water_foam, (p - run * 0.9) / vec2(42.0, 28.0)).r
		* smoothstep(0.25, 0.75, texture(water_foam, (p.yx * 0.94 + p * 0.34 - run.yx * 0.7) / vec2(270.0, 190.0)).r);
	float streaks = smoothstep(0.62 - churn, 0.95 - churn, foam) * (0.55 + churn) + smoothstep(2.2, 0.0, under) * smoothstep(0.1, 0.6, foam) + froth(at.xz, wave.a);
	float froth = 0.3 + 0.7 * texture(water_foam, (p - run * 1.1) / vec2(13.0, 10.0)).r;
	float white = clamp(streaks, 0.0, 1.0);
	ALBEDO = mix(mix(shallow, deep, 1.0 - exp(-under * 0.25)), vec3(0.62, 0.60, 0.55) * froth, white);
	ALPHA = clamp(0.35 + under * 0.4 + streaks, 0.0, 0.97) * shown;
	ROUGHNESS = mix(0.08, 0.6, white);
	SPECULAR = 0.6;
	if (falls < 0.5) {
		RADIANCE = in_mirror(SCREEN_UV, at.y, n.xz * 0.07 + thrown(wave.xy, VIEW_MATRIX, PROJECTION_MATRIX, dot(VIEW, VIEW_MATRIX[1].xyz)), 0.0, FRAGCOORD.xy, dot(VIEW, VIEW_MATRIX[1].xyz)) * vec4(vec3(1.0), 1.0 - white);
		// The sun's nets on the bed, thinner the more water lies over it.
		vec3 bed = (INV_VIEW_MATRIX * vec4(behind.xyz / behind.w, 1.0)).xyz;
		float down = max(at.y - bed.y, 0.0);
		if (down < 14.0) {
			EMISSION = water_glint.rgb * shallow * caustic(bed.xz + n.xz * 0.6, TIME) * exp(-down * 0.28) * smoothstep(0.0, 0.8, down) * (1.0 - white) * shown;
		}
	}
}
