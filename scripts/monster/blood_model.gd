class_name BloodModel
extends RefCounted
## The blood in a kaiju (spec v2.9 2.2): how much it has left, what each
## wound lets out of it a second, in heartbeats, until it clots or none is
## left. It only counts, in m3; Monster throws what `tick` gives. Nothing
## shows a number of it anywhere: how badly it bleeds is seen by the blood.

const MOST: int = 24  ## wounds kept apart; past that a new one makes the nearest worse
const SPEED: float = 0.7  ## m/s: how fast it comes out of a fresh wound at full pressure, over its area
const NEAR: float = 3.5  ## m within which a hit opens the wound that is there further

## How much pressure the vessels behind a part have, times how freely they bleed.
const VESSELS: Dictionary[StringName, float] = {&"core": 1.6, &"head": 1.2, &"jaw": 0.8, &"left_arm": 1.0, &"right_arm": 1.0,
	&"left_leg": 1.1, &"right_leg": 1.1, &"tail": 0.9}

var full: float = 0.0
var left: float = 0.0
var heart_hz: float = 1.2
var clot_time: float = 8.0
## Each: node, at and out (its space), area (m2), vessels, age, open (1: fresh,
## 0: clotted), owed (m3 let go but not thrown yet), own (m3 a torn-off limb
## has of its own, -1: the body's).
var wounds: Array[Dictionary] = []
var _beat: float = 0.0


func _init(stats: MonsterStats) -> void:
	# As heavy as something of a man's build and its height.
	full = pow(stats.height / 1.8, 3.0) * 0.075 * stats.blood_share
	left = full
	heart_hz = stats.heart_hz
	clot_time = stats.clot_time


## 0 to 1: what drives it out sinks as the body empties.
func pressure() -> float:
	return sqrt(clampf(left / maxf(full, 0.001), 0.0, 1.0))


## Takes up to `volume` out of the body for a burst; what it can give.
func draw(volume: float) -> float:
	var v: float = minf(volume, left * 0.2)
	left -= v
	return v


## A wound of `area` m2 on `part`, at `at` facing `out` (world) on `node`.
func open(part: StringName, node: Node3D, at: Vector3, out: Vector3, area: float, limb: float = -1.0) -> void:
	var here: Vector3 = node.global_transform.affine_inverse() * at
	var near: Dictionary = {}
	var best: float = INF
	for w: Dictionary in wounds:
		if w["node"] == node and float(w["own"]) < 0.0 and limb < 0.0:
			var d: float = (node.global_basis * (here - (w["at"] as Vector3))).length()
			if d < best:
				best = d
				near = w
	if not near.is_empty() and (best < NEAR or wounds.size() >= MOST):
		near["area"] = minf(float(near["area"]) + area, 12.0)
		near["open"] = minf(float(near["open"]) + area / float(near["area"]), 1.0)
		return
	if limb >= 0.0:
		limb = minf(limb * full, left)
		left -= limb
	wounds.append({"node": node, "at": here, "out": (node.global_basis.inverse() * out).normalized(), "area": area,
		"vessels": float(VESSELS.get(part, 0.7)), "age": 0.0, "open": 1.0, "owed": 0.0, "own": limb})


## What wound `w` lets out now, m3 a second.
func flow(w: Dictionary) -> float:
	return SPEED * float(w["area"]) * float(w["vessels"]) * pow(float(w["open"]), 1.5) * _push(w) * surge(_beat + float(w["at"].x) * 0.02)


func _push(w: Dictionary) -> float:
	return pressure() if float(w["own"]) < 0.0 else sqrt(clampf(float(w["own"]) / (0.05 * full), 0.0, 1.0))


## The heart's beat, 0.25 to 1.
static func surge(beat: float) -> float:
	return 0.25 + 0.75 * pow(0.5 + 0.5 * sin(beat * TAU), 2.0)


## Lets the wounds bleed for `dt`. What leaves them now: [wound, m3, how hard
## it is driven (0 to 1)]; small amounts gather until they make a parcel.
func tick(dt: float) -> Array[Array]:
	_beat += dt * heart_hz
	left = minf(left + full * 0.0015 * dt, full)
	var out: Array[Array] = []
	for k: int in range(wounds.size() - 1, -1, -1):
		var w: Dictionary = wounds[k]
		if not is_instance_valid(w["node"]):
			wounds.remove_at(k)
			continue
		w["age"] = float(w["age"]) + dt
		w["open"] = float(w["open"]) * exp(-dt / (clot_time * (1.0 + 0.15 * float(w["area"]))))
		var f: float = flow(w)
		var has: float = left if float(w["own"]) < 0.0 else float(w["own"])
		var v: float = minf(f * dt, has)
		if float(w["own"]) < 0.0:
			left -= v
		else:
			w["own"] = has - v
		w["owed"] = float(w["owed"]) + v
		if float(w["owed"]) >= clampf(f * 0.18, 0.008, 0.5):
			out.append([w, float(w["owed"]), clampf(float(w["open"]) * _push(w) * surge(_beat) * float(w["vessels"]) * minf(float(w["area"]) / 2.0, 1.2), 0.0, 1.3)])
			w["owed"] = 0.0
		elif float(w["open"]) < 0.04:
			if float(w["own"]) < 0.0:
				left += float(w["owed"])
			wounds.remove_at(k)
	return out
