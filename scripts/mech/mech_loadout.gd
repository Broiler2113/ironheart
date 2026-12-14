class_name MechLoadout
extends Resource
## The starting loadout (data/mech/loadout_default.tres): a module id per
## slot (Loadout.SLOTS), installed at Common without affixes. Empty slots
## leave the chassis as it is.

@export var slots: Dictionary[StringName, StringName]
