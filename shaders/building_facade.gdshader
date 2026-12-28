shader_type spatial;
// Window glass of the building kit's panels and doors (MultiMesh): clear, a
// little dirty, the sky in it, and behind it a room (room.gdshaderinc). At
// night a seeded share of the rooms has its lamp on. Per-building values are
// instance uniforms on the MultiMeshInstance3D.

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/room.gdshaderinc"

instance uniform vec3 glass_color : source_color, instance_index(0) = vec3(0.1, 0.13, 0.17);
instance uniform float lit_chance : instance_index(1) = 0.3;
// How bright lit windows are (the time of day) and the share of them still on
// (city lights die as the fight goes on).
global uniform vec2 window_light;

varying flat float seed;
varying flat float broken;
varying vec2 pane;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	seed = fract(INSTANCE_CUSTOM.r);
	broken = step(1.0, INSTANCE_CUSTOM.r);  // Building._shatter
	pane = VERTEX.xy;
	LOOK_IN(seed);
	// No two panes hang quite true: each mirrors its own piece of the sky.
	NORMAL = normalize(NORMAL + (vec3(hash(vec2(seed, 0.17)), hash(vec2(seed, 0.57)), hash(vec2(seed, 0.91))) - 0.5) * 0.07);
}

void fragment() {
	float lit = step(1.0 - lit_chance * window_light.y, lamp_of(seed));
	float dirt = smoothstep(0.45, 0.85, mottle(pane * vec2(2.3, 0.5) + seed * 61.0));  // washed down in streaks
	light_room(room(length(VERTEX)), lit * max(window_light.x, 0.2), ALBEDO, EMISSION);
	float aside = dot(spot, vec3(face.z, 0.0, -face.x));
	float up = (spot.y / rooms.x + 0.93) / 0.67;  // of the lower sash, which is pushed up (kit_apartments, _house, _cottage)
	float open = step(0.0, aside) * step(up, inside.z);
	float glass = 1.0 - open;
	if (broken > 0.0) {
		vec2 left = shattered(pane * 2.2 + seed * 40.0);
		glass *= left.x;
		ALBEDO += left.y * 0.2 * glass;
	}
	vec3 tint = mix(vec3(1.0), glass_color / max(max(glass_color.r, glass_color.g), glass_color.b), 0.5);
	ALBEDO = mix(ALBEDO, mix(ALBEDO * tint, vec3(0.16, 0.15, 0.13), dirt * 0.4), glass);
	EMISSION *= mix(vec3(1.0), tint * (1.0 - 0.4 * dirt), glass);
	ROUGHNESS = mix(1.0, 0.06 + 0.22 * dirt, glass);
	METALLIC = 0.0;
	SPECULAR = 0.85 * glass;
	float sash = step(0.0, aside) * step(abs(up - inside.z), 0.06) * step(0.01, inside.z);
	ALBEDO = mix(ALBEDO, vec3(0.5), sash);
	EMISSION *= 1.0 - sash;
}
