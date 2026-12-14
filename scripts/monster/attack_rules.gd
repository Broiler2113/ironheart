class_name AttackRules
extends Resource
## Fairness minimums for monster attacks (spec v2 11.3), checked by
## AttackValidator. Per-shape arrays follow AttackStats.Shape: ARC, SWEEP,
## RING, PROJECTILE, CHARGE, GRAB, BEAM. See docs/TUNING.md.

## Shortest telegraph (s) per shape at the hardest difficulty and fastest phase.
@export var min_telegraph: PackedFloat32Array
## Shortest recovery (s) per shape after an attack or the end of a combo.
@export var min_recovery: PackedFloat32Array
## Shortest windup of a combo's follow-up hits.
@export var min_combo_telegraph: float
## Longest combo chain before a recovery.
@export var max_combo_hits: int
## Seconds the dodge bot waits after a telegraph starts before it moves.
@export var reaction_time: float
## Mech distances tried per range band.
@export var distance_samples: int
