class_name RelicDef
extends Resource
## A run-wide passive (spec v2 9.9): MechStats changes like a module's,
## plus `effects` the run systems read by name (price_mult, reroll_mult,
## luck, heal_after_mission, interest, scrap; the economy, M15).

@export var id: StringName
@export var display_name: String
@export var description: String
@export var stat_add: Dictionary[StringName, float]
@export var stat_mult: Dictionary[StringName, float]
@export var effects: Dictionary[StringName, float]
