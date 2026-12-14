class_name MonsterPartStats
extends Resource
## Tuning for one monster part (a sub-resource of MonsterStats).

@export var id: StringName
@export var max_hp: float
## Share of each hit the part's armor blocks (0..1), applied first.
@export var armor_pct: float
## Flat damage removed from every hit after armor_pct.
@export var armor_flat: float
@export var mult_kinetic: float
@export var mult_acid: float
@export var mult_explosive: float
@export var mult_shock: float
@export var mult_plasma: float
@export var mult_fire: float
## Share of the derived overall health.
@export var weight: float
## Detaches as a rigid body at 0 HP (arms, tail).
@export var severable: bool
## Hits report as armor instead of flesh.
@export var armored: bool
## Legs: slowly regrow after a quiet spell and after a collapse.
@export var regenerates: bool


func type_mult(t: int) -> float:
	match t:
		DamageInfo.Type.ACID:
			return mult_acid
		DamageInfo.Type.EXPLOSIVE:
			return mult_explosive
		DamageInfo.Type.SHOCK:
			return mult_shock
		DamageInfo.Type.PLASMA:
			return mult_plasma
		DamageInfo.Type.FIRE:
			return mult_fire
	return mult_kinetic
