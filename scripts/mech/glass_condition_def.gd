class_name GlassConditionDef
extends Resource
## Spec v2.5 2.2: how one thing that settles on the windows comes off again
## (`data/mech/glass/<id>.tres`). All of them run from 0 (clean) to 1.

@export var id: StringName
## How much of the view it takes away at 1.
@export var hides: float
## The share a stroke of the dry blade takes off, and one with the washer.
@export var dry_takes: float
@export var washed_takes: float
## The share of what the blade takes that it only pushes to the glass beside its way.
@export var pushed: float
## What the dry blade smears it into, and how much it scratches the glass.
@export var smears: float
@export var scratches: float
## How fast it builds up toward the weather's level (a second), goes by itself,
## and goes with the heating on High.
@export var gathers: float
@export var fades: float
@export var melts: float
