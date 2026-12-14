class_name TraitDef
extends Resource
## A monster trait (spec v2 11.1 step 5). See docs/TUNING.md.

@export var id: StringName
@export var display_name: String
@export var description: String
## MonsterStats field -> multiplier (an array field: every entry).
@export var stat_mult: Dictionary[StringName, float]
## Attack id -> selection weight multiplier.
@export var attack_weight: Dictionary[StringName, float]
## Attacks it adds (unless the plan or size bans them).
@export var attacks: Array[AttackStats] = []
@export var part_hp_mult: float
@export var part_armor_add: float
@export var weight: float
