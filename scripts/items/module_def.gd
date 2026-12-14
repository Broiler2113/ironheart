class_name ModuleDef
extends Resource
## A module (spec v2 9.1): what it is, which slot it fits, its cost in
## weight, power and heat, and what it changes. Weapon modules carry their
## WeaponStats; the rest change MechStats fields (`stat_add`, then
## `stat_mult`; keys `hp_<component>` scale a component's HP). All in
## data/items/item_catalog.tres.

enum Slot { HEAD, TORSO, ARM, SHOULDER, BACK, LEGS, UTILITY }

@export var id: StringName
@export var display_name: String
@export var description: String
@export var slot: Slot
## Occupies both arms (installed in the right arm's slot).
@export var two_handed: bool
## Tonnes and power on top of its weapon's, and heat per second while
## installed.
@export var weight: float
@export var power_draw: float
@export var heat_cost: float
@export var tags: Array[StringName]
@export var stat_add: Dictionary[StringName, float]
@export var stat_mult: Dictionary[StringName, float]
@export var weapon: WeaponStats
## Rarities it can roll at (ItemCatalog.Rarity); a legendary is only that.
@export var rarity_min: int
@export var rarity_max: int
@export var set_id: StringName
@export var shop_weight: float
## Meta unlock that makes it appear (empty: always).
@export var unlock_id: StringName
## Placeholder look on the mech: a box of this size and colour on the slot.
@export var look_size: Vector3
@export var look_color: Color


func weight_total() -> float:
	return weight + (weapon.weight if weapon else 0.0)


func power_total() -> float:
	return power_draw + (weapon.power_draw if weapon else 0.0)
