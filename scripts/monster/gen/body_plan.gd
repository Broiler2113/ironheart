class_name BodyPlan
extends Resource
## A monster body plan for MonsterGenerator (spec v2 11.1). Every plan uses
## the same twelve part slots (head, jaw, arms, tail, four plates, legs,
## core); the plan changes how MonsterBody lays them out, what they are
## called and which attacks it can make. A flyer hovers between attacks
## and dives to the ground for close ones; a hive crawls like a quadruped
## with brood sacs on its back. See docs/TUNING.md.

enum Style { BIPED, QUADRUPED, SERPENTINE, FLYER, HIVE }

@export var id: StringName
@export var display_name: String
@export var style: Style
## Part id -> name on the HUD and status screen (missing: from the id).
@export var part_names: Dictionary[StringName, String]
## Attack ids this plan cannot make.
@export var banned: Array[StringName] = []
@export var hp_mult: float
@export var walk_speed_mult: float
## Selection weight.
@export var weight: float
## Flyers: hover height between ground attacks (m at body scale 1).
@export var fly_height: float
## Attacks every monster of this plan has (the hive's brood swarm).
@export var attacks: Array[AttackStats]
