class_name AimAssistConfig
extends Resource
## Soft aim assist (spec v2.2 2.3, cones per v2.3 3.3). At fire time only, a
## shot whose reticle is within the target's cone but not on it bends up to
## `max_deg[level]` toward the target's centre. While the reticle is on a
## target, aim input is scaled by 1 - `sticky[level]`. Levels: Off, Low,
## Medium, High.

@export var cone_deg_standard: float
@export var cone_deg_large: float
@export var cone_deg_mech: float
@export var max_deg: PackedFloat32Array
@export var sticky: PackedFloat32Array
