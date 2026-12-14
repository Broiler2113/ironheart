class_name AffixDef
extends Resource
## A rolled modifier on a module (spec v2 9.1, 9.6). `stat_add` /
## `stat_mult` change MechStats like a module's; `weapon_mult` scales the
## module's WeaponStats fields; `damage_type` (when `sets_type`), `pierce`
## and `blast_add` change its rounds; `weight_mult` its own weight (0
## leaves it).

@export var id: StringName
@export var display_name: String
@export var slots: Array[ModuleDef.Slot]
@export var tags: Array[StringName]
@export var stat_add: Dictionary[StringName, float]
@export var stat_mult: Dictionary[StringName, float]
@export var weapon_mult: Dictionary[StringName, float]
@export var sets_type: bool
@export var damage_type: DamageInfo.Type
@export var pierce: float
@export var blast_add: float
@export var weight_mult: float
@export var rarity_weight: float
@export var exclusive_with: Array[StringName]
## Black Market only (spec v2 8.8): never rolled on ordinary modules.
@export var cursed: bool
