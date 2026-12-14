extends Node
## Progress kept across runs (spec v2 section 5.7), saved apart from the run:
## pilot XP and unlock ids. Perks, chassis, paints and Heat levels come with
## meta-progression (v2 M20).

var pilot_xp: int = 0
var unlocks: Array[String] = []


func to_dict() -> Dictionary:
	return {"pilot_xp": pilot_xp, "unlocks": unlocks}


func from_dict(d: Dictionary) -> void:
	pilot_xp = int(d["pilot_xp"])
	unlocks.assign(d["unlocks"] as Array)
