class_name EffectLibrary
extends RefCounted
## Named particle effects. Each spec lists particle layers (a later one draws
## over an earlier one) plus an optional light flash. Spawned through
## VfxManager pools.
## Layer keys: amount, life, vel [min,max], spread (deg), gravity, scale
## [min,max], curve (grow|shrink|puff|swell), colors [..], blend (add|mix),
## sphere (emission radius), box, damping, collide, explosiveness, dir, fb (a
## FLIPBOOKS sprite). Spec keys: pool, light; continuous specs may set pulse (heartbeat surges, see pulse_pressure()).
## Blood, oil and gibs (spec v2.2 3.2) are lit sprites from the sourced blood
## set: `sprite` (a SPRITES key), `fluid` (a FluidProfile id: the colour ramp
## runs from its fresh to its venous colour, `alpha` [start, end]) and
## `splash` (droplets vanish where they hit the ground, heightfield collision
## in VfxManager, and a splash plays there).
## `energy` is how many times brighter than white a glowing layer burns: past
## TimeOfDayDef.glow_from it blooms.
## A `cabin` layer (streaks) is inside with the pilot, drawn like the cabin.
## Smoke, fire and dust are `puff` layers (a PUFFS sheet, fx_puff.gdshader):
## lit cards of filmed footage, that part of it `from`..`to`; `heat` how
## brightly its fire shines (none: smoke or dust), `gas` what burns (GASES),
## `cool` the shares of its life between which the fire goes out, `along`
## stands it along its way, so many times as long as wide, `turn` how far it
## may be turned (deg), `soft` how gently it meets what it touches (m). A puff
## is slowed by the air: `drag` (1/m: a jet of speed v halves it in v's own
## log 2 / drag metres), rises at `rise` m/s once spent and drifts with the wind.

const ORGANIC: Array[StringName] = [&"blood_puff", &"blood_spray", &"gore_chunks", &"bone_shards", &"blood_fountain", &"wound_ooze", &"blood_mist"]
## Gibs: none under gore Reduced (spec v2.2 3.10).
const GIBS: Array[StringName] = [&"gore_chunks", &"bone_shards"]
## EffectBudget categories (spec v2.3 7.2); unlisted ones are dust.
const CATEGORY: Dictionary = {
	&"muzzle_flash": &"fire", &"muzzle_blast": &"fire", &"plasma_flash": &"fire", &"launch_blast": &"smoke", &"sparks": &"sparks", &"pale_sparks": &"sparks", &"shield_hit": &"sparks",
	&"electric_arcs": &"sparks", &"cockpit_sparks": &"sparks", &"spark_fountain": &"sparks", &"oil_spray": &"sparks", &"car_crash": &"sparks",
	&"blood_puff": &"blood", &"blood_spray": &"blood", &"blood_mist": &"blood", &"gore_chunks": &"blood",
	&"bone_shards": &"blood", &"wound_ooze": &"blood", &"blood_fountain": &"blood", &"acid_splash": &"blood", &"acid_boil": &"blood",
	&"explosion": &"fire", &"explosion_large": &"fire", &"plasma_burst": &"fire", &"flame_burst": &"fire", &"flame_spit": &"fire", &"flame_jet": &"fire", &"flame_roll": &"fire", &"fire_breath": &"fire", &"fire": &"fire",
	&"dust_column": &"smoke", &"smoke_column": &"smoke", &"smoke_screen": &"smoke", &"fire_tongues": &"fire", &"fire_embers": &"sparks", &"steam": &"smoke", &"acid_fumes": &"smoke", &"coolant_spray": &"smoke",
	&"missile_trail": &"trails", &"shell_trail": &"trails", &"plasma_trail": &"trails", &"acid_trail": &"trails", &"gun_smoke": &"smoke",
	&"thruster": &"trails", &"shell_casings": &"trails",
	&"rain": &"weather", &"snow": &"weather", &"sand": &"weather", &"ash": &"weather",
}
## What raises dust -> the splash it makes on water instead (BiomeWorld.splash; at scale 1).
const WET: Dictionary = {
	&"footstep_dust": 0.5, &"rubble_puff": 0.1, &"debris_dust": 0.8, &"dust_cloud": 1.2, &"dust_wave": 3.0, &"dust_surge": 1.5,
}
const BLOOD_DIR: String = "res://assets/textures/blood/"
## sprite -> [texture, h frames, v frames, plays as a flipbook (else each
## particle keeps one random frame), alpha scissor (else blended), stretched
## along its velocity (a tall quad facing the camera, else a billboard)]
const SPRITES: Dictionary = {
	&"strands": ["p_strands", 4, 4, false, true, true],  # blood: cut from the same drawings as its decals
	&"star": ["p_star", 2, 2, false, false, false],
	&"fine": ["p_fine", 4, 4, false, false, false],
	&"drops": ["p_drops", 4, 4, false, true, true],  # water, oil and acid
	&"burst": ["p_burst", 1, 1, false, false, false],
	&"sheet": ["p_burst", 1, 1, false, false, true],  # water thrown up
	&"mist": ["p_mist", 4, 4, false, false, false],
	&"splash": ["p_splash", 3, 2, true, false, false],
}
## A stretched sprite's quad (width, length).
const STRETCH: Vector2 = Vector2(0.5, 1.5)
## The splash a droplet leaves where it lands (sub-emitter on collision).
const RING_SPEED: float = 60.0  ## how fast the front of a "shock_ring" runs at scale 1
const SPLASH: Dictionary = {"amount": 24, "life": 0.4, "vel": [0.5, 2.0], "spread": 30.0, "gravity": 4.0,
	"scale": [0.6, 1.4], "curve": "none", "sprite": &"splash", "alpha": [1.0, 0.8]}
## The blood a flying chunk drips behind it (sub-emitter at a constant rate).
const DRIP: Dictionary = {"life": 0.6, "vel": [0.2, 1.5], "spread": 180.0, "gravity": 20.0, "scale": [0.12, 0.3],
	"curve": "none", "sprite": &"strands", "fluid": &"blood", "alpha": [1.0, 0.7]}
## The smoke a burning piece of an explosion draws after it.
## ponytail: a piece leaves one puff per drawn frame, so below some 24 frames a
## second gaps show; a particle shader that lays them by distance would not mind.
const SMOULDER: Dictionary = {"life": 2.2, "vel": [0.3, 1.8], "spread": 180.0, "drag": 0.4, "rise": 1.4, "scale": [3.4, 6.0], "curve": "trail", "puff": &"blast", "from": 0.55,
	"colors": [Color(0.2, 0.19, 0.18, 1.0), Color(0.22, 0.21, 0.2, 0.9), Color(0.28, 0.27, 0.26, 0.5), Color(0.34, 0.33, 0.32, 0.0)]}
const STREAK_SHADER: Shader = preload("res://shaders/particle_streak.gdshader")
const GLOW_STREAK_SHADER: Shader = preload("res://shaders/particle_streak_glow.gdshader")
const GIB_SHADER: Shader = preload("res://shaders/gib.gdshader")
const GIBS_PATH: String = "res://assets/models/monsters/gibs.glb"
const SHARD_SHADER: Shader = preload("res://shaders/shard.gdshader")
const SHARDS_PATH: String = "res://assets/models/city/glass_shards.glb"
const SHOT_SHADER: Shader = preload("res://shaders/shot_glow.gdshader")
const PUFF_SHADER: Shader = preload("res://shaders/fx_puff.gdshader")
const BLAST_IN_AIR: float = 1.5  ## how strongly the light of fire and blasts shows in the air (volumetric fog)
const FLAME: Color = Color(0.1, 0.09, 0.08, 0.02)  ## a flame that does not smoke: nothing to see but its light
## A stretched spark (width, length): the way it goes while the shutter is open.
const SPARK: Vector2 = Vector2(0.24, 2.4)
## Filmed footage as data (tools/fetch_vfx.py): kind -> [texture, frames across
## and down, how it plays: 0 once over the particle's life, 1 round and round
## at so many frames a second (the next number), 2 a frame each for good].
const PUFFS: Dictionary = {
	&"blast": ["res://assets/textures/vfx/fx_blast.png", 5, 5, 0, 0.0],
	&"billow": ["res://assets/textures/vfx/fx_billow.png", 5, 5, 0, 0.0],
	&"wisp": ["res://assets/textures/vfx/fx_wisp.png", 8, 8, 1, 14.0],
	&"tongue": ["res://assets/textures/vfx/fx_tongue.png", 15, 4, 1, 30.0],
	&"ball": ["res://assets/textures/vfx/fx_ball.png", 8, 8, 1, 30.0],
	&"gas": ["res://assets/textures/vfx/fx_gas.png", 8, 8, 1, 24.0],
	&"flame": ["res://assets/textures/vfx/fx_flame.png", 2, 2, 2, 0.0],
}
## What burns -> [what its hottest part shines (linear), how fast its red,
## green and blue go out as it cools]: white-hot at the root, yellow, then
## orange at the ragged ends; the last of it is brown, never a bright red.
const GASES: Dictionary = {
	&"fire": [Vector3(3.0, 1.2, 0.25), Vector3(2.0, 2.6, 4.0)],
	&"jet": [Vector3(2.8, 1.45, 0.55), Vector3(1.8, 2.3, 3.2)],
	&"plasma": [Vector3(1.3, 1.8, 2.6), Vector3(2.8, 2.0, 1.3)],
}

