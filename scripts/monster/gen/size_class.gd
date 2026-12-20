class_name SizeClass
extends Resource
## A monster size class for MonsterGenerator (spec v2.3 3.1): standing
## height, pace, toughness and how gameplay distances scale. No monster is
## shorter than the mech (MonsterGenerator.MIN_HEIGHT). See docs/TUNING.md.

@export var id: StringName
@export var display_name: String
## Standing height range (m); the body scale is height / BodyPlan.height.
@export var height_min: float
@export var height_max: float
## Range bands, melee reach, reach height and avoidance scale by this.
@export var reach_scale: float
@export var walk_speed: float
@export var turn_rate_deg: float
@export var hp_mult: float
@export var damage_mult: float
@export var building_damage_mult: float
@export var attack_interval_mult: float
## Attack ids a monster this size cannot make.
@export var banned: Array[StringName] = []
## Selection weight per region (RunState.region(); the last repeats).
@export var region_weights: PackedFloat32Array
