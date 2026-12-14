class_name SetDef
extends Resource
## A module set (spec v2 9.7): modules with this set_id count as pieces;
## at 2, 3 and 4 pieces it adds these MechStats bonuses (each on top of
## the last).

@export var id: StringName
@export var display_name: String
@export var two: Dictionary[StringName, float]
@export var three: Dictionary[StringName, float]
@export var four: Dictionary[StringName, float]
