class_name BloodEmissionProfile
extends Resource
## One way blood leaves a wound (spec v2.9 2.3): jets, bursts, gushes, slugs
## and mist are all these fields in `data/vfx/sprays/<id>.tres`.
## `VfxManager.spray` lets one off: its blood flies as parcels (BloodGouts)
## and is what lands; `build` makes the aerosol and the torn flesh that go
## with it (EffectLibrary.make_particles). BloodModel's wounds bleed by the
## jet's.

const DIR: String = "res://data/vfx/sprays/"
## Every profile (prewarmed behind the loading screen; tests walk them).
const IDS: Array[StringName] = [&"arterial", &"puff", &"fan", &"exit", &"strands", &"curtain", &"mist", &"chunk_shower", &"blood_storm"]
## Kinds the Reduced gore setting leaves out (spec 3.8).
const FULL_ONLY: Array[StringName] = [&"gush", &"slug"]
## A spray at this scale emits all its particles; smaller ones fewer.
const FULL_SCALE: float = 2.0

@export var kind: StringName  ## jet, burst, gush, slug or mist
@export var pool: int  ## pooled copies of its aerosol and flesh
@export var volume: float  ## m3 at scale 1; grows with the scale's square
@export var parcels: float  ## how many parts it leaves in
@export var arc_length: float  ## m it carries on flat ground at 45 degrees without the air (sets the launch speed)
@export var spread: float  ## cone (deg) at scale 1; widens with the square root of the scale (hit energy)
@export var stray: float  ## how fast (m/s) a parcel's drops part from each other
@export var leave: float  ## s it takes to leave the wound
@export var sheet: float  ## m: it leaves along a line this wide across its way
@export var pulse_hz: float  ## a jet's heartbeat surges per second
@export var aimed: float  ## the share of it thrown at a mech within reach (0 to 1)
@export var mist: int  ## aerosol cards drifting with the wind
@export var chunks: int  ## torn flesh
@export var back_splash: float  ## scale of a fan thrown back at a shooter within back_range
@export var back_range: float  ## m

static var _cache: Dictionary = {}


static func get_profile(id: StringName) -> BloodEmissionProfile:
	if not _cache.has(id):
		var p: String = DIR + String(id) + ".tres"
		_cache[id] = load(p) as BloodEmissionProfile if ResourceLoader.exists(p) else null
	return _cache[id] as BloodEmissionProfile


## Launch speed (m/s) for `arc_length` at 45 degrees.
func speed() -> float:
	return sqrt(maxf(arc_length, 0.0) * BloodGouts.GRAVITY)


## The effect layers that go with the parcels, named Mist and Chunks.
func layers() -> Dictionary:
	var v: float = speed()
	var out: Dictionary = {}
	if mist > 0:
		out[&"Mist"] = {"amount": mist, "life": 2.2, "vel": [v * 0.15, v * 0.5], "spread": minf(spread + 20.0, 90.0), "drag": 0.12, "gravity": 0.8,
			"scale": [2.0, 5.5], "curve": "swell", "puff": &"wisp", "sphere": 0.6 + sheet * 0.1, "soft": 1.5,
			"colors": [Color(0.3, 0.02, 0.022, 0.0), Color(0.3, 0.02, 0.022, 0.42), Color(0.3, 0.025, 0.025, 0.16), Color(0.3, 0.03, 0.03, 0.0)]}
	if chunks > 0:
		out[&"Chunks"] = {"amount": chunks, "life": 2.6, "vel": [v * 0.4, v * 0.8], "spread": minf(spread + 25.0, 90.0), "gravity": 30.0,
			"scale": [0.3, 0.9], "curve": "none", "gib": &"flesh", "collide": true, "bounce": 0.15}
	return out


## Their node: a child GPUParticles3D per layer; none: it is only blood.
func build(particle_mult: float) -> Node3D:
	var root := Node3D.new()
	var life: float = 0.0
	var total: int = 0
	var ls: Dictionary = layers()
	for n: StringName in ls:
		var p: GPUParticles3D = EffectLibrary.make_particles(ls[n] as Dictionary, particle_mult, true)
		p.name = String(n)
		p.process_material.set_meta(&"spread", (p.process_material as ParticleProcessMaterial).spread)
		root.add_child(p)
		life = maxf(life, p.lifetime)
		total += p.amount
	root.set_meta(&"life", life)
	root.set_meta(&"particles", total)
	return root
