extends Node
## Progress kept across runs (spec v2 5.7), saved apart from the run
## (SaveManager.save_meta): pilot XP (the level comes from it), the ids of
## the unlocks reached (chassis, perks, paints, modules in the shop pool),
## the highest Heat a run was won at, and runs played and won.

var pilot_xp: int = 0
var unlocks: Array[String] = []
var heat_won: int = -1
var runs: int = 0
var wins: int = 0
## The meta save was read this session (the main menu reads it once).
var loaded: bool = false


func level() -> int:
	return MetaConfig.get_config().level_for(pilot_xp)


## Unlocked: a Heat level up to one above the highest won, anything else
## once its level is reached.
func has(u: MetaUnlock) -> bool:
	if u.kind == MetaUnlock.Kind.HEAT:
		return u.level <= heat_won + 1
	return u.level <= 0 or unlocks.has(String(u.id))


func max_heat() -> int:
	return mini(heat_won + 1, MetaConfig.get_config().of(MetaUnlock.Kind.HEAT).size())


## Pilot XP for a finished run (won or lost), scaled by its Heat. Returns
## {xp, level, before, new: Array[MetaUnlock]}.
func finish_run(won: bool, heat: int, nodes: int, kills: int, regions: int) -> Dictionary:
	var c := MetaConfig.get_config()
	var xp: int = roundi((nodes * c.xp_node + kills * c.xp_kill + regions * c.xp_region + (c.xp_win if won else 0)) * (1.0 + c.xp_heat * heat))
	var before: int = level()
	pilot_xp += xp
	runs += 1
	if won:
		wins += 1
		heat_won = maxi(heat_won, heat)
	return {"xp": xp, "level": level(), "before": before, "new": refresh()}


## Adds the unlocks the pilot level now reaches; returns them.
func refresh() -> Array[MetaUnlock]:
	var fresh: Array[MetaUnlock] = []
	for u: MetaUnlock in MetaConfig.get_config().unlocks:
		if u.kind != MetaUnlock.Kind.HEAT and u.level <= level() and not unlocks.has(String(u.id)):
			unlocks.append(String(u.id))
			fresh.append(u)
	return fresh


func to_dict() -> Dictionary:
	return {"pilot_xp": pilot_xp, "unlocks": unlocks, "heat_won": heat_won, "runs": runs, "wins": wins}


func from_dict(d: Dictionary) -> void:
	pilot_xp = int(d["pilot_xp"])
	unlocks.assign(d["unlocks"] as Array)
	heat_won = int(d["heat_won"])
	runs = int(d["runs"])
	wins = int(d["wins"])
