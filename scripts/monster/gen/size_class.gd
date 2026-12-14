class_name SizeClass
extends Resource
## A monster size class for MonsterGenerator (spec v2 11.2): body scale
## (1 = the 60 m hand-made monster), pace, toughness and how gameplay
## distances scale. See docs/TUNING.md.

@export var id: StringName
@export var display_name: String
@export var scale_min: float
@export var scale_max: float
## Range bands, melee reach, reach height and avoidance scale by this.
@export var reach_scale: float
@export var walk_speed: float
@export var turn_rate_deg: float
@export var hp_mult: float
@export var damage_mult: float
@export var building_damage_mult: float
@export var attack_interval_mult: float
## Sidestep while hunting (0 = never): every interval, for evade_time
## seconds at evade_speed, across the mech's line of fire.
@export var evade_interval: float
@export var evade_speed: float
@export var evade_time: float
## Attack ids a monster this size cannot make.
@export var banned: Array[StringName] = []
## Selection weight per region (RunState.region(); the last repeats).
@export var region_weights: PackedFloat32Array
