class_name SprayProfile
extends Resource
## One blood spray (spec v2.3 8.1): arterial arcs, fans, exit sprays,
## strands, curtains, mist, chunk showers and the blood storm are all these
## fields in `data/vfx/sprays/<id>.tres`. `build` turns one into effect
## layers (EffectLibrary.make_particles); `VfxManager.spray` spawns it,
## pushes it with the wind, pulses a jet and traces where its drops land.

const DIR: String = "res://data/vfx/sprays/"
## Every profile (prewarmed behind the loading screen; tests walk them).
const IDS: Array[StringName] = [&"arterial", &"fan", &"exit", &"strands", &"curtain", &"mist", &"chunk_shower", &"blood_storm"]
## Kinds the Reduced gore setting leaves out (spec 8.3).
const FULL_ONLY: Array[StringName] = [&"strands", &"curtain", &"storm"]
## A spray at this scale emits all its particles; smaller ones fewer.
const FULL_SCALE: float = 2.0

@export var kind: StringName  ## arc, fan, exit, strands, curtain, mist, chunks or storm
@export var pool: int  ## pooled copies of a burst (jets and storms are built per use)
@export var droplets: int  ## drops per burst, or drops in the air at once for a jet or storm
@export var arc_length: float  ## m a drop carries on flat ground at 45 degrees (sets the launch speed)
@export var gravity: float  ## m/s2 on the drops
@export var spread: float  ## cone (deg) at scale 1; widens with the square root of the scale (hit energy)
@export var size_min: float  ## smallest drop (m)
@export var size_max: float  ## largest drop (m)
@export var drag: float  ## per-drop slowing (m/s2)
@export var wind: float  ## m/s2 of push per m/s of wind; mist takes three times it
@export var duration: float  ## 0: one burst; else a jet or shower lasting this many seconds
@export var pulse_hz: float  ## heartbeat surges per second (0: steady)
@export var decay: float  ## pressure falls as (1 - t / duration) ^ decay over the jet
@export var sheet: float  ## curtain width (m): drops leave along a line across the spray
@export var area: float  ## storm radius (m): drops fall from a disc this wide
@export var height: float  ## storm: how high above the spawn point the drops start (m)
@export var ribbons: int  ## strands per burst: trails that stretch and break
@export var ribbon_time: float  ## how long a strand trails behind its head (s)
@export var mist: int  ## aerosol cards drifting with the wind
@export var chunks: int  ## flesh and bone fragments, each dripping a blood trail
@export var back_splash: float  ## exit sprays: scale of a fan thrown back at a shooter within back_range
@export var back_range: float  ## m
@export var splats: int  ## landing points traced per burst: ground splats and pools, streaks down walls, the mech
@export var splat_size: float  ## m, at scale 1
@export var glass: float  ## splatter on the mech's glass when the spray reaches it (0 to 1)

static var _cache: Dictionary = {}


static func get_profile(id: StringName) -> SprayProfile:
	if not _cache.has(id):
		var p: String = DIR + String(id) + ".tres"
		_cache[id] = load(p) as SprayProfile if ResourceLoader.exists(p) else null
	return _cache[id] as SprayProfile


## Launch speed (m/s) for `arc_length` at 45 degrees.
func speed() -> float:
	return sqrt(maxf(arc_length, 0.0) * maxf(gravity, 0.1))


## How long a drop flies: up and down an arc, plus a fall from the wound's height.
func flight() -> float:
	return sqrt(2.0 * height / maxf(gravity, 0.1)) + 0.6 if kind == &"storm" else 1.41 * speed() / maxf(gravity, 0.1) + 1.2


## The effect layers, named Drops, Ribbons, Mist and Chunks.
func layers() -> Dictionary:
	var v: float = speed()
	var out: Dictionary = {}
	if droplets > 0:
		var d: Dictionary = {"amount": droplets, "life": flight(), "vel": [v * 0.7, v], "spread": spread, "gravity": gravity,
			"damping": drag, "scale": [size_min, size_max], "curve": "none", "sprite": &"drops", "fluid": &"blood",
			"alpha": [1.0, 1.0], "splash": true}
		if sheet > 0.0:
			d["box"] = Vector3(sheet * 0.5, 0.4, 0.4)
		if area > 0.0:
			d["box"] = Vector3(area, 1.0, area)
			d["vel"] = [0.0, 3.0]
		out[&"Drops"] = d
	if ribbons > 0:
		out[&"Ribbons"] = {"amount": ribbons, "life": flight() * 0.6, "vel": [v * 0.55, v * 0.85], "spread": spread * 0.7,
			"gravity": gravity, "damping": drag, "scale": [size_min * 0.5, size_max * 0.5], "curve": "none",
			"fluid": &"blood", "alpha": [1.0, 0.0], "trail": ribbon_time}
	if mist > 0:
		var m: Dictionary = {"amount": mist, "life": 2.6, "vel": [1.0, 5.0], "spread": 90.0, "gravity": 0.5,
			"scale": [size_max * 5.0, size_max * 12.0], "curve": "grow", "sprite": &"mist", "fluid": &"blood",
			"alpha": [0.55, 0.0], "sphere": 1.5 + sheet * 0.3}
		if area > 0.0:  # a storm's haze sinks through the whole shower
			m.merge({"box": Vector3(area, 1.0, area), "vel": [8.0, 14.0], "spread": 15.0, "gravity": gravity * 0.2, "life": flight()}, true)
		out[&"Mist"] = m
	if chunks > 0:
		out[&"Chunks"] = {"amount": chunks, "life": 2.6, "vel": [v * 0.4, v * 0.8], "spread": spread + 25.0, "gravity": 30.0,
			"scale": [0.8, 2.0], "curve": "none", "sprite": &"chunks", "colors": [Color(0.9, 0.78, 0.76), Color(0.55, 0.42, 0.4)],
			"collide": true, "bounce": 0.15, "drip": 14.0}
	return out


## One spray's node: a child GPUParticles3D per layer. `one_shot` for bursts.
func build(particle_mult: float, one_shot: bool) -> Node3D:
	var root := Node3D.new()
	var life: float = 0.0
	var total: int = 0
	var ls: Dictionary = layers()
	for n: StringName in ls:
		var layer: Dictionary = ls[n]
		var p: GPUParticles3D = EffectLibrary.make_particles(layer, particle_mult, one_shot)
		p.name = String(n)
		var m := p.process_material as ParticleProcessMaterial
		m.set_meta(&"spread", m.spread)
		m.set_meta(&"box", m.emission_box_extents)
		m.set_meta(&"wind", wind * (3.0 if n == &"Mist" else 1.0))
		root.add_child(p)
		life = maxf(life, p.lifetime)
		for q: Node in [p] + p.get_children():
			total += (q as GPUParticles3D).amount if q is GPUParticles3D else 0
	root.set_meta(&"life", life)
	root.set_meta(&"particles", total)
	return root
