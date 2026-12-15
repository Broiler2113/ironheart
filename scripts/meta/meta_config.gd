class_name MetaConfig
extends Resource
## Meta-progression tuning (spec v2 5.7): pilot XP per run and the unlock
## list. data/game/meta.tres; see docs/TUNING.md.

const PATH: String = "res://data/game/meta.tres"

## XP per node cleared, per monster killed, per region entered past the
## first, and for winning the run.
@export var xp_node: int
@export var xp_kill: int
@export var xp_region: int
@export var xp_win: int
## Extra XP share per Heat level.
@export var xp_heat: float
## XP from level n to n+1 is level_xp * (n + 1).
@export var level_xp: int
## Perks picked at the start of a run.
@export var perk_slots: int
@export var unlocks: Array[MetaUnlock]


static func get_config() -> MetaConfig:
	return load(PATH) as MetaConfig


## Unlocks of a kind in list order.
func of(kind: MetaUnlock.Kind) -> Array[MetaUnlock]:
	var out: Array[MetaUnlock] = []
	for u: MetaUnlock in unlocks:
		if u.kind == kind:
			out.append(u)
	return out


func find(id: StringName) -> MetaUnlock:
	for u: MetaUnlock in unlocks:
		if u.id == id:
			return u
	return null


## Pilot level for total XP.
func level_for(xp: int) -> int:
	var lv: int = 0
	var need: int = level_xp
	while level_xp > 0 and xp >= need:
		xp -= need
		lv += 1
		need = level_xp * (lv + 1)
	return lv
