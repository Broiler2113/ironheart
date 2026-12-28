class_name BloodModel
extends RefCounted
## A kaiju's open wounds (spec v2.9 2.2): what each lets out a second, in
## heartbeats, until it clots. The body never runs dry (the user's word against
## the spec's finite supply). It only counts, in m3; Monster throws what `tick`
## gives. Nothing shows a number of it anywhere: how badly it bleeds is seen by
## the blood.

const MOST: int = 24  ## wounds kept apart; past that a new one makes the nearest worse
const SPEED: float = 0.7  ## m/s: how fast it comes out of a fresh wound, over its area
const NEAR: float = 3.5  ## m within which a hit opens the wound that is there further

## How much pressure the vessels behind a part have, times how freely they bleed.
const VESSELS: Dictionary[StringName, float] = {&"core": 1.6, &"head": 1.2, &"jaw": 0.8, &"left_arm": 1.0, &"right_arm": 1.0,
	&"left_leg": 1.1, &"right_leg": 1.1, &"tail": 0.9}

var heart_hz: float = 1.2
var clot_time: float = 8.0
## Each: node, at and out (its space), area (m2), vessels, age, open (1: fresh,
## 0: clotted), owed (m3 let go but not thrown yet).
var wounds: Array[Dictionary] = []
var _beat: float = 0.0


func _init(stats: MonsterStats) -> void:
	heart_hz = stats.heart_hz
	clot_time = stats.clot_time


## A wound of `area` m2 on `part`, at `at` facing `out` (world) on `node`.
func open(part: StringName, node: Node3D, at: Vector3, out: Vector3, area: float) -> void:
	var here: Vector3 = node.global_transform.affine_inverse() * at
	var near: Dictionary = {}
	var best: float = INF
	for w: Dictionary in wounds:
		if w["node"] == node:
			var d: float = (node.global_basis * (here - (w["at"] as Vector3))).length()
			if d < best:
				best = d
				near = w
	if not near.is_empty() and (best < NEAR or wounds.size() >= MOST):
		near["area"] = minf(float(near["area"]) + area, 12.0)
		near["open"] = minf(float(near["open"]) + area / float(near["area"]), 1.0)
		return
	wounds.append({"node": node, "at": here, "out": (node.global_basis.inverse() * out).normalized(), "area": area,
		"vessels": float(VESSELS.get(part, 0.7)), "age": 0.0, "open": 1.0, "owed": 0.0})


## What wound `w` lets out now, m3 a second.
func flow(w: Dictionary) -> float:
	return SPEED * float(w["area"]) * float(w["vessels"]) * pow(float(w["open"]), 1.5) * surge(_beat + float(w["at"].x) * 0.02)


## The heart's beat, 0.25 to 1.
static func surge(beat: float) -> float:
	return 0.25 + 0.75 * pow(0.5 + 0.5 * sin(beat * TAU), 2.0)


## Lets the wounds bleed for `dt`. What leaves them now: [wound, m3, how hard
## it is driven (0 to 1)]; small amounts gather until they make a parcel.
func tick(dt: float) -> Array[Array]:
	_beat += dt * heart_hz
	var out: Array[Array] = []
	for k: int in range(wounds.size() - 1, -1, -1):
		var w: Dictionary = wounds[k]
		if not is_instance_valid(w["node"]):
			wounds.remove_at(k)
			continue
		w["age"] = float(w["age"]) + dt
		w["open"] = float(w["open"]) * exp(-dt / (clot_time * (1.0 + 0.15 * float(w["area"]))))
		var f: float = flow(w)
		w["owed"] = float(w["owed"]) + f * dt
		if float(w["owed"]) >= clampf(f * 0.18, 0.008, 0.5):
			out.append([w, float(w["owed"]), clampf(float(w["open"]) * surge(_beat) * float(w["vessels"]) * minf(float(w["area"]) / 2.0, 1.2), 0.0, 1.3)])
			w["owed"] = 0.0
		elif float(w["open"]) < 0.04:
			wounds.remove_at(k)
	return out
