class_name DifficultyPreset
extends Resource
## Difficulty tuning (data/difficulty/*.tres). See docs/TUNING.md.

@export var display_name: String = ""
@export var monster_damage_mult: float
@export var monster_hp_mult: float
@export var telegraph_mult: float
@export var heat_dissipation_mult: float
@export var repair_charges: int
