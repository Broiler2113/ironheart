class_name EffectLibrary
extends RefCounted
## Named particle effects. Each spec lists particle layers plus an optional
## light flash and shockwave ring. Spawned through VfxManager pools.
## Layer keys: amount, life, vel [min,max], spread (deg), gravity, scale
## [min,max], curve (grow|shrink|puff), colors [..], blend (add|mix), sphere
## (emission radius), damping, collide, explosiveness, dir. Spec keys: pool,
## light, ring (torus radius), wave (refraction sphere radius); continuous
## specs may set pulse (heartbeat surges, see pulse_pressure()).
## Blood, oil and gibs (spec v2.2 3.2) are lit sprites from the sourced blood
## set: `sprite` (a SPRITES key), `fluid` (a FluidProfile id: the colour ramp
## runs from its fresh to its venous colour, `alpha` [start, end]) and
## `splash` (droplets vanish where they hit the ground, heightfield collision
## in VfxManager, and a splash plays there).

const ORGANIC: Array[StringName] = [&"blood_puff", &"blood_spray", &"gore_chunks", &"bone_shards", &"blood_fountain", &"wound_ooze", &"blood_mist"]
## Gibs: none under gore Reduced (spec v2.2 3.10).
const GIBS: Array[StringName] = [&"gore_chunks", &"bone_shards"]
## EffectBudget categories (spec v2.3 7.2); unlisted ones are dust.
const CATEGORY: Dictionary = {
	&"muzzle_flash": &"sparks", &"sparks": &"sparks", &"pale_sparks": &"sparks", &"shield_hit": &"sparks",
	&"electric_arcs": &"sparks", &"cockpit_sparks": &"sparks", &"spark_fountain": &"sparks", &"oil_spray": &"sparks",
	&"blood_puff": &"blood", &"blood_spray": &"blood", &"blood_mist": &"blood", &"gore_chunks": &"blood",
	&"bone_shards": &"blood", &"wound_ooze": &"blood", &"blood_fountain": &"blood", &"acid_splash": &"blood",
	&"explosion": &"fire", &"explosion_large": &"fire", &"plasma_burst": &"fire", &"fire": &"fire",
	&"dust_column": &"smoke", &"smoke_column": &"smoke", &"fire_tongues": &"fire", &"fire_embers": &"sparks", &"steam": &"smoke", &"coolant_spray": &"smoke",
	&"missile_trail": &"trails", &"thruster": &"trails", &"shell_casings": &"trails",
	&"rain": &"weather", &"snow": &"weather", &"sand": &"weather", &"ash": &"weather",
}
const BLOOD_DIR: String = "res://assets/textures/blood/"
## sprite -> [texture, h frames, v frames, plays as a flipbook (else each
## particle keeps one random frame), alpha scissor (else blended), stretched
## along its velocity (a tall quad facing the camera, else a billboard)]
const SPRITES: Dictionary = {
	&"drops": ["p_drops", 4, 4, false, true, true],
	&"burst": ["p_burst", 1, 1, false, false, false],
	&"mist": ["p_mist", 4, 4, false, false, false],
	&"splash": ["p_splash", 3, 2, true, false, false],
	&"chunks": ["p_chunks", 4, 4, false, true, false],
	&"shards": ["p_shards", 4, 4, false, true, false],
}
## A stretched sprite's quad (width, length).
const STRETCH: Vector2 = Vector2(0.5, 1.5)
## The splash a droplet leaves where it lands (sub-emitter on collision).
const SPLASH: Dictionary = {"amount": 24, "life": 0.4, "vel": [0.5, 2.0], "spread": 30.0, "gravity": 4.0,
	"scale": [0.6, 1.4], "curve": "none", "sprite": &"splash", "alpha": [1.0, 0.8]}
## The blood a flying chunk drips behind it (sub-emitter at a constant rate).
const DRIP: Dictionary = {"life": 0.6, "vel": [0.2, 1.5], "spread": 180.0, "gravity": 20.0, "scale": [0.12, 0.3],
	"curve": "none", "sprite": &"drops", "fluid": &"blood", "alpha": [1.0, 0.7]}
const WAVE_SHADER: Shader = preload("res://shaders/shockwave.gdshader")
const STREAK_SHADER: Shader = preload("res://shaders/particle_streak.gdshader")
const GLOW_STREAK_SHADER: Shader = preload("res://shaders/particle_streak_glow.gdshader")