## The streak of light a shot or a beam draws in the air (shot_glow.gdshader),
## a quad each: a FLIPBOOKS sheet and in it [first frame, how many, how many a
## second], colour, energy, half width and half length (m) and how far behind
## the shot it sits, the lit share of the sprite's width, turns a second, the
## part of the sprite's length used (past 1 it repeats). A beam's mesh is a
## metre long: scale Z to its length.
const GLOWS: Dictionary = {
	&"tracer": [
		{"fb": &"soft", "frames": [0, 1, 0], "color": Color(1.0, 0.5, 0.16), "energy": 9.0, "size": Vector3(0.2, 6.5, 2.0), "core": 0.6}],
	&"round": [
		{"fb": &"soft", "frames": [0, 1, 0], "color": Color(1.0, 0.42, 0.12), "energy": 8.0, "size": Vector3(0.3, 3.6, 1.0), "core": 0.6}],
	&"beam": [
		{"fb": &"soft", "frames": [0, 1, 0], "color": Color(1.0, 0.42, 0.12), "energy": 24.0, "size": Vector3(4.2, 0.5, 0.0), "core": 0.4, "ends": Vector2(0.5, 0.5)},
		{"fb": &"electric", "frames": [4, 2, 24], "color": Color(1.0, 0.7, 0.35), "energy": 22.0, "size": Vector3(4.6, 0.5, 0.0), "core": 0.4, "ends": Vector2(0.0, 9.0)}],
	&"laser": [
		{"fb": &"soft", "frames": [0, 1, 0], "color": Color(1.0, 0.06, 0.03), "energy": 10.0, "size": Vector3(0.36, 0.5, 0.0), "core": 0.4, "ends": Vector2(0.5, 0.5)}],
}
## The gas and flame a shot in flight wears (puff layers without particles):
## `size` (m), `at` how far behind the shot its middle is.
const SHOTS: Dictionary = {
	&"rocket": [
		{"puff": &"tongue", "along": 3.2, "size": 1.7, "at": 4.4, "heat": 4.0, "gas": &"jet"},
		{"puff": &"ball", "size": 1.4, "at": 2.0, "heat": 5.0, "gas": &"jet"}],
	&"plasma": [
		{"puff": &"tongue", "along": 3.0, "size": 2.8, "at": 3.6, "heat": 4.5, "gas": &"plasma"},
		{"puff": &"gas", "size": 3.0, "at": 0.0, "heat": 5.0, "gas": &"plasma"}],
}

