class_name GlassState
extends RefCounted
## The windshield layer (spec 7.2): star cracks that spread from impact
## points, films of blood, acid, dirt and dust, and the wiper. Everything
## stays until wiped; a wipe takes WIPE_TIME and leaves part of the blood
## as streaks. Blood, acid and dirt land as `splats` (spec v2.2 3.7): sourced
## splat shapes, drawn out the way they flew over the glass, that run down it
## and dry as they age. Blood lands on the very spot a gout reaches (`land`),
## the rest anywhere (`splatter`). The Cockpit feeds it and pushes it to the
## glass shader.

const MAX_CRACKS: int = 8
## An impact this close (UV) to a crack grows that crack.
const MERGE_DIST: float = 0.08
const WIPE_TIME: float = 0.9
## Share of the blood a wipe smears into streaks.
const BLOOD_RESIDUE: float = 0.35
## Water and frost settle toward the weather's level at these rates (per s).
const WET_RATE: float = 0.3
const FROST_RATE: float = 0.05
const MAX_SPLATS: int = 32
## Cells in the splat atlas (assets/textures/blood/splats.png, 4x4), four rows
## of four: straight on, at a slant, flat along the glass, single drops.
const SPLAT_CELLS: int = 16
## How big a splat is, its spikes and all, over the gout that makes it.
const SPLASH: float = 2.0
## How much of the blood film (0..1) a splat a metre across is worth.
const SPLAT_BLOOD: float = 0.25
## What lands as splats, in the shader's order: a splat's w is its atlas cell
## plus SPLAT_CELLS times its place here.
const SPLAT_KINDS: Array[StringName] = [&"blood", &"acid", &"dirt"]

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
var splats: Array[Vector4] = []  ## uv.x, uv.y, size (m), cell and kind
var splat_ways: Array[Vector4] = []  ## the way it flew over the glass (x right, y down), how far that drew it out, its pane
var splat_born: Array[float] = []
var panes: Array[Vector2] = [Vector2(4.8, 1.9)]  ## the panes' sizes (m): the Cockpit's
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
		&"acid":
			acid = minf(acid + amount, 1.0)
		&"dirt":
			dirt = minf(dirt + amount, 1.0)
		&"dust":
			dust = minf(dust + amount, 1.0)
	if SPLAT_KINDS.has(kind):
		for i: int in ceili(amount * 6.0):
			var pane: int = 0 if _rng.randf() < 0.6 else _rng.randi() % panes.size()
			_land(kind, pane, Vector2(_rng.randf_range(0.08, 0.92), _rng.randf_range(0.05, 0.75)),
				Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.7, 0.4), 1.0), _rng.randf_range(0.16, 0.4) * (0.6 + amount))


## A gout of blood `size` m thick reaches pane `pane` at `uv`, flying `way`
## (the pane's space: x right, y up, z in): a splat, and often drops round it.
func land(pane: int, uv: Vector2, way: Vector3, size: float) -> void:
	_land(&"blood", pane, uv, way, size * SPLASH)
	blood = minf(blood + size * SPLASH * SPLAT_BLOOD, 1.0)
	if _rng.randf() < 0.5:
		_land(&"blood", pane, uv, way, size * SPLASH * _rng.randf_range(1.1, 1.6), 12)


## `row`: the atlas cells to pick from, by default those for its slant.
func _land(kind: StringName, pane: int, uv: Vector2, way: Vector3, size: float, row: int = -1) -> void:
	if splats.size() >= MAX_SPLATS:  # the smallest gives way
		var least: int = 0
		for i: int in splats.size():
			if splats[i].z < splats[least].z:
				least = i
		_drop(least)
	var flat := Vector2(way.x, -way.y)
	var slant: float = flat.length() / maxf(way.length(), 0.001)
	if row < 0:
		row = 0 if slant < 0.4 else (4 if slant < 0.75 else 8)
	flat = flat.normalized() if slant > 0.12 else Vector2.from_angle(_rng.randf() * TAU)
	splats.append(Vector4(uv.x, uv.y, size, float(row + _rng.randi() % 4 + SPLAT_KINDS.find(kind) * SPLAT_CELLS)))
	splat_ways.append(Vector4(flat.x, flat.y, 1.0 + 0.6 * slant * slant, float(pane)))
	splat_born.append(time)


func _drop(i: int) -> void:
	splats.remove_at(i)
	splat_ways.remove_at(i)
	splat_born.remove_at(i)


## How long ago (s) the blade had last passed a spot as the wipe ends.
func _since_blade(i: int) -> float:
	var size: Vector2 = panes[mini(int(splat_ways[i].w), panes.size() - 1)]
	return atan2(1.08 - splats[i].y, (splats[i].x - 0.5) * size.x / size.y) / TAU * WIPE_TIME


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
		var past: float = (wipe - 1.0) * WIPE_TIME
		wipe = -1.0
		streaks = minf(streaks + blood * BLOOD_RESIDUE, 1.0)
		blood = 0.0
		for i: int in range(splats.size() - 1, -1, -1):  # what landed behind the blade stays
			if time - splat_born[i] - past > _since_blade(i):
				_drop(i)
			elif splats[i].w < SPLAT_CELLS:
				blood = minf(blood + splats[i].z * SPLAT_BLOOD, 1.0)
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


## Every trace of blood goes (gore switched off).
func wash() -> void:
	blood = 0.0
	streaks = 0.0
	for i: int in range(splats.size() - 1, -1, -1):
		if splats[i].w < SPLAT_CELLS:
			_drop(i)


func is_clean() -> bool:
	return blood + acid + dirt + dust <= 0.0
