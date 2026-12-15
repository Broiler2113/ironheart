class_name MetaUnlock
extends RelicDef
## A meta-progression unlock (spec v2 5.7) in data/game/meta.tres: a
## chassis, a pilot perk, a paint, a module entering the shop pool, or a
## Heat level. Chassis and perks change the mech through RelicDef's
## stat_add / stat_mult and the run through its effects (RunState.effect);
## a Heat level's effects are its penalties. See docs/TUNING.md.

enum Kind { CHASSIS, PERK, PAINT, MODULE, HEAT }

@export var kind: Kind
## Pilot level that unlocks it (a Heat level: the Heat number, opened by
## winning a run at the Heat below).
@export var level: int
## Paint: the armor colour.
@export var color: Color
