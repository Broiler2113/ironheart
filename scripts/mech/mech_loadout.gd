class_name MechLoadout
extends Resource
## Installed modules (spec v2 9.2; data/mech/loadout_*.tres). M2 has the
## arm weapons and the shoulder pods; the other slots come with the hangar
## (M14).

@export var left_arm: WeaponStats
@export var right_arm: WeaponStats
@export var shoulders: WeaponStats


func modules() -> Array[WeaponStats]:
	var out: Array[WeaponStats] = []
	for m: WeaponStats in [left_arm, right_arm, shoulders]:
		if m:
			out.append(m)
	return out
