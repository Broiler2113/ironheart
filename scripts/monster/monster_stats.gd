class_name MonsterStats
extends Resource
## Monster tuning (data/monster/monster_stats.tres). Parts are listed in
## target-cycling order. See docs/TUNING.md.

@export var parts: Array[MonsterPartStats] = []

@export_group("Damage")
## Share of a hit that always gets through armor.
@export var min_damage_share: float
## Core damage multiplier while all four back plates are intact; rises
## linearly to 1 as plates break.
@export var core_protected_mult: float
## Core multiplier once exposed (all plates broken, or phase 4).
@export var core_exposed_mult: float
## Eyes (head weak-point zone) multiplier.
@export var eye_mult: float
## Hide hits on the torso go to the core at this multiplier.
@export var torso_mult: float

@export_group("Poise")
@export var poise_threshold: float
## Poise lost per second once no poise damage arrived for poise_recovery_delay.
@export var poise_recovery: float
@export var poise_recovery_delay: float
@export var stagger_time: float
## Stagger when a part is severed or the head breaks.
@export var sever_stagger_time: float
## Poise threshold multiplier once the tail is gone (worse balance).
@export var tailless_poise_mult: float

@export_group("Legs")
@export var collapse_time: float
## HP fraction a broken leg regrows to when the monster gets up.
@export var leg_restore_after_collapse: float
## Fraction of max HP regrown per second after leg_regen_delay without damage.
@export var leg_regen_rate: float
@export var leg_regen_delay: float
## Regrowth stops at this fraction.
@export var leg_regen_cap: float
## Below this fraction a leg limps.
@export var limp_threshold: float

@export_group("Phases")
## Overall health below which phases 2, 3 and 4 start.
@export var phase_thresholds: PackedFloat32Array