const SPECS: Dictionary = {
	&"muzzle_flash": {"pool": 12, "layers": [
		{"amount": 3, "life": 0.055, "vel": [18.0, 46.0], "spread": 9.0, "scale": [2.2, 3.9], "puff": &"flame", "along": 2.0, "heat": 3.6},
		{"amount": 1, "life": 0.045, "vel": [2.0, 6.0], "scale": [1.7, 2.5], "puff": &"ball", "turn": 180.0, "heat": 4.5}],
		"light": {"color": Color(1.0, 0.62, 0.3), "energy": 3.0, "range": 70.0, "time": 0.16}},
	&"muzzle_blast": {"pool": 16, "layers": [
		{"amount": 18, "life": 3.8, "vel": [5.0, 60.0], "spread": 20.0, "drag": 0.17, "rise": 1.2, "scale": [5.0, 10.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.6, 0.57, 0.53, 0.85), Color(0.6, 0.58, 0.55, 0.8), Color(0.62, 0.6, 0.58, 0.55), Color(0.64, 0.62, 0.6, 0.0)]},
		{"amount": 4, "life": 1.0, "vel": [14.0, 48.0], "spread": 14.0, "drag": 0.13, "rise": 3.0, "scale": [5.5, 9.5], "curve": "swell", "puff": &"billow", "to": 0.7, "heat": 3.8, "cool": [0.1, 0.65], "turn": 180.0, "colors": [Color(0.32, 0.3, 0.28, 0.95), Color(0.34, 0.32, 0.3, 0.9), Color(0.38, 0.36, 0.34, 0.6), Color(0.42, 0.4, 0.38, 0.0)]},
		{"amount": 5, "life": 0.1, "vel": [40.0, 80.0], "spread": 13.0, "scale": [4.6, 8.0], "puff": &"flame", "along": 1.8, "heat": 3.8},
		{"amount": 1, "life": 0.07, "vel": [4.0, 8.0], "scale": [4.6, 5.8], "puff": &"ball", "turn": 180.0, "heat": 4.5},
		{"amount": 12, "life": 0.45, "vel": [40.0, 100.0], "spread": 13.0, "gravity": 18.0, "scale": [0.1, 0.24], "curve": "shrink", "colors": [Color(1.0, 0.75, 0.4), Color(1.0, 0.35, 0.08, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "fb": &"sparks"},
		{"amount": 14, "life": 1.9, "vel": [8.0, 44.0], "spread": 26.0, "gravity": 1.5, "damping": 15.0, "scale": [0.07, 0.17], "curve": "shrink", "colors": [Color(1.0, 0.6, 0.25), Color(1.0, 0.3, 0.05, 0.0)], "blend": "add", "energy": 7.0}],
		"light": {"color": Color(1.0, 0.58, 0.26), "energy": 16.0, "range": 150.0, "time": 0.3}},
	&"plasma_flash": {"pool": 10, "layers": [
		{"amount": 5, "life": 1.3, "vel": [4.0, 24.0], "spread": 22.0, "drag": 0.25, "rise": 1.4, "scale": [2.0, 4.2], "curve": "swell", "puff": &"wisp", "colors": [Color(0.4, 0.41, 0.46, 0.5), Color(0.45, 0.46, 0.5, 0.25), Color(0.5, 0.5, 0.53, 0.0)]},
		{"amount": 4, "life": 0.1, "vel": [20.0, 50.0], "spread": 13.0, "scale": [3.0, 5.4], "puff": &"flame", "along": 1.7, "heat": 5.0, "gas": &"plasma"},
		{"amount": 3, "life": 0.28, "vel": [5.0, 18.0], "spread": 25.0, "scale": [3.0, 5.2], "curve": "puff", "puff": &"gas", "turn": 180.0, "heat": 4.5, "cool": [0.2, 1.0], "gas": &"plasma", "colors": [Color(0.4, 0.4, 0.46, 0.5), Color(0.4, 0.4, 0.46, 0.0)]}],
		"light": {"color": Color(0.5, 0.66, 1.0), "energy": 12.0, "range": 130.0, "time": 0.3}},
	&"launch_blast": {"pool": 12, "layers": [
		{"amount": 9, "life": 2.6, "vel": [5.0, 26.0], "spread": 65.0, "drag": 0.22, "rise": 1.3, "scale": [3.2, 6.5], "curve": "swell", "puff": &"billow", "from": 0.4, "colors": [Color(0.74, 0.72, 0.69, 0.85), Color(0.72, 0.71, 0.68, 0.75), Color(0.7, 0.69, 0.68, 0.4), Color(0.7, 0.7, 0.69, 0.0)]},
		{"amount": 4, "life": 0.14, "vel": [14.0, 30.0], "spread": 22.0, "scale": [1.8, 3.0], "puff": &"flame", "along": 1.8, "heat": 5.0}],
		"light": {"color": Color(1.0, 0.62, 0.32), "energy": 7.0, "range": 90.0, "time": 0.35}},
	&"sparks": {"pool": 32, "layers": [
		{"amount": 3, "life": 0.75, "vel": [3.0, 11.0], "spread": 30.0, "drag": 0.5, "rise": 1.5, "scale": [1.0, 2.2], "curve": "swell", "puff": &"wisp", "colors": [Color(0.3, 0.29, 0.28, 0.6), Color(0.36, 0.35, 0.34, 0.3), Color(0.4, 0.39, 0.38, 0.0)]},
		{"amount": 1, "life": 0.05, "vel": [1.0, 3.0], "scale": [1.0, 1.6], "puff": &"ball", "turn": 180.0, "heat": 6.0},
		{"amount": 34, "life": 0.55, "vel": [12.0, 44.0], "spread": 58.0, "gravity": 25.0, "scale": [0.12, 0.28], "curve": "shrink", "colors": [Color(1.0, 0.8, 0.5), Color(1.0, 0.38, 0.08, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "collide": true, "bounce": 0.4, "fb": &"sparks"}]},
	&"pale_sparks": {"pool": 24, "layers": [
		{"amount": 18, "life": 0.5, "vel": [8.0, 30.0], "spread": 55.0, "gravity": 20.0, "scale": [0.12, 0.28], "curve": "shrink", "colors": [Color(0.8, 0.9, 1.0), Color(0.4, 0.5, 0.9, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "fb": &"sparks"}]},
	&"blood_puff": {"pool": 24, "layers": [
		{"amount": 16, "life": 0.9, "vel": [6.0, 20.0], "spread": 45.0, "gravity": 18.0, "scale": [0.25, 0.7], "curve": "none", "sprite": &"strands", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true},
		{"amount": 4, "life": 0.45, "vel": [1.0, 5.0], "spread": 50.0, "gravity": 4.0, "scale": [1.5, 3.5], "curve": "puff", "sprite": &"star", "fluid": &"blood", "alpha": [0.9, 0.0]}]},
	&"blood_spray": {"pool": 12, "layers": [
		{"amount": 70, "life": 1.8, "vel": [14.0, 42.0], "spread": 35.0, "gravity": 26.0, "scale": [0.4, 1.2], "curve": "none", "sprite": &"strands", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true},
		{"amount": 12, "life": 2.0, "vel": [2.0, 6.0], "spread": 90.0, "gravity": 1.5, "scale": [4.0, 9.0], "curve": "grow", "sprite": &"fine", "fluid": &"blood", "alpha": [0.9, 0.0], "sphere": 2.0}]},
	&"blood_mist": {"pool": 8, "layers": [
		{"amount": 20, "life": 2.5, "vel": [1.0, 5.0], "spread": 180.0, "gravity": 1.0, "scale": [6.0, 14.0], "curve": "grow", "sprite": &"fine", "fluid": &"blood", "alpha": [0.9, 0.0], "sphere": 4.0}]},
	&"gore_chunks": {"pool": 8, "layers": [
		{"amount": 24, "life": 2.5, "vel": [10.0, 30.0], "spread": 60.0, "gravity": 30.0, "scale": [0.8, 2.0], "curve": "none", "gib": &"flesh", "collide": true}]},
	&"bone_shards": {"pool": 10, "layers": [
		{"amount": 18, "life": 1.8, "vel": [12.0, 30.0], "spread": 55.0, "gravity": 30.0, "scale": [0.4, 1.1], "curve": "none", "gib": &"bone", "collide": true}]},
	&"oil_spray": {"pool": 12, "layers": [
		{"amount": 30, "life": 1.2, "vel": [8.0, 22.0], "spread": 30.0, "gravity": 22.0, "scale": [0.2, 0.6], "curve": "none", "sprite": &"drops", "fluid": &"oil", "alpha": [1.0, 1.0], "splash": true},
		{"amount": 6, "life": 1.4, "vel": [1.0, 4.0], "spread": 60.0, "gravity": 0.5, "scale": [2.0, 5.0], "curve": "grow", "sprite": &"mist", "fluid": &"oil", "alpha": [0.6, 0.0]}]},
	&"rubble_puff": {"pool": 24, "layers": [
		{"amount": 6, "life": 1.3, "vel": [4.0, 24.0], "spread": 26.0, "drag": 0.38, "rise": -0.6, "scale": [1.6, 3.8], "curve": "swell", "puff": &"billow", "from": 0.3, "colors": [Color(0.6, 0.56, 0.5, 0.9), Color(0.58, 0.54, 0.49, 0.75), Color(0.56, 0.53, 0.48, 0.35), Color(0.55, 0.52, 0.48, 0.0)]},
		{"amount": 12, "life": 1.3, "vel": [8.0, 26.0], "spread": 48.0, "gravity": 25.0, "scale": [0.15, 0.5], "curve": "none", "colors": [Color(0.42, 0.4, 0.37), Color(0.36, 0.34, 0.32)], "collide": true, "fb": &"chips"}]},
	&"explosion": {"pool": 28, "layers": [
		{"amount": 20, "life": 3.8, "vel": [12.0, 44.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "drag": 0.1, "rise": 0.6, "scale": [6.0, 12.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.52, 0.48, 0.43, 0.0), Color(0.52, 0.48, 0.43, 0.85), Color(0.5, 0.47, 0.42, 0.45), Color(0.5, 0.47, 0.43, 0.0)]},
		{"amount": 13, "life": 7.5, "vel": [2.0, 14.0], "spread": 80.0, "drag": 0.1, "rise": 3.0, "scale": [10.0, 18.0], "curve": "swell", "puff": &"blast", "from": 0.45, "turn": 60.0, "colors": [Color(0.17, 0.16, 0.15, 0.0), Color(0.17, 0.16, 0.15, 0.92), Color(0.23, 0.22, 0.21, 0.6), Color(0.3, 0.29, 0.28, 0.0)], "sphere": 4.0},
		{"amount": 24, "life": 2.4, "vel": [14.0, 44.0], "spread": 65.0, "gravity": 28.0, "scale": [0.3, 1.0], "curve": "none", "colors": [Color(0.2, 0.19, 0.18), Color(0.16, 0.15, 0.14)], "collide": true, "bounce": 0.2, "fb": &"chips"},
		{"amount": 5, "life": 1.3, "vel": [14.0, 30.0], "spread": 80.0, "gravity": 22.0, "scale": [0.8, 1.5], "curve": "shrink", "fb": &"sparks", "colors": [Color(1.0, 0.62, 0.28), Color(1.0, 0.3, 0.06)], "blend": "add", "energy": 9.0, "drip": 60.0, "drips": SMOULDER},
		{"amount": 9, "life": 1.7, "vel": [6.0, 70.0], "spread": 180.0, "drag": 0.13, "rise": 4.0, "scale": [8.0, 13.0], "curve": "burst", "puff": &"blast", "from": 0.1, "turn": 180.0, "heat": 4.5, "colors": [Color(0.17, 0.16, 0.15, 1.0), Color(0.17, 0.16, 0.15, 1.0), Color(0.2, 0.19, 0.18, 0.8), Color(0.25, 0.24, 0.23, 0.0)], "sphere": 1.8},
		{"amount": 1, "life": 0.08, "vel": [0.0, 1.0], "scale": [14.0, 16.0], "puff": &"ball", "turn": 180.0, "heat": 9.0},
		{"amount": 40, "life": 1.0, "vel": [28.0, 90.0], "spread": 180.0, "gravity": 22.0, "scale": [0.18, 0.44], "curve": "shrink", "colors": [Color(1.0, 0.75, 0.4), Color(1.0, 0.33, 0.07, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "collide": true, "bounce": 0.35, "fb": &"sparks"}],
		"light": {"color": Color(1.0, 0.56, 0.24), "energy": 16.0, "range": 170.0, "time": 0.8}},
	&"explosion_large": {"pool": 8, "layers": [
		{"amount": 24, "life": 6.0, "vel": [26.0, 62.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "drag": 0.05, "rise": 0.8, "scale": [13.0, 24.0], "curve": "swell", "puff": &"billow", "from": 0.35, "colors": [Color(0.52, 0.48, 0.43, 0.0), Color(0.52, 0.48, 0.43, 0.75), Color(0.5, 0.47, 0.42, 0.35), Color(0.5, 0.47, 0.43, 0.0)], "soft": 4.0},
		{"amount": 18, "life": 13.0, "vel": [8.0, 36.0], "spread": 40.0, "drag": 0.045, "rise": 6.0, "scale": [22.0, 42.0], "curve": "swell", "puff": &"billow", "from": 0.4, "colors": [Color(0.11, 0.1, 0.1, 0.0), Color(0.11, 0.1, 0.1, 0.95), Color(0.16, 0.15, 0.15, 0.55), Color(0.23, 0.22, 0.21, 0.0)], "sphere": 8.0, "soft": 4.0},
		{"amount": 50, "life": 3.2, "vel": [20.0, 64.0], "spread": 65.0, "gravity": 28.0, "scale": [0.6, 2.2], "curve": "none", "colors": [Color(0.2, 0.19, 0.18), Color(0.16, 0.15, 0.14)], "collide": true, "bounce": 0.2, "fb": &"chips"},
		{"amount": 7, "life": 2.0, "vel": [18.0, 34.0], "spread": 75.0, "gravity": 20.0, "scale": [1.2, 2.4], "curve": "shrink", "fb": &"sparks", "colors": [Color(1.0, 0.62, 0.28), Color(1.0, 0.3, 0.06)], "blend": "add", "energy": 9.0, "drip": 60.0, "drips": SMOULDER},
		{"amount": 9, "life": 3.6, "vel": [8.0, 34.0], "spread": 180.0, "drag": 0.05, "rise": 7.0, "scale": [22.0, 34.0], "curve": "burst", "puff": &"blast", "from": 0.1, "turn": 180.0, "heat": 4.5, "colors": [Color(0.16, 0.15, 0.14, 1.0), Color(0.16, 0.15, 0.14, 1.0), Color(0.19, 0.18, 0.17, 0.85), Color(0.25, 0.24, 0.23, 0.0)], "sphere": 5.0, "soft": 4.0},
		{"amount": 1, "life": 0.09, "vel": [0.0, 1.0], "scale": [36.0, 40.0], "puff": &"ball", "turn": 180.0, "heat": 9.0},
		{"amount": 60, "life": 1.5, "vel": [30.0, 100.0], "spread": 180.0, "gravity": 22.0, "scale": [0.3, 0.7], "curve": "shrink", "colors": [Color(1.0, 0.75, 0.4), Color(1.0, 0.33, 0.07, 0.0)], "blend": "add", "energy": 7.0, "streak": true, "collide": true, "bounce": 0.35, "fb": &"sparks"},
		{"amount": 50, "life": 5.0, "vel": [4.0, 18.0], "spread": 180.0, "gravity": -1.0, "scale": [0.12, 0.3], "curve": "shrink", "colors": [Color(1.0, 0.6, 0.25), Color(1.0, 0.3, 0.05, 0.0)], "blend": "add", "energy": 6.0, "sphere": 8.0, "damping": 0.6}],
		"light": {"color": Color(1.0, 0.53, 0.2), "energy": 30.0, "range": 280.0, "time": 1.2}},
	&"plasma_burst": {"pool": 10, "layers": [
		{"amount": 7, "life": 2.6, "vel": [3.0, 16.0], "spread": 70.0, "drag": 0.22, "rise": 2.2, "scale": [3.5, 7.5], "curve": "swell", "puff": &"billow", "from": 0.4, "colors": [Color(0.24, 0.24, 0.26, 0.0), Color(0.24, 0.24, 0.26, 0.8), Color(0.3, 0.3, 0.32, 0.4), Color(0.36, 0.36, 0.38, 0.0)], "sphere": 1.0},
		{"amount": 3, "life": 1.1, "vel": [4.0, 12.0], "spread": 80.0, "drag": 0.2, "rise": 3.0, "scale": [3.5, 6.0], "curve": "swell", "puff": &"blast", "from": 0.18, "turn": 180.0, "heat": 3.0, "colors": [Color(0.18, 0.17, 0.17, 0.9), Color(0.2, 0.19, 0.19, 0.5), Color(0.25, 0.24, 0.24, 0.0)]},
		{"amount": 5, "life": 0.34, "vel": [8.0, 26.0], "spread": 180.0, "drag": 0.2, "scale": [2.8, 5.5], "curve": "swell", "puff": &"gas", "turn": 180.0, "heat": 5.0, "cool": [0.2, 1.0], "gas": &"plasma", "colors": [Color(0.3, 0.3, 0.36, 0.6), Color(0.3, 0.3, 0.36, 0.0)]},
		{"amount": 28, "life": 0.6, "vel": [18.0, 60.0], "spread": 180.0, "gravity": 14.0, "scale": [0.12, 0.3], "curve": "shrink", "colors": [Color(0.75, 0.88, 1.0), Color(0.3, 0.45, 1.0, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "fb": &"sparks"}],
		"light": {"color": Color(0.5, 0.68, 1.0), "energy": 13.0, "range": 120.0, "time": 0.4}},
	&"flame_spit": {"pool": 8, "layers": [
		{"amount": 2, "life": 0.07, "vel": [16.0, 40.0], "spread": 6.0, "scale": [1.0, 1.7], "puff": &"flame", "along": 2.0, "heat": 4.5}]},
	&"flame_burst": {"pool": 16, "layers": [
		{"amount": 2, "life": 1.7, "vel": [2.0, 7.0], "spread": 50.0, "drag": 0.2, "rise": 4.0, "scale": [4.0, 7.0], "curve": "swell", "puff": &"billow", "from": 0.45, "colors": [Color(0.1, 0.095, 0.09, 0.0), Color(0.1, 0.095, 0.09, 0.75), Color(0.15, 0.14, 0.14, 0.4), Color(0.2, 0.19, 0.19, 0.0)]},
		{"amount": 2, "life": 0.75, "vel": [6.0, 16.0], "spread": 75.0, "drag": 0.15, "rise": 5.0, "scale": [3.5, 6.0], "curve": "swell", "puff": &"blast", "from": 0.12, "to": 0.85, "turn": 180.0, "heat": 3.6, "colors": [Color(0.13, 0.12, 0.11, 0.9), Color(0.13, 0.12, 0.11, 0.6), Color(0.15, 0.14, 0.13, 0.0)]}],
		"light": {"color": Color(1.0, 0.55, 0.22), "energy": 4.0, "range": 60.0, "time": 0.3}},
	&"acid_splash": {"pool": 10, "layers": [
		{"amount": 5, "life": 2.6, "vel": [1.0, 6.0], "spread": 60.0, "drag": 0.3, "rise": 1.6, "scale": [3.0, 6.5], "curve": "swell", "puff": &"wisp", "colors": [Color(0.6, 0.64, 0.42, 0.0), Color(0.6, 0.64, 0.42, 0.55), Color(0.62, 0.65, 0.48, 0.28), Color(0.64, 0.66, 0.52, 0.0)], "sphere": 1.5},
		{"amount": 28, "life": 1.2, "vel": [6.0, 22.0], "spread": 65.0, "gravity": 22.0, "scale": [0.35, 1.0], "curve": "none", "sprite": &"drops", "fluid": &"acid", "alpha": [1.0, 1.0], "splash": true},
		{"amount": 3, "life": 0.4, "vel": [1.0, 4.0], "spread": 40.0, "gravity": 6.0, "scale": [2.0, 4.0], "curve": "puff", "sprite": &"burst", "fluid": &"acid", "alpha": [0.95, 0.0]}],
		"light": {"color": Color(0.6, 0.9, 0.3), "energy": 1.0, "range": 16.0, "time": 0.3}},
	&"dust_cloud": {"pool": 10, "layers": [
		{"amount": 26, "life": 6.0, "vel": [6.0, 24.0], "spread": 85.0, "drag": 0.09, "rise": 0.8, "scale": [12.0, 26.0], "curve": "swell", "puff": &"billow", "from": 0.4, "colors": [Color(0.5, 0.46, 0.41, 0.0), Color(0.5, 0.46, 0.41, 0.8), Color(0.48, 0.45, 0.4, 0.4), Color(0.47, 0.44, 0.4, 0.0)], "sphere": 8.0, "soft": 4.0}]},
	&"footstep_dust": {"pool": 16, "layers": [
		{"amount": 11, "life": 2.0, "vel": [4.0, 14.0], "spread": 80.0, "drag": 0.25, "rise": 0.3, "scale": [2.6, 5.5], "curve": "swell", "puff": &"billow", "from": 0.45, "colors": [Color(0.5, 0.46, 0.41, 0.0), Color(0.5, 0.46, 0.41, 0.6), Color(0.48, 0.45, 0.4, 0.28), Color(0.47, 0.44, 0.4, 0.0)], "sphere": 2.0}]},
	&"shield_hit": {"pool": 10, "layers": [
		{"amount": 2, "life": 0.18, "vel": [2.0, 6.0], "spread": 60.0, "scale": [1.8, 3.0], "curve": "puff", "puff": &"gas", "turn": 180.0, "heat": 4.0, "cool": [0.1, 1.0], "gas": &"plasma", "colors": [Color(0.4, 0.42, 0.5, 0.4), Color(0.4, 0.42, 0.5, 0.0)]},
		{"amount": 24, "life": 0.4, "vel": [10.0, 34.0], "spread": 75.0, "gravity": 12.0, "scale": [0.12, 0.26], "curve": "shrink", "colors": [Color(0.75, 0.9, 1.0), Color(0.25, 0.5, 1.0, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "fb": &"sparks"}],
		"light": {"color": Color(0.4, 0.7, 1.0), "energy": 3.0, "range": 25.0, "time": 0.2}},
	&"electric_arcs": {"pool": 6, "layers": [
		{"amount": 9, "life": 0.16, "vel": [0.0, 4.0], "spread": 180.0, "gravity": 0.0, "scale": [2.5, 6.0], "curve": "none", "colors": [Color(0.8, 0.88, 1.0), Color(0.3, 0.45, 1.0, 0.0)], "blend": "add", "energy": 6.0, "sphere": 4.0, "fb": &"electric"},
		{"amount": 30, "life": 0.4, "vel": [20.0, 60.0], "spread": 180.0, "gravity": 10.0, "scale": [0.12, 0.3], "curve": "shrink", "colors": [Color(0.85, 0.92, 1.0), Color(0.3, 0.5, 1.0, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "sphere": 3.0, "fb": &"sparks"}],
		"light": {"color": Color(0.5, 0.7, 1.0), "energy": 8.0, "range": 60.0, "time": 0.4}},
	&"car_crash": {"pool": 16, "layers": [
		{"amount": 8, "life": 5.5, "vel": [2.0, 6.0], "spread": 35.0, "drag": 0.2, "rise": 2.0, "scale": [1.8, 4.2], "curve": "swell", "puff": &"wisp", "colors": [Color(0.72, 0.73, 0.74, 0.0), Color(0.7, 0.71, 0.72, 0.6), Color(0.66, 0.67, 0.68, 0.3), Color(0.64, 0.65, 0.66, 0.0)], "sphere": 0.8},
		{"amount": 6, "life": 1.5, "vel": [4.0, 14.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "drag": 0.3, "rise": 0.5, "scale": [1.6, 3.4], "curve": "swell", "puff": &"wisp", "colors": [Color(0.5, 0.47, 0.43, 0.0), Color(0.5, 0.47, 0.43, 0.7), Color(0.5, 0.47, 0.43, 0.3), Color(0.5, 0.47, 0.43, 0.0)]},
		{"amount": 14, "life": 1.7, "vel": [5.0, 16.0], "spread": 70.0, "gravity": 22.0, "scale": [0.15, 0.5], "curve": "none", "colors": [Color(0.12, 0.12, 0.13), Color(0.1, 0.1, 0.11)], "collide": true, "bounce": 0.3, "fb": &"chips"},
		{"amount": 28, "life": 0.7, "vel": [8.0, 30.0], "spread": 80.0, "gravity": 22.0, "scale": [0.1, 0.24], "curve": "shrink", "colors": [Color(1.0, 0.8, 0.5), Color(1.0, 0.38, 0.08, 0.0)], "blend": "add", "energy": 6.0, "streak": true, "collide": true, "bounce": 0.4, "fb": &"sparks"}]},
	&"glass_shards": {"pool": 1, "shared": 3000, "layers": [
		{"amount": 12, "life": 2.4, "vel": [4.0, 14.0], "spread": 70.0, "gravity": 25.0, "scale": [0.25, 1.3], "curve": "none", "gib": &"glass", "collide": true}]},
	&"shell_casings": {"pool": 6, "layers": [
		{"amount": 10, "life": 1.4, "vel": [6.0, 10.0], "spread": 25.0, "gravity": 30.0, "scale": [0.15, 0.25], "curve": "none", "colors": [Color(0.85, 0.65, 0.25), Color(0.7, 0.5, 0.2)], "blend": "mix", "dir": Vector3(1, 0.4, 0.2), "collide": true, "fb": &"chips"}]},
	&"cockpit_sparks": {"pool": 6, "layers": [
		{"amount": 16, "life": 0.5, "vel": [1.5, 4.0], "spread": 60.0, "gravity": 6.0, "scale": [0.015, 0.035], "curve": "shrink", "colors": [Color(1.0, 0.85, 0.5), Color(1.0, 0.4, 0.1, 0.0)], "blend": "add", "energy": 4.0, "streak": true, "fb": &"sparks", "cabin": true}],
		"light": {"color": Color(1.0, 0.7, 0.3), "energy": 1.5, "range": 2.5, "time": 0.12}},
	&"debris_dust": {"pool": 16, "layers": [
		{"amount": 10, "life": 3.6, "vel": [3.0, 14.0], "spread": 90.0, "drag": 0.14, "rise": 0.4, "scale": [6.5, 13.0], "curve": "swell", "puff": &"billow", "from": 0.4, "colors": [Color(0.52, 0.48, 0.43, 0.0), Color(0.52, 0.48, 0.43, 0.7), Color(0.5, 0.47, 0.43, 0.32), Color(0.5, 0.47, 0.43, 0.0)], "sphere": 5.0, "soft": 3.0}]},
	&"water_splash": {"pool": 16, "layers": [
		{"amount": 4, "life": 2.4, "vel": [2.0, 8.0], "spread": 70.0, "drag": 0.25, "rise": 0.5, "scale": [4.0, 8.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.86, 0.9, 0.92, 0.0), Color(0.86, 0.9, 0.92, 0.2), Color(0.86, 0.9, 0.92, 0.08), Color(0.86, 0.9, 0.92, 0.0)], "sphere": 1.5},
		{"amount": 9, "life": 0.95, "vel": [2.0, 9.0], "spread": 75.0, "gravity": 9.0, "scale": [3.0, 6.5], "curve": "puff", "sprite": &"mist", "fluid": &"water", "alpha": [0.75, 0.0], "sphere": 1.6},
		{"amount": 20, "life": 1.25, "vel": [8.0, 22.0], "spread": 32.0, "gravity": 21.0, "scale": [2.2, 4.6], "curve": "puff", "sprite": &"sheet", "fluid": &"water", "alpha": [0.65, 0.0], "sphere": 1.6},
		{"amount": 64, "life": 2.0, "vel": [9.0, 27.0], "spread": 36.0, "gravity": 21.0, "scale": [0.12, 0.5], "curve": "none", "sprite": &"drops", "fluid": &"water", "alpha": [0.8, 0.8], "sphere": 2.0, "splash": true}]},
	&"water_hit": {"pool": 24, "layers": [
		{"amount": 8, "life": 0.8, "vel": [7.0, 20.0], "spread": 5.0, "gravity": 24.0, "scale": [0.7, 1.6], "curve": "puff", "sprite": &"sheet", "fluid": &"water", "alpha": [0.85, 0.0]},
		{"amount": 14, "life": 1.0, "vel": [8.0, 21.0], "spread": 13.0, "gravity": 24.0, "scale": [0.08, 0.3], "curve": "none", "sprite": &"drops", "fluid": &"water", "alpha": [0.8, 0.8]}]},
	&"wound_ooze": {"pool": 16, "layers": [
		{"amount": 6, "life": 1.4, "vel": [1.0, 4.0], "spread": 40.0, "gravity": 14.0, "scale": [0.3, 0.8], "curve": "none", "sprite": &"strands", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true}]},
	&"dust_column": {"pool": 8, "layers": [
		{"amount": 34, "life": 15.0, "vel": [12.0, 46.0], "spread": 28.0, "drag": 0.03, "rise": 2.2, "scale": [22.0, 48.0], "curve": "swell", "puff": &"billow", "from": 0.35, "colors": [Color(0.52, 0.48, 0.43, 0.0), Color(0.52, 0.48, 0.43, 0.85), Color(0.5, 0.47, 0.43, 0.45), Color(0.49, 0.46, 0.43, 0.0)], "sphere": 12.0, "soft": 6.0}]},
	&"smoke_screen": {"pool": 3, "layers": [
		{"amount": 40, "life": 20.0, "vel": [8.0, 30.0], "spread": 180.0, "flat": 0.8, "dir": Vector3(1, 0, 0), "drag": 0.05, "rise": 1.1, "scale": [13.0, 26.0], "curve": "swell", "puff": &"billow", "from": 0.4, "colors": [Color(0.7, 0.7, 0.7, 0.0), Color(0.7, 0.7, 0.7, 0.95), Color(0.66, 0.66, 0.67, 0.8), Color(0.62, 0.62, 0.64, 0.0)], "sphere": 9.0, "soft": 5.0}]},
	&"dust_wave": {"pool": 6, "layers": [
		{"amount": 34, "life": 8.0, "vel": [18.0, 44.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "drag": 0.05, "rise": 0.7, "scale": [12.0, 25.0], "curve": "swell", "puff": &"billow", "from": 0.35, "colors": [Color(0.53, 0.49, 0.44, 0.0), Color(0.53, 0.49, 0.44, 0.85), Color(0.5, 0.47, 0.43, 0.42), Color(0.49, 0.46, 0.43, 0.0)], "sphere": 6.0, "soft": 4.0},
		{"amount": 14, "life": 15.0, "vel": [4.0, 12.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "drag": 0.05, "rise": 0.4, "scale": [22.0, 40.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.55, 0.51, 0.47, 0.0), Color(0.55, 0.51, 0.47, 0.5), Color(0.53, 0.5, 0.46, 0.28), Color(0.52, 0.49, 0.46, 0.0)], "sphere": 14.0, "soft": 6.0}]},
	# The front of a stomp's or a roar's pressure wave (at RING_SPEED), the dust that hangs behind it and the grit it kicks up.
	&"shock_ring": {"pool": 4, "layers": [
		{"amount": 64, "life": 1.6, "vel": [57.0, 63.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "scale": [8.0, 13.0], "curve": "swell", "puff": &"billow", "from": 0.3, "colors": [Color(0.56, 0.52, 0.47, 0.0), Color(0.56, 0.52, 0.47, 0.8), Color(0.54, 0.51, 0.46, 0.5), Color(0.53, 0.5, 0.46, 0.0)], "sphere": 3.0, "soft": 4.0},
		{"amount": 26, "life": 5.0, "vel": [16.0, 56.0], "spread": 180.0, "flat": 1.0, "dir": Vector3(1, 0, 0), "drag": 0.035, "rise": 1.0, "scale": [10.0, 19.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.55, 0.51, 0.47, 0.0), Color(0.55, 0.51, 0.47, 0.45), Color(0.53, 0.5, 0.46, 0.25), Color(0.52, 0.49, 0.46, 0.0)], "sphere": 6.0, "soft": 5.0},
		{"amount": 40, "life": 1.8, "vel": [18.0, 52.0], "spread": 180.0, "flat": 0.86, "dir": Vector3(1, 0, 0), "gravity": 26.0, "scale": [0.2, 0.8], "curve": "none", "colors": [Color(0.4, 0.38, 0.35), Color(0.34, 0.32, 0.3)], "sphere": 5.0, "collide": true, "bounce": 0.3, "fb": &"chips"}]},
	&"dust_surge": {"pool": 16, "layers": [
		{"amount": 16, "life": 7.0, "vel": [20.0, 52.0], "spread": 12.0, "drag": 0.04, "rise": 0.7, "scale": [9.0, 19.0], "curve": "swell", "puff": &"billow", "from": 0.35, "colors": [Color(0.53, 0.49, 0.44, 0.0), Color(0.53, 0.49, 0.44, 0.8), Color(0.5, 0.47, 0.43, 0.4), Color(0.49, 0.46, 0.43, 0.0)], "sphere": 4.0, "soft": 4.0}]},
	&"bird_scatter": {"pool": 8, "layers": [
		{"amount": 18, "life": 4.2, "vel": [12.0, 26.0], "spread": 55.0, "gravity": -1.2, "scale": [0.45, 0.9], "curve": "none", "colors": [Color(0.14, 0.14, 0.16, 0.95), Color(0.18, 0.18, 0.2, 0.0)], "blend": "mix", "sphere": 5.0, "fb": &"chips"}]},
}

## Where a shot's trail starts: along the last frame's flight, as
## ProjectileManager.fire sets it to the shot's speed.
const ALONG: Vector3 = Vector3(0.1, 0.1, 1.0)
## Continuous emitters (attached to things, toggled with `emitting`).
const CONTINUOUS: Dictionary = {
	&"flame_jet": {"amount": 170, "life": 1.2, "vel": [60.0, 78.0], "spread": 3.0, "drag": 0.006, "rise": 7.0, "scale": [2.6, 5.6], "curve": "jet", "puff": &"tongue", "along": 2.6, "aimed": true, "heat": 5.0, "cool": [0.45, 1.0], "box": Vector3(0.15, 0.6, 0.15),
		"light": {"color": Color(1.0, 0.55, 0.22), "energy": 9.0, "range": 130.0, "at": 22.0}},
	&"flame_roll": {"amount": 84, "life": 1.9, "vel": [46.0, 72.0], "spread": 4.5, "drag": 0.008, "rise": 9.0, "scale": [7.5, 14.0], "curve": "jet", "puff": &"blast", "from": 0.06, "to": 0.95, "turn": 180.0, "heat": 3.8, "colors": [Color(0.1, 0.095, 0.09, 0.5), Color(0.1, 0.095, 0.09, 0.9), Color(0.11, 0.105, 0.1, 0.8), Color(0.18, 0.17, 0.165, 0.0)], "box": Vector3(0.3, 0.6, 0.3), "soft": 3.0},
	&"fire_breath": {"amount": 160, "life": 0.8, "vel": [180.0, 250.0], "spread": 4.0, "drag": 0.003, "rise": 9.0, "scale": [6.0, 12.0], "curve": "jet", "puff": &"tongue", "along": 2.6, "aimed": true, "heat": 4.2, "cool": [0.5, 1.0], "colors": [Color(0.12, 0.11, 0.1, 0.1), Color(0.12, 0.11, 0.1, 0.3), Color(0.14, 0.13, 0.12, 0.6), Color(0.2, 0.19, 0.18, 0.0)], "box": Vector3(0.6, 1.9, 0.6), "soft": 3.0,
		"light": {"color": Color(1.0, 0.55, 0.22), "energy": 18.0, "range": 200.0, "at": 45.0}},
	&"gun_smoke": {"amount": 34, "life": 2.0, "vel": [8.0, 46.0], "spread": 9.0, "drag": 0.16, "rise": 1.5, "scale": [2.2, 5.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.6, 0.58, 0.55, 0.3), Color(0.6, 0.58, 0.55, 0.6), Color(0.62, 0.6, 0.57, 0.3), Color(0.64, 0.62, 0.6, 0.0)]},
	&"missile_trail": {"amount": 260, "life": 2.6, "vel": [0.5, 3.0], "spread": 180.0, "drag": 0.4, "rise": 0.5, "scale": [2.2, 4.0], "curve": "trail", "puff": &"billow", "from": 0.5, "colors": [Color(0.74, 0.72, 0.69, 0.85), Color(0.72, 0.71, 0.69, 0.7), Color(0.7, 0.69, 0.68, 0.35), Color(0.7, 0.7, 0.69, 0.0)], "box": ALONG},
	&"shell_trail": {"amount": 60, "life": 0.9, "vel": [0.2, 1.5], "spread": 180.0, "drag": 0.5, "rise": 0.4, "scale": [0.9, 1.8], "curve": "trail", "puff": &"wisp", "colors": [Color(0.6, 0.58, 0.56, 0.5), Color(0.62, 0.6, 0.58, 0.25), Color(0.64, 0.62, 0.6, 0.0)], "box": ALONG},
	&"plasma_trail": {"amount": 110, "life": 0.7, "vel": [8.0, 22.0], "spread": 6.0, "drag": 0.1, "rise": 1.2, "scale": [1.5, 2.6], "curve": "trail", "puff": &"gas", "along": 3.6, "dir": Vector3.FORWARD, "heat": 5.0, "cool": [0.0, 0.8], "gas": &"plasma", "colors": [Color(0.3, 0.3, 0.34, 0.7), Color(0.36, 0.36, 0.4, 0.3), Color(0.42, 0.42, 0.45, 0.0)], "box": ALONG},
	&"acid_trail": {"amount": 36, "life": 0.7, "vel": [0.5, 3.0], "spread": 180.0, "gravity": 18.0, "scale": [0.2, 0.6], "curve": "none", "sprite": &"drops", "fluid": &"acid", "alpha": [1.0, 0.9], "box": ALONG},
	# An acid pool's (AcidPool): what spits up out of it and what rises off it.
	&"acid_boil": {"amount": 60, "life": 0.9, "vel": [3.0, 9.0], "spread": 24.0, "gravity": 17.0, "scale": [0.25, 0.8], "curve": "none", "sprite": &"drops", "fluid": &"acid", "alpha": [1.0, 1.0], "box": Vector3(9.0, 0.1, 9.0),
		"light": {"color": Color(0.6, 0.9, 0.3), "energy": 1.6, "range": 34.0, "at": 4.0}},
	&"acid_fumes": {"amount": 26, "life": 3.6, "vel": [0.5, 2.5], "spread": 40.0, "drag": 0.3, "rise": 2.0, "scale": [4.0, 9.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.6, 0.64, 0.42, 0.0), Color(0.6, 0.64, 0.42, 0.5), Color(0.62, 0.65, 0.48, 0.28), Color(0.64, 0.66, 0.52, 0.0)], "box": Vector3(10.0, 0.3, 10.0)},
	&"steam": {"amount": 46, "life": 1.7, "vel": [10.0, 26.0], "spread": 20.0, "drag": 0.14, "rise": 2.2, "scale": [1.4, 4.0], "curve": "swell", "puff": &"wisp", "colors": [Color(0.9, 0.92, 0.95, 0.65), Color(0.9, 0.92, 0.95, 0.35), Color(0.9, 0.92, 0.95, 0.0)], "dir": Vector3(0, 1, 0.3)},
	&"thruster": {"amount": 34, "life": 0.16, "vel": [30.0, 55.0], "spread": 7.0, "scale": [0.9, 1.7], "curve": "shrink", "puff": &"flame", "along": 2.2, "heat": 4.0, "gas": &"jet", "dir": Vector3(0, 0, 1)},
	&"fire": {"amount": 13, "life": 1.3, "vel": [1.0, 4.0], "spread": 14.0, "drag": 0.2, "rise": 4.0, "scale": [4.0, 7.5], "curve": "puff", "puff": &"flame", "turn": 14.0, "heat": 3.0, "cool": [0.35, 1.0], "colors": [Color(0.1, 0.09, 0.09, 0.0), Color(0.1, 0.09, 0.09, 0.5), Color(0.12, 0.11, 0.11, 0.35), Color(0.14, 0.13, 0.13, 0.0)], "sphere": 4.0},
	&"fire_tongues": {"amount": 11, "life": 1.0, "vel": [1.0, 4.0], "spread": 6.0, "drag": 0.2, "rise": 3.0, "scale": [2.0, 3.8], "curve": "puff", "puff": &"tongue", "tall": 2.0, "turn": 8.0, "heat": 3.5, "cool": [0.5, 1.0], "colors": [Color(0.1, 0.09, 0.09, 0.0), Color(0.1, 0.09, 0.09, 0.3), Color(0.12, 0.11, 0.11, 0.0)], "box": Vector3(2.0, 0.5, 2.0)},
	&"fire_embers": {"amount": 30, "life": 4.0, "vel": [3.0, 9.0], "spread": 25.0, "gravity": -2.0, "scale": [0.06, 0.15], "curve": "shrink", "colors": [Color(1.0, 0.75, 0.3), Color(1.0, 0.35, 0.05, 0.0)], "blend": "add", "energy": 6.0, "sphere": 2.0, "damping": 0.3},
	&"smoke_column": {"amount": 26, "life": 10.0, "vel": [6.0, 14.0], "spread": 12.0, "drag": 0.03, "rise": 6.0, "carry": 0.2, "scale": [11.0, 27.0], "curve": "swell", "puff": &"billow", "from": 0.4, "colors": [Color(0.09, 0.085, 0.08, 0.0), Color(0.09, 0.085, 0.08, 0.85), Color(0.15, 0.145, 0.14, 0.5), Color(0.22, 0.21, 0.2, 0.0)], "sphere": 5.0, "soft": 4.0},
	&"blood_fountain": {"amount": 90, "life": 1.8, "vel": [12.0, 26.0], "spread": 18.0, "gravity": 24.0, "scale": [0.4, 1.1], "curve": "none", "sprite": &"strands", "fluid": &"blood", "alpha": [1.0, 1.0], "splash": true, "pulse": true},
	&"spark_fountain": {"amount": 50, "life": 0.6, "vel": [10.0, 26.0], "spread": 25.0, "gravity": 18.0, "scale": [0.12, 0.3], "curve": "shrink", "colors": [Color(0.8, 0.9, 1.0), Color(0.3, 0.5, 1.0, 0.0)], "blend": "add", "energy": 6.0, "pulse": true, "streak": true, "fb": &"sparks"},
	&"coolant_spray": {"amount": 46, "life": 1.0, "vel": [16.0, 34.0], "spread": 10.0, "drag": 0.16, "rise": -0.8, "scale": [0.8, 2.6], "curve": "swell", "puff": &"wisp", "colors": [Color(0.88, 0.94, 0.98, 0.8), Color(0.88, 0.92, 0.96, 0.4), Color(0.88, 0.92, 0.96, 0.0)]},
	&"rain": {"amount": 2500, "life": 1.2, "vel": [55.0, 65.0], "spread": 3.0, "gravity": 0.0, "scale": [0.08, 0.12], "curve": "none", "colors": [Color(0.7, 0.75, 0.8, 0.45), Color(0.7, 0.75, 0.8, 0.45)], "blend": "mix", "dir": Vector3(0.1, -1, 0), "box": Vector3(90, 2, 90)},
	&"snow": {"amount": 2000, "life": 7.0, "vel": [2.0, 4.0], "spread": 35.0, "gravity": 1.2, "scale": [0.1, 0.24], "curve": "none", "colors": [Color(0.95, 0.96, 1.0, 0.9), Color(0.9, 0.92, 0.98, 0.8)], "blend": "mix", "box": Vector3(110, 40, 110)},
	&"sand": {"amount": 2500, "life": 2.2, "vel": [20.0, 30.0], "spread": 12.0, "gravity": 0.5, "scale": [0.05, 0.14], "curve": "none", "colors": [Color(0.78, 0.62, 0.4, 0.55), Color(0.7, 0.55, 0.35, 0.45)], "blend": "mix", "dir": Vector3(1, -0.1, 0.3), "box": Vector3(90, 20, 90)},
	&"ash": {"amount": 1500, "life": 8.0, "vel": [1.0, 3.0], "spread": 60.0, "gravity": 0.6, "scale": [0.12, 0.3], "curve": "none", "colors": [Color(0.3, 0.28, 0.26, 0.8), Color(0.5, 0.3, 0.2, 0.6)], "blend": "mix", "box": Vector3(110, 40, 110)},
}

## White sprites, one a particle: kind -> [texture, frames across, down]
## (tools/fetch_vfx.py).
const FLIPBOOKS: Dictionary = {
	&"sparks": ["res://assets/textures/vfx/fb_sparks.png", 7, 1],
	&"electric": ["res://assets/textures/vfx/fb_electric_arc.png", 7, 1],
	&"chips": ["res://assets/textures/vfx/fb_chips.png", 3, 1],
	&"soft": ["res://assets/textures/vfx/fb_soft.png", 1, 1],
}

static var _fb_cache: Dictionary = {}
static var _draw_cache: Dictionary = {}


static func flipbook_texture(kind: StringName) -> Texture2D:
	if not _fb_cache.has(kind):
		_fb_cache[kind] = load(str((FLIPBOOKS[kind] as Array)[0])) as Texture2D
	return _fb_cache[kind] as Texture2D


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
		var p: GPUParticles3D = make_particles(layer, particle_mult, true)
		p.sorting_offset = li * 0.5
		root.add_child(p)
		life = maxf(life, float(layer["life"]))
		total += p.amount
		for sub: Node in p.get_children():
			total += (sub as GPUParticles3D).amount
		if spec.has("shared"):  # one emitter throws every burst's particles (VfxManager._throw), wherever they are
			p.amount = roundi(int(spec["shared"]) * particle_mult)
			p.visibility_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	if spec.has("light"):
		var ls: Dictionary = spec["light"]
		var light: OmniLight3D = lamp(ls["color"] as Color, float(ls["range"]))
		root.add_child(light)
		root.set_meta(&"light", light)
		root.set_meta(&"light_energy", float(ls["energy"]))
		root.set_meta(&"light_time", float(ls["time"]))
	root.set_meta(&"life", life)
	root.set_meta(&"particles", total)
	return root


## What burns lights the world around it: a light that is out for now. It
## carries far down a street without bleaching what is close by, and leaves the
## cabin alone, whose walls would not stop it (Cockpit.fire_outside).
static func lamp(color: Color, reach: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = color
	light.omni_range = reach
	light.omni_attenuation = 0.5
	light.light_energy = 0.0
	light.light_volumetric_fog_energy = BLAST_IN_AIR
	light.light_cull_mask &= ~Layers.RENDER_CABIN
	light.shadow_enabled = false
	light.visible = false
	return light


## A jet's `light` sits `at` metres along it and burns while it does
## (VfxManager.attach).
static func continuous(effect: StringName, particle_mult: float = 1.0) -> GPUParticles3D:
	var spec: Dictionary = CONTINUOUS[effect]
	var p: GPUParticles3D = make_particles(spec, particle_mult, false)
	p.name = String(effect)
	if spec.has("light"):
		var ls: Dictionary = spec["light"]
		var light: OmniLight3D = lamp(ls["color"] as Color, float(ls["range"]))
		light.position.y = float(ls["at"])
		light.set_meta(&"energy", float(ls["energy"]))
		p.add_child(light)
	return p


## The streak a shot or beam of a kind draws in the air (GLOWS): a surface
## per layer, added to `am` when given.
static func glow(kind: StringName, am: ArrayMesh = null) -> ArrayMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	for l: Dictionary in GLOWS[kind]:
		var fb: StringName = l["fb"]
		var at: Array = l["frames"]
		var m := ShaderMaterial.new()
		m.shader = SHOT_SHADER
		m.set_shader_parameter(&"sprite", flipbook_texture(fb))
		m.set_shader_parameter(&"frames", Vector4(float((FLIPBOOKS[fb] as Array)[1]), float(at[0]), float(at[1]), float(at[2])))
		m.set_shader_parameter(&"rows", float((FLIPBOOKS[fb] as Array)[2]))
		for k: String in ["color", "energy", "size", "core", "spin", "ends"]:
			if l.has(k):
				m.set_shader_parameter(k, l[k])
		am = MeshUtil.merged([[quad, Transform3D.IDENTITY]], m, am)
	return am


## The gas and flame a shot in flight wears (SHOTS), added to `am` when given.
static func gas(kind: StringName, am: ArrayMesh = null) -> ArrayMesh:
	for l: Dictionary in SHOTS[kind]:
		var m: ShaderMaterial = puff_material(l)
		m.set_shader_parameter(&"behind", float(l["at"]))
		m.set_shader_parameter(&"shot", true)
		if l.has("along"):
			m.set_shader_parameter(&"along", 2)
		m.set_shader_parameter(&"tint", FLAME)
		var quad := QuadMesh.new()
		quad.size = Vector2(1.0, float(l.get("along", 1.0))) * float(l["size"])
		am = MeshUtil.merged([[quad, Transform3D.IDENTITY]], m, am)
	return am


## A glob of a fluid in flight: a card as long as it is stretched, wearing the
## same wet drops its spray does.
static func glob(fluid: StringName) -> Mesh:
	var p: GPUParticles3D = make_particles({"amount": 1, "life": 1.0, "vel": [0.0, 0.0], "scale": [1.0, 1.0], "sprite": &"drops", "fluid": fluid}, 1.0, true)
	var arrays: Array = p.draw_pass_1.surface_get_arrays(0)
	var colors := PackedColorArray()
	colors.resize(4)
	colors.fill(FluidProfile.get_profile(fluid).fresh)  # no particle ramp out here to colour it
	arrays[Mesh.ARRAY_COLOR] = colors
	var card := ArrayMesh.new()
	card.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	card.surface_set_material(0, p.draw_pass_1.surface_get_material(0))
	p.free()
	return card


## What a puff layer wears: its sheet and how it burns (fx_puff.gdshader).
static func puff_material(layer: Dictionary) -> ShaderMaterial:
	var sheet: Array = PUFFS[layer["puff"]]
	var burns: Array = GASES[layer.get("gas", &"fire")]
	var cool: Array = layer.get("cool", [0.0, 0.0])
	var m := ShaderMaterial.new()
	m.shader = PUFF_SHADER
	m.set_shader_parameter(&"sheet", load(String(sheet[0])))
	m.set_shader_parameter(&"frames", Vector2(float(sheet[1]), float(sheet[2])))
	m.set_shader_parameter(&"plays", int(sheet[3]))
	m.set_shader_parameter(&"along", 1 if layer.has("along") else 0)
	m.set_shader_parameter(&"glow", burns[0])
	m.set_shader_parameter(&"falloff", burns[1])
	m.set_shader_parameter(&"energy", float(layer.get("heat", 0.0)))
	m.set_shader_parameter(&"cool", Vector2(float(cool[0]), float(cool[1])))
	m.set_shader_parameter(&"soft", float(layer.get("soft", 1.5)))
	return m


## A beam of a kind (GLOWS), to be laid between two points with `lay_beam`.
static func beam(kind: StringName, parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = glow(kind)
	mi.custom_aabb = AABB(Vector3(-5.0, -5.0, -0.5), Vector3(10.0, 10.0, 1.0))  # the shader turns it to the camera
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers |= Layers.RENDER_MIRROR
	mi.top_level = true
	mi.visible = false
	parent.add_child(mi)
	return mi


static func lay_beam(mi: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var way: Vector3 = to - from
	var side: Vector3 = way.cross(Vector3.UP if absf(way.normalized().y) < 0.95 else Vector3.RIGHT).normalized()
	mi.global_transform = Transform3D(Basis(side, way.cross(side).normalized(), way), (from + to) * 0.5)
	mi.visible = true


static func make_particles(layer: Dictionary, particle_mult: float, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = maxi(1, int(round(float(layer["amount"]) * particle_mult)))
	p.lifetime = float(layer["life"])
	p.one_shot = one_shot
	p.explosiveness = float(layer.get("explosiveness", 1.0 if one_shot else 0.0))
	p.local_coords = layer.has("heat") and float(layer["life"]) < 0.2  # a flame this short never leaves its muzzle
	p.emitting = false
	p.fixed_fps = 0
	p.interpolate = true
	var puff: StringName = layer.get("puff", &"") as StringName
	var drag: float = float(layer.get("drag", 0.0))
	var reach: float = travel(float((layer["vel"] as Array)[1]), drag, float(layer["life"])) + 20.0
	if drag > 0.0:
		reach += (absf(float(layer.get("rise", 0.0))) + 10.0) * float(layer["life"])
	p.visibility_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if layer.has("cabin"):
		p.layers = Layers.RENDER_CABIN
	elif String(layer.get("blend", "mix")) == "add" or layer.has("heat"):  # what glows shows in water and wet streets too
		p.layers |= Layers.RENDER_MIRROR

	var sprite: StringName = layer.get("sprite", &"") as StringName
	var fluid_id: StringName = layer.get("fluid", &"") as StringName
	var fluid: FluidProfile = FluidProfile.get_profile(fluid_id) if fluid_id != &"" else null
	var fb_kind: StringName = layer.get("fb", &"soft") as StringName
	var m := ParticleProcessMaterial.new()
	m.attractor_interaction_enabled = puff != &""  # VfxManager.wake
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
	if puff != &"":
		_puff_motion(m, layer)
		if layer.has("along") and not layer.has("aimed"):
			p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	elif sprite != &"" and bool((SPRITES[sprite] as Array)[3]):
		m.anim_speed_min = 1.0
		m.anim_speed_max = 1.0
	else:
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
			"jet":  # narrow at the nozzle
				c.add_point(Vector2(0.0, 0.3))
				c.add_point(Vector2(1.0, 1.0))
			"trail":  # wide enough from the start to close the gaps
				c.add_point(Vector2(0.0, 0.55))
				c.add_point(Vector2(0.4, 0.85))
				c.add_point(Vector2(1.0, 1.0))
			"burst":  # a blast is there at full size
				c.add_point(Vector2(0.0, 0.8))
				c.add_point(Vector2(0.06, 1.0))
				c.add_point(Vector2(1.0, 1.15))
			"swell":  # a puff opens at once, then slower and slower
				for at: Vector2 in [Vector2(0.0, 0.25), Vector2(0.12, 0.6), Vector2(0.4, 0.85), Vector2(1.0, 1.0)]:
					c.add_point(at, 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
			_:
				c.add_point(Vector2(0.0, 0.3))
				c.add_point(Vector2(0.25, 1.0))
				c.add_point(Vector2(1.0, 0.8))
		var ct := CurveTexture.new()
		ct.curve = c
		m.scale_curve = ct
	var colors: Array = layer.get("colors", [FLAME, FLAME])
	if fluid:
		var al: Array = layer.get("alpha", [1.0, 1.0])
		colors = [Color(fluid.fresh, float(al[0])), Color(fluid.venous, float(al[1]))]
	var g := Gradient.new()
	g.set_color(0, colors[0] as Color)
	g.set_color(1, colors[colors.size() - 1] as Color)
	if colors.size() == 3:
		g.add_point(0.35, colors[1] as Color)
	elif colors.size() > 3:  # there at once, thin half way through
		g.add_point(0.1, colors[1] as Color)
		g.add_point(0.5, colors[2] as Color)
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
		if fluid_id == &"blood":
			sl["sprite"] = &"star"
			sl["curve"] = "puff"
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
	if float(layer.get("drip", 0.0)) > 0.0:  # chunks: a blood trail behind each, or what "drips" says
		m.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_CONSTANT
		m.sub_emitter_frequency = float(layer["drip"])
		var dl: Dictionary = (layer.get("drips", DRIP) as Dictionary).duplicate()
		dl["amount"] = maxi(8, int(float(layer["amount"]) * float(layer["drip"]) * minf(float(dl["life"]), float(layer["life"]))))
		var drip: GPUParticles3D = make_particles(dl, particle_mult, false)
		drip.name = "Drip"
		drip.visibility_aabb = p.visibility_aabb
		drip.emitting = true
		p.add_child(drip)
		p.sub_emitter = ^"Drip"
	p.process_material = m
	m.set_meta(&"base", [m.scale_min, m.scale_max, m.initial_velocity_min, m.initial_velocity_max, m.emission_sphere_radius, m.damping_max])
	if puff != &"":
		var pk: String = "puff|%s|%s|%s|%s|%s|%s|%s" % [puff, layer.get("heat", 0.0), layer.get("gas", ""), layer.get("cool", ""),
			layer.get("soft", ""), layer.get("along", ""), layer.get("tall", "")]
		if not _draw_cache.has(pk):
			var card := QuadMesh.new()
			card.size = Vector2(1.0, float(layer.get("along", layer.get("tall", 1.0))))
			if layer.has("along"):  # its foot is where it comes from
				card.center_offset.y = card.size.y * 0.4
			card.material = puff_material(layer)
			_draw_cache[pk] = card
		p.draw_pass_1 = _draw_cache[pk] as Mesh
		return p
	if layer.has("gib"):
		p.draw_pass_1 = _gib(layer["gib"] as StringName)
		return p
	var energy: float = float(layer.get("energy", 1.0))
	var key: String = "%s|%s|%s|%s|%s|%s|%s|%s" % [String(layer.get("blend", "mix")), str(layer.get("collide", false)),
		fb_kind, sprite, fluid_id, streak, energy, layer.has("cabin")]
	if not _draw_cache.has(key):
		var q := QuadMesh.new()
		q.size = SPARK if streak else (STRETCH if stretch else Vector2.ONE)
		var dm := StandardMaterial3D.new()
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		dm.billboard_keep_scale = true  # else every particle draws at 1 m
		dm.vertex_color_use_as_albedo = true
		dm.albedo_color = Color(energy, energy, energy).linear_to_srgb()  # the shader gets it linear again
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
		else:
			dm.albedo_texture = flipbook_texture(fb_kind)
			dm.particles_anim_h_frames = int((FLIPBOOKS[fb_kind] as Array)[1])
			dm.particles_anim_v_frames = int((FLIPBOOKS[fb_kind] as Array)[2])
			dm.particles_anim_loop = false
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
			gm.set_shader_parameter(&"energy", energy)
			gm.set_shader_parameter(&"in_front", Cockpit.IN_FRONT if layer.has("cabin") else 1.0)
			q.material = gm
		_draw_cache[key] = q
	p.draw_pass_1 = _draw_cache[key] as Mesh
	return p


## What is torn out of a kaiju ("flesh" or "bone") or a window ("glass"): a mesh of all its shapes.
static func _gib(kind: StringName) -> Mesh:
	if not _draw_cache.has(kind):
		var glass: bool = kind == &"glass"
		var root: Node = (load(SHARDS_PATH if glass else GIBS_PATH) as PackedScene).instantiate()
		var mesh: Mesh = (root.get_node(NodePath(String(kind).capitalize())) as MeshInstance3D).mesh
		root.free()
		var m := ShaderMaterial.new()
		m.shader = SHARD_SHADER if glass else GIB_SHADER
		if not glass:
			m.set_shader_parameter(&"shapes", 5.0 if kind == &"flesh" else 4.0)
			m.set_shader_parameter(&"blood", FluidProfile.get_profile(&"blood").venous)
			m.set_shader_parameter(&"grain_h", load("res://assets/textures/materials/flesh_hide_height.jpg"))
			m.set_shader_parameter(&"grain_n", load("res://assets/textures/materials/lava_crust_normal.jpg"))
		mesh.surface_set_material(0, m)
		_draw_cache[kind] = mesh
	return _draw_cache[kind] as Mesh


## How far something slowed by the air (`drag`, 1/m; 0: not at all) gets in `t` seconds.
static func travel(speed: float, drag: float, t: float) -> float:
	return log(1.0 + drag * speed * t) / drag if drag > 0.0 else speed * t


## How a puff moves and plays its footage: slowed by the air, it ends up
## rising at `rise` m/s (`blow` adds the wind).
static func _puff_motion(m: ParticleProcessMaterial, layer: Dictionary) -> void:
	var hot: bool = layer.has("heat")
	m.particle_flag_damping_as_friction = true
	m.damping_max = float(layer.get("drag", 0.0)) * 20.0  # the engine takes off speed * speed * damping / 20 a second
	m.damping_min = m.damping_max
	m.set_meta(&"rise", float(layer.get("rise", 0.0)))
	# Smoke keeps the light on its upper side: it is hardly turned.
	var turn: float = float(layer.get("turn", 25.0))
	m.angle_min = -turn
	m.angle_max = turn
	if not hot:
		m.angular_velocity_min = -10.0
		m.angular_velocity_max = 10.0
	var sheet: Array = PUFFS[layer["puff"]]
	match int(sheet[3]):
		0:
			var from: float = float(layer.get("from", 0.0))
			var to: float = float(layer.get("to", 1.0))
			m.anim_offset_min = from
			m.anim_offset_max = from + (to - from) * 0.12
			m.anim_speed_min = (to - from) * 0.85
			m.anim_speed_max = to - from
		1:
			var turns: float = float(sheet[4]) * float(layer["life"]) / (float(sheet[1]) * float(sheet[2]))
			m.anim_offset_max = 1.0
			m.anim_speed_min = turns * 0.8
			m.anim_speed_max = turns * 1.2
		_:
			m.anim_offset_max = 1.0


## The wind (m/s) takes a layer's puffs along: the push that, against their
## drag, ends in the speed they should drift at. Nothing for other layers.
static func blow(p: GPUParticles3D, wind: Vector2) -> void:
	var m := p.process_material as ParticleProcessMaterial
	if m.has_meta(&"rise"):
		var drift := Vector3(wind.x, float(m.get_meta(&"rise")), wind.y)
		m.gravity = drift * drift.length() * m.damping_max * 0.05
	if p.has_node(^"Drip"):
		blow(p.get_node(^"Drip") as GPUParticles3D, wind)


## Fountain pressure: heartbeat surges that die away over `duration` (0 =
## steady surges).
static func pulse_pressure(t: float, duration: float, hz: float = 1.2, decay: float = 1.5) -> float:
	var d: float = pow(clampf(1.0 - t / duration, 0.0, 1.0), decay) if duration > 0.0 else 1.0
	return d if hz <= 0.0 else d * (0.35 + 0.65 * pow(maxf(sin(t * TAU * hz), 0.0), 2.0))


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
	if m.particle_flag_damping_as_friction:  # a bigger one flies on for longer
		m.damping_max = float(base[5]) / s
		m.damping_min = m.damping_max
	var drip := p.get_node_or_null(^"Drip") as GPUParticles3D
	if drip and (drip.process_material as ParticleProcessMaterial).particle_flag_damping_as_friction:  # the smoke of a burning piece
		set_layer_scale(drip, s)
