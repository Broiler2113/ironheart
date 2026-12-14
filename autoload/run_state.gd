extends Node
## The current roguelike run (spec v2 section 5): depth and money, plus the
## random streams in RunRng. SaveManager writes it after each mission, shop
## and node choice. The mech's damage (MechIntegrity.to_dict) carries from
## a won mission to the next (spec v2 M5). The economy and node map come
## with M15 and M18; until then a fight is a run of one mission.

var active: bool = false
var depth: int = 0
var money: int = 0
## MechIntegrity.to_dict() after the last won mission; {} = undamaged.
var mech: Dictionary = {}


func new_run(p_seed: int) -> void:
	RunRng.start(p_seed)
	active = true
	depth = 0
	money = 0
	mech = {}


func to_dict() -> Dictionary:
	return {"rng": RunRng.save_state(), "depth": depth, "money": money, "mech": mech}


func from_dict(d: Dictionary) -> void:
	RunRng.load_state(d["rng"])
	depth = int(d["depth"])
	money = int(d["money"])
	mech = d["mech"] as Dictionary
	active = true
