class_name GlassState
extends RefCounted
## The windshield layer (spec 7.2): star cracks that spread from impact
## points, films of blood, acid, dirt and dust, and the wiper. Everything
## stays until wiped; a wipe takes WIPE_TIME and leaves part of the blood
## as streaks. Blood also lands as `splats` (spec v2.2 3.7): sourced splat
## shapes that run down the glass and dry as they age. The Cockpit feeds it
## events and pushes it to the glass shader.

const MAX_CRACKS: int = 8
## An impact this close (UV) to a crack grows that crack.
const MERGE_DIST: float = 0.08
const WIPE_TIME: float = 0.9
## Share of the blood a wipe smears into streaks.
const BLOOD_RESIDUE: float = 0.35
## Water and frost settle toward the weather's level at these rates (per s).
const WET_RATE: float = 0.3
const FROST_RATE: float = 0.05
const MAX_SPLATS: int = 16
## Cells in the splat atlas (assets/textures/blood/glass_splats.png, 4x4).
const SPLAT_CELLS: int = 16

var cracks: Array[Vector4] = []  ## uv.x, uv.y, size 0..1, seed 0..1
var blood: float = 0.0
var acid: float = 0.0
var dirt: float = 0.0
var dust: float = 0.0
var streaks: float = 0.0
## Weather films (WeatherView): rain water and frost from the edges.
var wet: float = 0.0
var frost: float = 0.0
var wipe: float = -1.0  ## sweep progress 0..1 while wiping, -1 idle
var splats: Array[Vector4] = []  ## uv.x, uv.y, size (UV height), atlas cell
var splat_born: Array[float] = []
var time: float = 0.0
var _rng := RandomNumberGenerator.new()


func _init(p_seed: int = 1) -> void:
	_rng.seed = p_seed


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


## kind: blood, acid, dirt or dust.
func splatter(kind: StringName, amount: float) -> void:
	match kind:
		&"blood":
			blood = minf(blood + amount, 1.0)
			for i: int in ceili(amount * 6.0):
				if splats.size() >= MAX_SPLATS:
					splats.pop_front()
					splat_born.pop_front()
				splats.append(Vector4(_rng.randf_range(0.08, 0.92), _rng.randf_range(0.05, 0.75),
						_rng.randf_range(0.08, 0.2) * (0.6 + amount), float(_rng.randi() % SPLAT_CELLS)))
				splat_born.append(time)
		&"acid":
			acid = minf(acid + amount, 1.0)
		&"dirt":
			dirt = minf(dirt + amount, 1.0)
		&"dust":
			dust = minf(dust + amount, 1.0)


func start_wipe() -> bool:
	if wipe >= 0.0:
		return false
	wipe = 0.0
	return true


## Seconds since each splat landed, for the shader's runs and drying.
func splat_ages() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for b: float in splat_born:
		out.append(time - b)
	return out


func tick(delta: float) -> void:
	time += delta
	if wipe < 0.0:
		return
	wipe += delta / WIPE_TIME
	if wipe >= 1.0:
		wipe = -1.0
		streaks = minf(streaks + blood * BLOOD_RESIDUE, 1.0)
		blood = 0.0
		splats.clear()
		splat_born.clear()
		acid = 0.0
		dirt = 0.0
		dust = 0.0
		wet = 0.0


## Weather on the glass: water and frost settle toward their levels
## (the wiper clears water, not frost); sand and ash scour it as dust.
func weather(delta: float, p_wet: float, p_frost: float, dust_rate: float) -> void:
	wet = move_toward(wet, p_wet, delta * WET_RATE)
	frost = move_toward(frost, p_frost, delta * FROST_RATE)
	dust = minf(dust + dust_rate * delta, 1.0)


func is_clean() -> bool:
	return blood + acid + dirt + dust <= 0.0
