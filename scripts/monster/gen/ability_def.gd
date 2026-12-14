class_name AbilityDef
extends Resource
## A monster ability (spec v2 11.1 step 4): the attacks it brings. See
## docs/TUNING.md.

@export var id: StringName
@export var display_name: String
## Element hint for the briefing (DamageInfo.Type).
@export var element: int
@export var attacks: Array[AttackStats] = []
@export var weight: float
