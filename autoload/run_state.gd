extends Node
## The current roguelike run (spec v2 section 5): depth and money, plus the
## random streams in RunRng. SaveManager writes it after each mission, shop
## and node choice. The run layer that fills it (economy, node map, mech
## damage carried between missions) comes with v2 M5, M15 and M18; until then
## a fight is a run of one mission.

var active: bool = false
var depth: int = 0
var money: int = 0


func new_run(p_seed: int) -> void:
	RunRng.start(p_seed)
	active = true
	depth = 0
	money = 0


func to_dict() -> Dictionary:
	return {"rng": RunRng.save_state(), "depth": depth, "money": money}


func from_dict(d: Dictionary) -> void:
	RunRng.load_state(d["rng"])
	depth = int(d["depth"])
	money = int(d["money"])
	active = true
