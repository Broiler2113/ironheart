class_name GlassState
extends RefCounted
## The windshield layer (spec 7.2): star cracks that spread from impact
## points, films of dirt and dust, what sticks to it (`film`, a GlassFilm:
## blood, acid and mud) and the wiper. Everything stays until wiped. A dry
## wipe smears the blood; pressed again while it sweeps, the washer sprays and
## the next sweep takes even what has dried. The Cockpit feeds it and pushes
## it to the glass shader.

const MAX_CRACKS: int = 8
## An impact this close (UV) to a crack grows that crack.
const MERGE_DIST: float = 0.08
const WIPE_TIME: float = 0.9
## Water and frost settle toward the weather's level at these rates (per s).
const WET_RATE: float = 0.3
const FROST_RATE: float = 0.05
## What sticks to the glass, as Events.glass_splatter names it.
const STICKS: Dictionary[StringName, GlassFilm.Fluid] = {&"blood": GlassFilm.Fluid.BLOOD, &"acid": GlassFilm.Fluid.ACID, &"dirt": GlassFilm.Fluid.MUD}

var cracks: Array[Vector4] = []  ## uv.x, uv.y, size 0..1, seed 0..1
var blood: float:  ## the share of the glass under it, 1: as much as it takes
	get: return clampf(film.covered() / GlassFilm.MOST, 0.0, 1.0)
var acid: float:
	get: return film.covered(-1, GlassFilm.Fluid.ACID)
var dirt: float = 0.0
var dust: float = 0.0
var film: GlassFilm = null
## Weather films (WeatherView): rain water and frost from the edges.
var wet: float = 0.0
var frost: float = 0.0
var wipe: float = -1.0  ## sweep progress 0..1 while wiping, -1 idle
var washer: bool = false  ## it sprays: this sweep takes everything
var _wash_next: bool = false
var _rng := RandomNumberGenerator.new()


func _init(p_seed: int = 1) -> void:
	_rng.seed = p_seed
	film = GlassFilm.new(p_seed)
	film.use([Vector2(4.8, 1.9)], false)  # until the Cockpit has built its panes


## A hit on the cockpit or a damaged torso. Near an existing crack (or with
## no room left, on the smallest one) the crack grows instead.
func impact(uv: Vector2, strength: float) -> void:
	var grow: int = -1
	for i: int in cracks.size():
		if Vector2(cracks[i].x, cracks[i].y).distance_to(uv) < MERGE_DIST:
			grow = i
			break
	if grow < 0 and cracks.size() >= MAX_CRACKS:
		grow = 0
		for i: int in cracks.size():
			if cracks[i].z < cracks[grow].z:
				grow = i
	if grow >= 0:
		cracks[grow].z = minf(cracks[grow].z + strength * 0.5, 1.0)
		return
	cracks.append(Vector4(uv.x, uv.y, clampf(strength, 0.1, 1.0), _rng.randf()))


## How much of the windshield is cracked open, 0..1 (half the crack slots
## fully grown is all of it): the cockpit muffles less outside sound.
func damage() -> float:
	var total: float = 0.0
	for c: Vector4 in cracks:
		total += c.z
	return clampf(total * 2.0 / float(MAX_CRACKS), 0.0, 1.0)


## kind: blood, acid, dirt or dust. No one parcel's: it comes from close by.
func splatter(kind: StringName, amount: float) -> void:
	if kind == &"dirt":
		dirt = minf(dirt + amount, 1.0)
	elif kind == &"dust":
		dust = minf(dust + amount, 1.0)
	if not STICKS.has(kind):
		return
	for i: int in ceili(amount * 6.0):
		var k: int = 0 if _rng.randf() < 0.6 else _rng.randi() % film.panes.size()
		var at: Vector2 = Vector2(_rng.randf_range(0.08, 0.92), _rng.randf_range(0.05, 0.75)) * film.panes[k].size
		film.land(k, at, Vector3(_rng.randf_range(-20.0, 20.0), _rng.randf_range(-14.0, 8.0), 20.0),
			_rng.randf_range(0.008, 0.022) * (0.6 + amount), 0.5, _rng.randi() % BloodGouts.SEEDS, Basis.IDENTITY, STICKS[kind])


## False while it sweeps with the washer on already.
func start_wipe() -> bool:
	if wipe < 0.0:
		wipe = 0.0
		return true
	if washer or _wash_next:
		return false
	_wash_next = true
	wet = 1.0
	return true


## Where the blade is after so much of the sweep: out to the left and back.
static func blade(t: float) -> float:
	return (2.0 * t if t < 0.5 else 2.0 - 2.0 * t) * PI


func tick(delta: float) -> void:
	if wipe >= 0.0:
		var was: float = wipe
		wipe = minf(wipe + delta / WIPE_TIME, 1.0)
		if was < 0.5 and wipe > 0.5:
			film.sweep(blade(was), PI, washer)
			was = 0.5
		film.sweep(blade(was), blade(wipe), washer)
		if wipe >= 1.0:
			dirt = 0.0
			dust = 0.0
			wet = 1.0 if _wash_next else 0.0
			washer = _wash_next
			_wash_next = false
			wipe = 0.0 if washer else -1.0
	film.tick(delta)


## Weather on the glass: water and frost settle toward their levels
## (the wiper clears water, not frost); sand and ash scour it as dust.
func weather(delta: float, p_wet: float, p_frost: float, dust_rate: float) -> void:
	wet = move_toward(wet, p_wet, delta * WET_RATE)
	frost = move_toward(frost, p_frost, delta * FROST_RATE)
	dust = minf(dust + dust_rate * delta, 1.0)


## Everything on the glass goes (gore switched off).
func wash() -> void:
	film.sweep(0.0, PI, true)


func is_clean() -> bool:
	return film.covered() + film.covered(-1, GlassFilm.Fluid.ACID) + film.covered(-1, GlassFilm.Fluid.MUD) + dirt + dust < 0.002
