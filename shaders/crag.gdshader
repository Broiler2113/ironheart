shader_type spatial;
render_mode world_vertex_coords;
// Peaks and vents (terrain_kit.glb): the real cliff scan the mesh is shaped
// by gives its colours and finer relief (mirrored tiles, as derive_terrain.py
// lays them); a rock set adds the close-up grain and covers the flat tops;
// the ground it stands on runs a little up its foot; snow lies on what faces
// up and piles up in the `fields`.

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/caustics.gdshaderinc"

uniform sampler2D scan_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float own_rock = 0.0;  // 1: the rock set's colours, not the scan's
uniform vec3 tint : source_color = vec3(1.0);
uniform int foot = 5;  // the ground's layer
uniform float tile = 9.0;  // m of the rock set
uniform vec4 fields[32];  // snow slabs: where (m) and how wide; 0 wide once they slid

varying vec3 at;
varying vec3 facing;
varying float piled;

void vertex() {
	float near = 0.0;
	for (int i = 0; i < 32; i++) {
		near = max(near, 1.0 - distance(VERTEX, fields[i].xyz) / max(fields[i].w, 0.01));
	}
	piled = smoothstep(0.0, 0.5, near);
	facing = normalize(NORMAL);
	VERTEX += normalize(facing + vec3(0.0, 0.6, 0.0)) * piled * 1.8;
	at = VERTEX;
}

vec3 mean_in(sampler2D t) {
	return max(textureLod(t, vec2(0.5), 12.0).rgb, vec3(0.01));
}

void fragment() {
	vec2 turn = mod(UV, 2.0) - 1.0;
	vec3 share = pow(abs(facing), vec3(5.0));
	share /= share.x + share.y + share.z;
	vec3 grain = texture(rock_albedo, at.zy / tile).rgb * share.x + texture(rock_albedo, at.xz / tile).rgb * share.y
		+ texture(rock_albedo, at.xy / tile).rgb * share.z;
	vec2 bump = (texture(rock_normal, at.zy / tile).rg * share.x + texture(rock_normal, at.xz / tile).rg * share.y
		+ texture(rock_normal, at.xy / tile).rg * share.z) * 2.0 - 1.0;
	vec3 scan = texture(scan_albedo, abs(turn)).rgb;
	vec3 walls = mix(scan * grain / mean_in(rock_albedo), grain * dot(scan, vec3(1.0)) / dot(mean_in(scan_albedo), vec3(1.0)), own_rock);
	float level = smoothstep(0.55, 0.85, facing.y);
	ALBEDO = mix(walls, grain * mix(mean_in(scan_albedo) / mean_in(rock_albedo), vec3(1.0), own_rock), level) * tint;
	float buried = smoothstep(5.0, 0.5, at.y + (dot(scan, vec3(1.0)) - 0.4) * 5.0);
	ALBEDO = mix(ALBEDO, texture(layers, vec3(at.xz / TILE[foot], float(foot))).rgb, buried);
	vec2 relief = (texture(scan_normal, abs(turn)).rg * 2.0 - 1.0) * sign(turn) * (1.0 - level);
	NORMAL_MAP = vec3(clamp(relief + bump * 0.7, -1.0, 1.0) * 0.5 + 0.5, 1.0);
	float lies = smoothstep(0.95 - snow * 0.75, 1.1 - snow * 0.75, facing.y + (relief.y + bump.y) * 0.35) * step(0.01, snow);
	lies = max(lies, smoothstep(0.28, 0.42, piled + (relief.y + bump.y) * 0.2));
	NORMAL_MAP = mix(NORMAL_MAP, vec3(0.5, 0.5, 1.0), lies * 0.6);
	ALBEDO = mix(ALBEDO, texture(snow_albedo, at.xz / 11.0).rgb * 1.6, lies);
	// Its roughness and hollows from the side it mostly shows; water stains run down it.
	vec2 side = share.y > 0.5 ? at.xz : (share.x > share.z ? at.zy : at.xy);
	vec3 orm = texture(rock_orm, side / tile).rgb;
	float run = mottle(share.y > 0.5 ? at.xz * 0.13 : vec2(side.x * 0.45, at.y * 0.05));
	ALBEDO *= mix(0.7 + 0.6 * run, 1.0, lies);
	AO = mix(orm.r, 1.0, lies);
	ROUGHNESS = mix(clamp(orm.g + (0.5 - run) * 0.3, 0.2, 1.0) * (1.0 - 0.5 * weather_wetness), 0.8, lies);
	SPECULAR = 0.35;
	BACKLIGHT = vec3(0.10, 0.13, 0.17) * lies;  // snow lets some light through
	EMISSION = ALBEDO * caustic_light(at, facing, TIME);
}
