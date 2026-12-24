shader_type spatial;
render_mode depth_draw_always;
// Flood water in the valley (terrain_kit.glb "lake", UV.x the way to its
// edge): two sheets of real ripples running down the valley, silty colour by
// depth, foam in streaks and wherever something stands in it.

#include "res://shaders/terrain.gdshaderinc"

uniform sampler2D water_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D water_foam : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform vec3 shallow : source_color = vec3(0.29, 0.25, 0.17);
uniform vec3 deep : source_color = vec3(0.10, 0.10, 0.075);
uniform float speed = 6.0;  // m/s
uniform float from_z;  // it stands south of the dam only

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 run = vec2(0.0, TIME * speed);
	vec3 n = lay(texture(water_normal, (at.xz - run) / vec2(38.0, 25.0)).rg * 0.5
		+ texture(water_normal, (at.zx * 0.8 - run.yx * 0.6) / vec2(17.0, 25.0) + 0.3).rg * 0.5, 1.6);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(scene_depth, SCREEN_UV).r, 1.0);
	float under = max(VERTEX.z - behind.z / behind.w, 0.0);  // m of water along the view
	float foam = texture(water_foam, (at.xz - run * 0.9) / vec2(42.0, 28.0)).r
		* smoothstep(0.25, 0.75, texture(water_foam, (at.zx * 0.94 + at.xz * 0.34 - run.yx * 0.7) / vec2(270.0, 190.0)).r);
	float streaks = smoothstep(0.62, 0.95, foam) * 0.55 + smoothstep(2.2, 0.0, under) * smoothstep(0.1, 0.6, foam);
	ALBEDO = mix(mix(shallow, deep, 1.0 - exp(-under * 0.25)), vec3(0.62, 0.60, 0.55), clamp(streaks, 0.0, 1.0));
	ALPHA = clamp(0.35 + under * 0.4 + streaks, 0.0, 0.97) * (1.0 - smoothstep(0.93, 1.0, UV.x)) * smoothstep(from_z, from_z + 30.0, at.z);
	ROUGHNESS = mix(0.08, 0.6, clamp(streaks, 0.0, 1.0));
	SPECULAR = 0.6;
}