const SPECS: Dictionary = {
	&"muzzle_flash": {"pool": 10, "layers": [
		{"amount": 8, "life": 0.07, "vel": [3.0, 10.0], "spread": 20.0, "scale": [1.0, 2.2], "curve": "shrink", "colors": [Color(1.0, 0.95, 0.7), Color(1.0, 0.5, 0.1, 0.0)], "blend": "add"}],
		"light": {"color": Color(1.0, 0.72, 0.35), "energy": 4.0, "range": 16.0, "time": 0.07}},
	&"sparks": {"pool": 24, "layers": [
		{"amount": 40, "life": 0.6, "vel": [10.0, 32.0], "spread": 60.0, "gravity": 25.0, "scale": [0.18, 0.4], "curve": "shrink", "colors": [Color(1.0, 0.9, 0.5), Color(1.0, 0.45, 0.1, 0.0)], "blend": "add", "streak": true, "collide": true, "bounce": 0.4}]},
	&"pale_sparks": {"pool": 24, "layers": [
		{"amount": 18, "life": 0.5, "vel": [8.0, 24.0], "spread": 55.0, "gravity": 20.0, "scale": [0.2, 0.45], "curve": "shrink", "colors": [Color(0.8, 0.9, 1.0), Color(0.4, 0.5, 0.9, 0.0)], "blend": "add"}]},
	&"blood_puff": {"pool": 24, "layers": [
		{"amount": 16, "life": 0.9, "vel": [6.0, 20.0], "spread": 45.0, "gravity": 18.0, "scale": [0.25, 0.7], "curve": "none", "sprite": &"drops", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true},
		{"amount": 4, "life": 0.45, "vel": [1.0, 5.0], "spread": 50.0, "gravity": 4.0, "scale": [1.5, 3.5], "curve": "puff", "sprite": &"burst", "fluid": &"blood", "alpha": [0.9, 0.0]}]},
	&"blood_spray": {"pool": 12, "layers": [
		{"amount": 70, "life": 1.8, "vel": [14.0, 42.0], "spread": 35.0, "gravity": 26.0, "scale": [0.4, 1.2], "curve": "none", "sprite": &"drops", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true},
		{"amount": 12, "life": 2.0, "vel": [2.0, 6.0], "spread": 90.0, "gravity": 1.5, "scale": [4.0, 9.0], "curve": "grow", "sprite": &"mist", "fluid": &"blood", "alpha": [0.7, 0.0], "sphere": 2.0}]},
	&"blood_mist": {"pool": 8, "layers": [
		{"amount": 20, "life": 2.5, "vel": [1.0, 5.0], "spread": 180.0, "gravity": 1.0, "scale": [6.0, 14.0], "curve": "grow", "sprite": &"mist", "fluid": &"blood", "alpha": [0.65, 0.0], "sphere": 4.0}]},
	&"gore_chunks": {"pool": 8, "layers": [
		{"amount": 24, "life": 2.5, "vel": [10.0, 30.0], "spread": 60.0, "gravity": 30.0, "scale": [0.8, 2.0], "curve": "none", "sprite": &"chunks", "colors": [Color(0.9, 0.78, 0.76), Color(0.55, 0.42, 0.4)], "collide": true}]},
	&"bone_shards": {"pool": 10, "layers": [
		{"amount": 18, "life": 1.8, "vel": [12.0, 30.0], "spread": 55.0, "gravity": 30.0, "scale": [0.4, 1.1], "curve": "none", "sprite": &"shards", "colors": [Color(1.0, 0.97, 0.9), Color(0.8, 0.76, 0.68)], "collide": true}]},
	&"oil_spray": {"pool": 12, "layers": [
		{"amount": 30, "life": 1.2, "vel": [8.0, 22.0], "spread": 30.0, "gravity": 22.0, "scale": [0.2, 0.6], "curve": "none", "sprite": &"drops", "fluid": &"oil", "alpha": [1.0, 1.0], "splash": true},
		{"amount": 6, "life": 1.4, "vel": [1.0, 4.0], "spread": 60.0, "gravity": 0.5, "scale": [2.0, 5.0], "curve": "grow", "sprite": &"mist", "fluid": &"oil", "alpha": [0.6, 0.0]}]},
	&"rubble_puff": {"pool": 24, "layers": [
		{"amount": 10, "life": 1.0, "vel": [2.0, 7.0], "spread": 50.0, "gravity": 2.0, "scale": [1.5, 3.5], "curve": "grow", "colors": [Color(0.55, 0.52, 0.48, 0.7), Color(0.45, 0.43, 0.4, 0.0)], "blend": "mix"},
		{"amount": 8, "life": 1.2, "vel": [6.0, 16.0], "spread": 55.0, "gravity": 25.0, "scale": [0.3, 0.7], "curve": "none", "colors": [Color(0.3, 0.29, 0.28), Color(0.25, 0.24, 0.23)], "blend": "mix", "collide": true}]},
	&"explosion": {"pool": 16, "layers": [
		{"amount": 26, "life": 0.7, "vel": [6.0, 18.0], "spread": 180.0, "gravity": -4.0, "scale": [3.0, 7.0], "curve": "puff", "colors": [Color(1.0, 0.9, 0.55), Color(1.0, 0.45, 0.1, 0.9), Color(0.25, 0.1, 0.05, 0.0)], "blend": "add", "sphere": 2.0},
		{"amount": 18, "life": 2.6, "vel": [3.0, 9.0], "spread": 180.0, "gravity": -3.0, "scale": [5.0, 11.0], "curve": "grow", "colors": [Color(0.2, 0.18, 0.16, 0.75), Color(0.1, 0.09, 0.08, 0.0)], "blend": "mix", "sphere": 3.0, "damping": 2.0},
		{"amount": 30, "life": 0.8, "vel": [20.0, 50.0], "spread": 180.0, "gravity": 20.0, "scale": [0.2, 0.45], "curve": "shrink", "colors": [Color(1.0, 0.85, 0.4), Color(1.0, 0.4, 0.1, 0.0)], "blend": "add", "streak": true, "collide": true, "bounce": 0.35},
		{"amount": 22, "life": 2.4, "vel": [10.0, 30.0], "spread": 65.0, "gravity": 28.0, "scale": [0.25, 0.8], "curve": "none", "colors": [Color(0.22, 0.2, 0.19), Color(0.16, 0.15, 0.14)], "blend": "mix", "collide": true, "bounce": 0.2, "fb": &"glass"},
		{"amount": 36, "life": 3.5, "vel": [2.0, 9.0], "spread": 180.0, "gravity": -1.2, "scale": [0.06, 0.16], "curve": "shrink", "colors": [Color(1.0, 0.75, 0.3), Color(1.0, 0.35, 0.05, 0.0)], "blend": "add", "sphere": 3.0, "damping": 0.8, "fb": &"none"},
		{"amount": 14, "life": 7.0, "vel": [7.0, 14.0], "spread": 10.0, "gravity": -1.5, "scale": [5.0, 12.0], "curve": "grow", "colors": [Color(0.18, 0.16, 0.15, 0.7), Color(0.12, 0.11, 0.1, 0.0)], "blend": "mix", "sphere": 2.0, "damping": 0.6, "fb": &"column"},
		{"amount": 18, "life": 2.2, "vel": [12.0, 26.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "gravity": 0.0, "scale": [3.0, 7.0], "curve": "grow", "colors": [Color(0.5, 0.46, 0.42, 0.6), Color(0.45, 0.42, 0.38, 0.0)], "blend": "mix", "damping": 4.0, "fb": &"dust"}],
		"light": {"color": Color(1.0, 0.6, 0.25), "energy": 9.0, "range": 45.0, "time": 0.35}, "ring": 18.0, "wave": 16.0},
	&"explosion_large": {"pool": 8, "layers": [
		{"amount": 50, "life": 1.2, "vel": [10.0, 30.0], "spread": 180.0, "gravity": -6.0, "scale": [8.0, 18.0], "curve": "puff", "colors": [Color(1.0, 0.9, 0.55), Color(1.0, 0.4, 0.08, 0.9), Color(0.2, 0.08, 0.04, 0.0)], "blend": "add", "sphere": 6.0},
		{"amount": 34, "life": 5.0, "vel": [4.0, 14.0], "spread": 180.0, "gravity": -5.0, "scale": [14.0, 28.0], "curve": "grow", "colors": [Color(0.16, 0.14, 0.13, 0.8), Color(0.08, 0.07, 0.07, 0.0)], "blend": "mix", "sphere": 8.0, "damping": 1.5},
		{"amount": 60, "life": 1.4, "vel": [30.0, 80.0], "spread": 180.0, "gravity": 22.0, "scale": [0.3, 0.8], "curve": "shrink", "colors": [Color(1.0, 0.85, 0.4), Color(1.0, 0.35, 0.1, 0.0)], "blend": "add", "streak": true, "collide": true, "bounce": 0.35},
		{"amount": 50, "life": 3.2, "vel": [20.0, 60.0], "spread": 65.0, "gravity": 28.0, "scale": [0.6, 2.0], "curve": "none", "colors": [Color(0.22, 0.2, 0.19), Color(0.16, 0.15, 0.14)], "blend": "mix", "collide": true, "bounce": 0.2, "fb": &"glass"},
		{"amount": 80, "life": 5.0, "vel": [3.0, 14.0], "spread": 180.0, "gravity": -1.0, "scale": [0.1, 0.25], "curve": "shrink", "colors": [Color(1.0, 0.75, 0.3), Color(1.0, 0.35, 0.05, 0.0)], "blend": "add", "sphere": 8.0, "damping": 0.6, "fb": &"none"},
		{"amount": 30, "life": 12.0, "vel": [12.0, 24.0], "spread": 10.0, "gravity": -1.5, "scale": [14.0, 30.0], "curve": "grow", "colors": [Color(0.16, 0.14, 0.13, 0.75), Color(0.1, 0.09, 0.09, 0.0)], "blend": "mix", "sphere": 5.0, "damping": 0.5, "fb": &"column"},
		{"amount": 36, "life": 3.5, "vel": [25.0, 55.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "gravity": 0.0, "scale": [8.0, 18.0], "curve": "grow", "colors": [Color(0.5, 0.46, 0.42, 0.65), Color(0.45, 0.42, 0.38, 0.0)], "blend": "mix", "damping": 3.0, "fb": &"dust"}],
		"light": {"color": Color(1.0, 0.55, 0.2), "energy": 16.0, "range": 120.0, "time": 0.6}, "ring": 60.0, "wave": 55.0},
	&"plasma_burst": {"pool": 8, "layers": [
		{"amount": 30, "life": 0.6, "vel": [8.0, 30.0], "spread": 180.0, "gravity": 0.0, "scale": [1.5, 4.0], "curve": "shrink", "colors": [Color(0.85, 0.97, 1.0), Color(0.3, 0.6, 1.0, 0.0)], "blend": "add", "sphere": 1.5},
		{"amount": 40, "life": 0.7, "vel": [20.0, 60.0], "spread": 180.0, "gravity": 10.0, "scale": [0.2, 0.5], "curve": "shrink", "colors": [Color(0.7, 0.95, 1.0), Color(0.2, 0.5, 1.0, 0.0)], "blend": "add"}],
		"light": {"color": Color(0.45, 0.75, 1.0), "energy": 10.0, "range": 40.0, "time": 0.3}, "ring": 14.0, "wave": 14.0},
	&"acid_splash": {"pool": 10, "layers": [
		{"amount": 30, "life": 1.0, "vel": [6.0, 20.0], "spread": 70.0, "gravity": 20.0, "scale": [0.8, 2.0], "curve": "puff", "colors": [Color(0.6, 1.0, 0.2), Color(0.3, 0.7, 0.1, 0.0)], "blend": "add", "collide": true},
		{"amount": 12, "life": 2.5, "vel": [1.0, 4.0], "spread": 90.0, "gravity": -2.0, "scale": [4.0, 9.0], "curve": "grow", "colors": [Color(0.4, 0.8, 0.2, 0.5), Color(0.2, 0.4, 0.1, 0.0)], "blend": "mix", "sphere": 3.0}],
		"light": {"color": Color(0.5, 1.0, 0.3), "energy": 3.0, "range": 25.0, "time": 0.4}},
	&"dust_cloud": {"pool": 10, "layers": [
		{"amount": 36, "life": 5.0, "vel": [4.0, 14.0], "spread": 85.0, "gravity": -0.5, "scale": [10.0, 26.0], "curve": "grow", "colors": [Color(0.5, 0.45, 0.4, 0.75), Color(0.42, 0.38, 0.34, 0.0)], "blend": "mix", "sphere": 8.0, "damping": 1.2}]},
	&"footstep_dust": {"pool": 16, "layers": [
		{"amount": 14, "life": 1.6, "vel": [3.0, 9.0], "spread": 80.0, "gravity": -0.3, "scale": [2.0, 5.0], "curve": "grow", "colors": [Color(0.5, 0.46, 0.42, 0.55), Color(0.45, 0.42, 0.38, 0.0)], "blend": "mix", "sphere": 2.0, "damping": 3.0}]},
	&"shield_hit": {"pool": 10, "layers": [
		{"amount": 26, "life": 0.4, "vel": [8.0, 22.0], "spread": 70.0, "gravity": 0.0, "scale": [0.3, 0.8], "curve": "shrink", "colors": [Color(0.7, 0.9, 1.0), Color(0.2, 0.5, 1.0, 0.0)], "blend": "add"}],
		"light": {"color": Color(0.4, 0.7, 1.0), "energy": 4.0, "range": 25.0, "time": 0.2}},
	&"electric_arcs": {"pool": 6, "layers": [
		{"amount": 50, "life": 0.35, "vel": [20.0, 60.0], "spread": 180.0, "gravity": 0.0, "scale": [0.15, 0.5], "curve": "shrink", "colors": [Color(0.9, 0.95, 1.0), Color(0.3, 0.5, 1.0, 0.0)], "blend": "add", "sphere": 4.0}],
		"light": {"color": Color(0.5, 0.7, 1.0), "energy": 12.0, "range": 60.0, "time": 0.5}},
	&"glass_shards": {"pool": 10, "layers": [
		{"amount": 24, "life": 1.6, "vel": [4.0, 14.0], "spread": 70.0, "gravity": 25.0, "scale": [0.2, 0.6], "curve": "none", "colors": [Color(0.75, 0.85, 0.9, 0.9), Color(0.6, 0.7, 0.8, 0.6)], "blend": "add", "collide": true}]},
	&"shell_casings": {"pool": 6, "layers": [
		{"amount": 10, "life": 1.4, "vel": [6.0, 10.0], "spread": 25.0, "gravity": 30.0, "scale": [0.15, 0.25], "curve": "none", "colors": [Color(0.85, 0.65, 0.25), Color(0.7, 0.5, 0.2)], "blend": "mix", "dir": Vector3(1, 0.4, 0.2), "collide": true}]},
	&"cockpit_sparks": {"pool": 6, "layers": [
		{"amount": 16, "life": 0.5, "vel": [1.5, 4.0], "spread": 60.0, "gravity": 6.0, "scale": [0.015, 0.035], "curve": "shrink", "colors": [Color(1.0, 0.9, 0.5), Color(1.0, 0.4, 0.1, 0.0)], "blend": "add"}],
		"light": {"color": Color(1.0, 0.7, 0.3), "energy": 1.5, "range": 2.5, "time": 0.12}},
	&"debris_dust": {"pool": 16, "layers": [
		{"amount": 12, "life": 3.0, "vel": [2.0, 8.0], "spread": 90.0, "gravity": 0.5, "scale": [6.0, 14.0], "curve": "grow", "colors": [Color(0.52, 0.48, 0.44, 0.6), Color(0.45, 0.42, 0.38, 0.0)], "blend": "mix", "sphere": 5.0, "damping": 1.5}]},
	&"wound_ooze": {"pool": 16, "layers": [
		{"amount": 6, "life": 1.4, "vel": [1.0, 4.0], "spread": 40.0, "gravity": 14.0, "scale": [0.3, 0.8], "curve": "none", "sprite": &"drops", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true}]},
	&"dust_column": {"pool": 8, "layers": [
		{"amount": 48, "life": 14.0, "vel": [10.0, 24.0], "spread": 24.0, "gravity": -1.4, "scale": [18.0, 46.0], "curve": "grow", "colors": [Color(0.56, 0.52, 0.48, 0.8), Color(0.45, 0.42, 0.39, 0.45), Color(0.38, 0.36, 0.34, 0.0)], "blend": "mix", "sphere": 12.0, "damping": 0.45}],
		"ring": 45.0},
	&"dust_wave": {"pool": 6, "layers": [
		{"amount": 46, "life": 7.0, "vel": [14.0, 34.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "gravity": -0.2, "scale": [10.0, 24.0], "curve": "grow", "colors": [Color(0.56, 0.52, 0.48, 0.8), Color(0.45, 0.42, 0.39, 0.0)], "blend": "mix", "sphere": 6.0, "damping": 1.6, "fb": &"dust"},
		{"amount": 20, "life": 14.0, "vel": [2.0, 6.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "gravity": -0.1, "scale": [20.0, 40.0], "curve": "grow", "colors": [Color(0.55, 0.51, 0.47, 0.45), Color(0.5, 0.47, 0.44, 0.0)], "blend": "mix", "sphere": 14.0, "damping": 0.5, "fb": &"dust"}]},
	&"dust_surge": {"pool": 16, "layers": [
		{"amount": 20, "life": 6.0, "vel": [16.0, 40.0], "spread": 12.0, "gravity": -0.3, "scale": [8.0, 18.0], "curve": "grow", "colors": [Color(0.56, 0.52, 0.48, 0.75), Color(0.45, 0.42, 0.39, 0.0)], "blend": "mix", "sphere": 4.0, "damping": 1.2, "fb": &"dust"}]},
	&"bird_scatter": {"pool": 8, "layers": [
		{"amount": 18, "life": 4.2, "vel": [12.0, 26.0], "spread": 55.0, "gravity": -1.2, "scale": [0.45, 0.9], "curve": "none", "colors": [Color(0.14, 0.14, 0.16, 0.95), Color(0.18, 0.18, 0.2, 0.0)], "blend": "mix", "sphere": 5.0}]},
}

## Continuous emitters (attached to things, toggled with `emitting`).
const CONTINUOUS: Dictionary = {
	&"missile_trail": {"amount": 40, "life": 0.9, "vel": [0.5, 2.0], "spread": 180.0, "gravity": -1.0, "scale": [0.8, 1.8], "curve": "grow", "colors": [Color(1.0, 0.8, 0.5, 0.9), Color(0.65, 0.62, 0.6, 0.5), Color(0.5, 0.5, 0.5, 0.0)], "blend": "mix"},
	&"steam": {"amount": 60, "life": 1.6, "vel": [8.0, 16.0], "spread": 25.0, "gravity": -3.0, "scale": [1.0, 3.5], "curve": "grow", "colors": [Color(0.95, 0.97, 1.0, 0.6), Color(0.9, 0.92, 0.95, 0.0)], "blend": "mix", "dir": Vector3(0, 1, 0.3)},
	&"thruster": {"amount": 70, "life": 0.25, "vel": [25.0, 45.0], "spread": 8.0, "gravity": 0.0, "scale": [0.6, 1.4], "curve": "shrink", "colors": [Color(0.85, 0.9, 1.0), Color(0.35, 0.55, 1.0, 0.6), Color(0.2, 0.3, 0.8, 0.0)], "blend": "add", "dir": Vector3(0, 0, 1)},
	&"fire": {"amount": 36, "life": 1.3, "vel": [3.0, 8.0], "spread": 20.0, "gravity": -6.0, "scale": [2.5, 6.0], "curve": "puff", "colors": [Color(1.0, 0.85, 0.4), Color(1.0, 0.4, 0.08, 0.8), Color(0.2, 0.08, 0.04, 0.0)], "blend": "add", "sphere": 5.0},
	&"fire_tongues": {"amount": 24, "life": 0.9, "vel": [6.0, 12.0], "spread": 8.0, "gravity": -8.0, "scale": [1.2, 3.0], "curve": "shrink", "colors": [Color(1.0, 0.85, 0.45, 0.9), Color(1.0, 0.35, 0.05, 0.0)], "blend": "add", "box": Vector3(2.0, 0.5, 2.0)},
	&"fire_embers": {"amount": 30, "life": 4.0, "vel": [3.0, 9.0], "spread": 25.0, "gravity": -2.0, "scale": [0.06, 0.15], "curve": "shrink", "colors": [Color(1.0, 0.75, 0.3), Color(1.0, 0.35, 0.05, 0.0)], "blend": "add", "sphere": 2.0, "damping": 0.3, "streak": true},
	&"smoke_column": {"amount": 28, "life": 9.0, "vel": [5.0, 9.0], "spread": 12.0, "gravity": -1.0, "scale": [9.0, 25.0], "curve": "grow", "colors": [Color(0.12, 0.11, 0.1, 0.65), Color(0.2, 0.19, 0.18, 0.0)], "blend": "mix", "sphere": 6.0, "damping": 0.2},
	&"blood_fountain": {"amount": 90, "life": 1.8, "vel": [12.0, 26.0], "spread": 18.0, "gravity": 24.0, "scale": [0.4, 1.1], "curve": "none", "sprite": &"drops", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true, "pulse": true},
	&"spark_fountain": {"amount": 50, "life": 0.6, "vel": [10.0, 22.0], "spread": 25.0, "gravity": 15.0, "scale": [0.2, 0.5], "curve": "shrink", "colors": [Color(0.8, 0.9, 1.0), Color(0.3, 0.5, 1.0, 0.0)], "blend": "add", "pulse": true},
	&"coolant_spray": {"amount": 70, "life": 0.9, "vel": [14.0, 24.0], "spread": 12.0, "gravity": 4.0, "scale": [0.4, 1.6], "curve": "grow", "colors": [Color(0.8, 0.95, 1.0, 0.8), Color(0.85, 0.9, 0.95, 0.0)], "blend": "mix"},
	&"rain": {"amount": 2500, "life": 1.2, "vel": [55.0, 65.0], "spread": 3.0, "gravity": 0.0, "scale": [0.08, 0.12], "curve": "none", "colors": [Color(0.7, 0.75, 0.8, 0.45), Color(0.7, 0.75, 0.8, 0.45)], "blend": "mix", "dir": Vector3(0.1, -1, 0), "box": Vector3(90, 2, 90)},
	&"snow": {"amount": 2000, "life": 7.0, "vel": [2.0, 4.0], "spread": 35.0, "gravity": 1.2, "scale": [0.1, 0.24], "curve": "none", "colors": [Color(0.95, 0.96, 1.0, 0.9), Color(0.9, 0.92, 0.98, 0.8)], "blend": "mix", "box": Vector3(110, 40, 110)},
	&"sand": {"amount": 2500, "life": 2.2, "vel": [20.0, 30.0], "spread": 12.0, "gravity": 0.5, "scale": [0.05, 0.14], "curve": "none", "colors": [Color(0.78, 0.62, 0.4, 0.55), Color(0.7, 0.55, 0.35, 0.45)], "blend": "mix", "dir": Vector3(1, -0.1, 0.3), "box": Vector3(90, 20, 90)},
	&"ash": {"amount": 1500, "life": 8.0, "vel": [1.0, 3.0], "spread": 60.0, "gravity": 0.6, "scale": [0.12, 0.3], "curve": "none", "colors": [Color(0.3, 0.28, 0.26, 0.8), Color(0.5, 0.3, 0.2, 0.6)], "blend": "mix", "box": Vector3(110, 40, 110)},
}

const FLIPBOOK_PATHS: Dictionary = {
	&"smoke": "res://assets/textures/vfx/fb_smoke.png",
	&"fire": "res://assets/textures/vfx/fb_fire.png",
	&"explosion": "res://assets/textures/vfx/fb_explosion.png",
	&"dust": "res://assets/textures/vfx/fb_dust_cloud.png",
	&"column": "res://assets/textures/vfx/fb_dust_column.png",
	&"muzzle": "res://assets/textures/vfx/fb_muzzle_flash.png",
	&"sparks": "res://assets/textures/vfx/fb_sparks.png",
	&"acid": "res://assets/textures/vfx/fb_acid_splash.png",
	&"electric": "res://assets/textures/vfx/fb_electric_arc.png",
	&"glass": "res://assets/textures/vfx/fb_glass_shards.png",
}
const RING_TEX_PATH: String = "res://assets/textures/vfx/shockwave_ring.png"
const WAVE_NRM_PATH: String = "res://assets/textures/vfx/shockwave_distort_normal.png"

static var _soft_tex: Texture2D = null
static var _fb_cache: Dictionary = {}
static var _ring_tex: Texture2D = null
static var _wave_mat: ShaderMaterial = null
static var _draw_cache: Dictionary = {}


static func _flipbook_for(effect: StringName, layer_idx: int) -> StringName:
	match effect:
		&"muzzle_flash":
			return &"muzzle"
		&"sparks", &"pale_sparks", &"cockpit_sparks", &"spark_fountain":
			return &"sparks"
		&"glass_shards":
			return &"glass"
		&"rubble_puff":
			return &"dust" if layer_idx == 0 else &"glass"
		&"explosion", &"explosion_large":
			return [&"explosion", &"smoke", &"sparks"][mini(layer_idx, 2)] as StringName
		&"plasma_burst", &"shield_hit", &"electric_arcs":
			return &"electric"
		&"acid_splash":
			return &"acid"
		&"dust_cloud", &"footstep_dust", &"debris_dust", &"sand", &"snow":
			return &"dust"
		&"dust_column", &"smoke_column":
			return &"column"
		&"fire", &"fire_tongues", &"thruster":
			return &"fire"
		&"missile_trail", &"steam", &"coolant_spray", &"ash":
			return &"smoke"
		_:
			return &""


static func flipbook_texture(kind: StringName) -> Texture2D:
	if kind == &"" or not FLIPBOOK_PATHS.has(kind):
		return null
	if not _fb_cache.has(kind):
		var p: String = str(FLIPBOOK_PATHS[kind])
		_fb_cache[kind] = load(p) as Texture2D if ResourceLoader.exists(p) else null
	return _fb_cache[kind] as Texture2D


static func soft_texture() -> Texture2D:
	if _soft_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
		g.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		g.add_point(0.45, Color(1.0, 1.0, 1.0, 0.55))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_soft_tex = t
	return _soft_tex


static func has_effect(effect: StringName) -> bool:
	return SPECS.has(effect)


static func is_organic(effect: StringName) -> bool:
	return effect in ORGANIC


## The EffectBudget category an effect counts against (dust by default).
static func category(effect: StringName) -> StringName:
	return CATEGORY.get(effect, &"dust") as StringName


## Builds one pooled instance of a one-shot effect.
static func build(effect: StringName, particle_mult: float) -> Node3D:
	var spec: Dictionary = SPECS[effect]
	var root := Node3D.new()
	root.name = String(effect)
	var life: float = 0.0
	var total: int = 0
	var layers: Array = spec["layers"]
	for li: int in layers.size():
		var layer: Dictionary = layers[li] as Dictionary
		var p: GPUParticles3D = make_particles(layer, particle_mult, true, layer.get("fb", _flipbook_for(effect, li)) as StringName)
		root.add_child(p)
		life = maxf(life, float(layer["life"]))
		total += p.amount + (p.get_node(^"Splash") as GPUParticles3D).amount if p.has_node(^"Splash") else p.amount
	if spec.has("light"):
		var ls: Dictionary = spec["light"]
		var light := OmniLight3D.new()
		light.light_color = ls["color"] as Color
		light.omni_range = float(ls["range"])
		light.light_energy = 0.0
		light.shadow_enabled = false
		light.visible = false
		root.add_child(light)
		root.set_meta(&"light", light)
		root.set_meta(&"light_energy", float(ls["energy"]))
		root.set_meta(&"light_time", float(ls["time"]))
	if spec.has("ring"):
		var ring := MeshInstance3D.new()
		if _ring_tex == null and ResourceLoader.exists(RING_TEX_PATH):
			_ring_tex = load(RING_TEX_PATH) as Texture2D
		if _ring_tex != null:
			var pm := PlaneMesh.new()
			pm.size = Vector2(2.0, 2.0)
			ring.mesh = pm
		else:
			var tm := TorusMesh.new()
			tm.inner_radius = 0.92
			tm.outer_radius = 1.0
			tm.rings = 24
			tm.ring_segments = 6
			ring.mesh = tm
		var rm := MeshUtil.unshaded(Color(1.0, 0.85, 0.62, 0.55), true)
		rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		rm.cull_mode = BaseMaterial3D.CULL_DISABLED
		if _ring_tex != null:
			rm.albedo_texture = _ring_tex
		ring.material_override = rm
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.visible = false
		root.add_child(ring)
		root.set_meta(&"ring", ring)
		root.set_meta(&"ring_radius", float(spec["ring"]))
	if spec.has("wave"):
		var wave := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 24
		sm.rings = 12
		wave.mesh = sm
		if _wave_mat == null:
			_wave_mat = ShaderMaterial.new()
			_wave_mat.shader = WAVE_SHADER
			if ResourceLoader.exists(WAVE_NRM_PATH):
				var dn: Texture2D = load(WAVE_NRM_PATH) as Texture2D
				if dn != null:
					_wave_mat.set_shader_parameter(&"distort_normal", dn)
					_wave_mat.set_shader_parameter(&"has_distort", true)
		wave.material_override = _wave_mat
		wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wave.visible = false
		root.add_child(wave)
		root.set_meta(&"wave", wave)
		root.set_meta(&"wave_radius", float(spec["wave"]))
	root.set_meta(&"life", life)
	root.set_meta(&"particles", total)
	return root


static func continuous(effect: StringName, particle_mult: float = 1.0) -> GPUParticles3D:
	var p: GPUParticles3D = make_particles(CONTINUOUS[effect] as Dictionary, particle_mult, false,
		(CONTINUOUS[effect] as Dictionary).get("fb", _flipbook_for(effect, 0)) as StringName)
	p.name = String(effect)
	return p


static func missile_trail() -> GPUParticles3D:
	return continuous(&"missile_trail", 1.0)


static func make_particles(layer: Dictionary, particle_mult: float, one_shot: bool, fb_kind: StringName = &"") -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = maxi(1, int(round(float(layer["amount"]) * particle_mult)))
	p.lifetime = float(layer["life"])
	p.one_shot = one_shot
	p.explosiveness = float(layer.get("explosiveness", 1.0 if one_shot else 0.0))
	p.local_coords = false
	p.emitting = false
	p.fixed_fps = 0
	p.interpolate = true
	var reach: float = float((layer["vel"] as Array)[1]) * float(layer["life"]) + 20.0
	p.visibility_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var sprite: StringName = layer.get("sprite", &"") as StringName
	var fluid_id: StringName = layer.get("fluid", &"") as StringName
	var fluid: FluidProfile = FluidProfile.get_profile(fluid_id) if fluid_id != &"" else null
	var fb_tex: Texture2D = flipbook_texture(fb_kind) if sprite == &"" else null
	var m := ParticleProcessMaterial.new()
	m.direction = layer.get("dir", Vector3.UP) as Vector3
	m.spread = float(layer.get("spread", 30.0))
	m.flatness = float(layer.get("flat", 0.0))  # 1: a ring in the plane across "dir" (ground billows)
	m.initial_velocity_min = float((layer["vel"] as Array)[0])
	m.initial_velocity_max = float((layer["vel"] as Array)[1])
	m.gravity = Vector3(0.0, -float(layer.get("gravity", 0.0)), 0.0)
	m.damping_min = float(layer.get("damping", 0.0))
	m.damping_max = float(layer.get("damping", 0.0))
	m.scale_min = float((layer["scale"] as Array)[0])
	m.scale_max = float((layer["scale"] as Array)[1])
	var stretch: bool = sprite != &"" and bool((SPRITES[sprite] as Array)[5])
	m.angle_min = 0.0
	m.angle_max = 0.0 if stretch else 360.0
	var streak: bool = bool(layer.get("streak", false))  # sparks and shrapnel: a glowing streak along the velocity
	if stretch or streak:
		p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	if streak:
		m.angle_max = 0.0
	if fb_tex != null or (sprite != &"" and bool((SPRITES[sprite] as Array)[3])):
		m.anim_speed_min = 1.0
		m.anim_speed_max = 1.0
	elif sprite != &"":
		m.anim_offset_max = 1.0  # each particle keeps one frame of the atlas
	if layer.has("box"):
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		m.emission_box_extents = layer["box"] as Vector3
	elif layer.has("sphere"):
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = float(layer["sphere"])
	var curve_kind: String = String(layer.get("curve", "none"))
	if curve_kind != "none":
		var c := Curve.new()
		match curve_kind:
			"grow":
				c.add_point(Vector2(0.0, 0.35))
				c.add_point(Vector2(1.0, 1.0))
			"shrink":
				c.add_point(Vector2(0.0, 1.0))
				c.add_point(Vector2(1.0, 0.0))
			_:
				c.add_point(Vector2(0.0, 0.3))
				c.add_point(Vector2(0.25, 1.0))
				c.add_point(Vector2(1.0, 0.8))
		var ct := CurveTexture.new()
		ct.curve = c
		m.scale_curve = ct
	var colors: Array = layer.get("colors", [])
	if fluid:
		var al: Array = layer.get("alpha", [1.0, 1.0])
		colors = [Color(fluid.fresh, float(al[0])), Color(fluid.venous, float(al[1]))]
	var g := Gradient.new()
	g.set_color(0, colors[0] as Color)
	g.set_color(1, colors[colors.size() - 1] as Color)
	if colors.size() > 2:
		g.add_point(0.35, colors[1] as Color)
	var gt := GradientTexture1D.new()
	gt.gradient = g
	m.color_ramp = gt
	if bool(layer.get("splash", false)):
		# Droplets vanish where they land and a splash plays there.
		m.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
		m.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_AT_COLLISION
		m.sub_emitter_amount_at_collision = 1
		var sl: Dictionary = SPLASH.duplicate()
		sl["fluid"] = fluid_id
		var sub: GPUParticles3D = make_particles(sl, particle_mult, false)
		sub.name = "Splash"
		sub.visibility_aabb = p.visibility_aabb
		sub.emitting = true
		p.add_child(sub)
		p.sub_emitter = ^"Splash"
	elif bool(layer.get("collide", false)):
		m.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
		m.collision_bounce = float(layer.get("bounce", 0.05))
		m.collision_friction = 0.9
	if float(layer.get("drip", 0.0)) > 0.0:  # chunks: a blood trail behind each
		m.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_CONSTANT
		m.sub_emitter_frequency = float(layer["drip"])
		var dl: Dictionary = DRIP.duplicate()
		dl["amount"] = maxi(8, int(float(layer["amount"]) * float(layer["drip"]) * 0.5))
		var drip: GPUParticles3D = make_particles(dl, particle_mult, false)
		drip.name = "Drip"
		drip.visibility_aabb = p.visibility_aabb
		drip.emitting = true
		p.add_child(drip)
		p.sub_emitter = ^"Drip"
	p.process_material = m
	m.set_meta(&"base", [m.scale_min, m.scale_max, m.initial_velocity_min, m.initial_velocity_max, m.emission_sphere_radius])
	var trail: bool = float(layer.get("trail", 0.0)) > 0.0
	if trail:  # strands: lit ribbons that stretch behind their heads and break when they die
		p.trail_enabled = true
		p.trail_lifetime = float(layer["trail"])
		stretch = false
		streak = false

	var key: String = "%s|%s|%s|%s|%s|%s|%s" % [String(layer.get("blend", "mix")), str(layer.get("collide", false)),
		String(fb_kind) if fb_tex != null else "soft", sprite, fluid_id, streak, trail]
	if not _draw_cache.has(key):
		var q: PrimitiveMesh
		if trail:
			q = _ribbon()
		else:
			var quad := QuadMesh.new()
			quad.size = STRETCH if stretch or streak else Vector2.ONE
			q = quad
		var dm := StandardMaterial3D.new()
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		dm.billboard_keep_scale = true  # else every particle draws at 1 m
		dm.vertex_color_use_as_albedo = true
		if trail:  # lit and glossy along the strand, seen from both sides
			dm.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
			dm.use_particle_trails = true
			dm.cull_mode = BaseMaterial3D.CULL_DISABLED
			dm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			dm.roughness = fluid.fresh_roughness if fluid else 0.2
			dm.metallic_specular = fluid.specular if fluid else 0.6
			dm.vertex_color_is_srgb = true
		if sprite != &"":
			# Lit, glossy, with the sprite's normal map (spec v2.2 3.2).
			var sp: Array = SPRITES[sprite]
			dm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			dm.albedo_texture = load(BLOOD_DIR + String(sp[0]) + ".png") as Texture2D
			dm.normal_enabled = true
			dm.normal_texture = load(BLOOD_DIR + String(sp[0]) + "_n.png") as Texture2D
			dm.particles_anim_h_frames = int(sp[1])
			dm.particles_anim_v_frames = int(sp[2])
			dm.particles_anim_loop = false
			dm.roughness = fluid.fresh_roughness if fluid else 0.55
			dm.metallic_specular = fluid.specular if fluid else 0.4
			dm.vertex_color_is_srgb = true
			if fluid:  # translucent: sunlight comes through from behind
				dm.backlight_enabled = true
				dm.backlight = fluid.fresh * 0.8
		elif fb_tex != null:
			dm.albedo_texture = fb_tex
			dm.particles_anim_h_frames = 8
			dm.particles_anim_v_frames = 8
			dm.particles_anim_loop = false
		else:
			dm.albedo_texture = soft_texture()
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if sprite != &"" and bool((SPRITES[sprite] as Array)[4]):
			dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			dm.alpha_scissor_threshold = 0.4
		if String(layer.get("blend", "mix")) == "add":
			dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		q.material = dm
		if stretch:
			var sm := ShaderMaterial.new()
			sm.shader = STREAK_SHADER
			sm.set_shader_parameter(&"albedo_tex", dm.albedo_texture)
			sm.set_shader_parameter(&"normal_tex", dm.normal_texture)
			sm.set_shader_parameter(&"frames", Vector2i(dm.particles_anim_h_frames, dm.particles_anim_v_frames))
			sm.set_shader_parameter(&"roughness", dm.roughness)
			sm.set_shader_parameter(&"specular", dm.metallic_specular)
			sm.set_shader_parameter(&"scissor", dm.alpha_scissor_threshold)
			q.material = sm
		elif streak:
			var gm := ShaderMaterial.new()
			gm.shader = GLOW_STREAK_SHADER
			gm.set_shader_parameter(&"albedo_tex", dm.albedo_texture)
			gm.set_shader_parameter(&"frames", Vector2i(dm.particles_anim_h_frames, dm.particles_anim_v_frames))
			q.material = gm
		_draw_cache[key] = q
	p.draw_pass_1 = _draw_cache[key] as Mesh
	return p


## Fountain pressure: heartbeat surges that die away over `duration` (0 =
## steady surges).
static func pulse_pressure(t: float, duration: float, hz: float = 1.2, decay: float = 1.5) -> float:
	var d: float = pow(clampf(1.0 - t / duration, 0.0, 1.0), decay) if duration > 0.0 else 1.0
	return d if hz <= 0.0 else d * (0.35 + 0.65 * pow(maxf(sin(t * TAU * hz), 0.0), 2.0))


## The strand mesh: a crossed ribbon tapering at both ends (a new one per
## material, as the mesh holds it).
static func _ribbon() -> RibbonTrailMesh:
	var rm := RibbonTrailMesh.new()
	rm.shape = RibbonTrailMesh.SHAPE_CROSS
	rm.size = 1.0
	rm.sections = 6
	rm.section_segments = 1
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.1))
	c.add_point(Vector2(0.3, 1.0))
	c.add_point(Vector2(1.0, 0.15))
	rm.curve = c
	return rm


## Rescales a layer's launch speed only (fountain pressure).
static func set_layer_velocity(p: GPUParticles3D, s: float) -> void:
	var m: ParticleProcessMaterial = p.process_material as ParticleProcessMaterial
	var base: Array = m.get_meta(&"base") as Array
	m.initial_velocity_min = float(base[2]) * s
	m.initial_velocity_max = float(base[3]) * s


## Rescales a pooled particle layer's size, speed and emission radius.
static func set_layer_scale(p: GPUParticles3D, s: float) -> void:
	var m: ParticleProcessMaterial = p.process_material as ParticleProcessMaterial
	var base: Array = m.get_meta(&"base") as Array
	m.scale_min = float(base[0]) * s
	m.scale_max = float(base[1]) * s
	m.initial_velocity_min = float(base[2]) * s
	m.initial_velocity_max = float(base[3]) * s
	m.emission_sphere_radius = float(base[4]) * s
