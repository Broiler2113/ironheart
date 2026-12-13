class_name MechComponentStats
extends Resource
## Tuning for one mech component (a sub-resource of MechStats).

@export var id: StringName
@export var max_hp: float
## Share of each hit the armor blocks (0..1), applied first.
@export var armor_pct: float
## Flat damage removed from every hit after armor_pct.
@export var armor_flat: float
