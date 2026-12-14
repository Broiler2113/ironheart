class_name PartVariant
extends Resource
## A part type from the generator's library (spec v2 11.1 step 3): one per
## slot per monster. See docs/TUNING.md.

@export var id: StringName
@export var display_name: String
## head, jaw, arm (both), tail, plate (all four) or leg (both).
@export var slot: StringName
@export var hp_mult: float
## Added to the part's armor_pct.
@export var armor_add: float
## A damage type (DamageInfo.Type) the part is weak to, -1 for none, and
## the multiplier hits of that type get.
@export var weak_type: int
@export var weak_mult: float
## Size of the part's model (1 = as built).
@export var look_scale: float
@export var weight: float
