class_name ConsumableDef
extends Resource
## A consumable (spec v2 9.5): bought in the shop, used up by the next
## mission, where its `stat_add` changes the mech like a relic's.

@export var id: StringName
@export var display_name: String
@export var description: String
@export var price: float
@export var stat_add: Dictionary[StringName, float]
