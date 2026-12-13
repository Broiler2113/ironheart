class_name FlowStats
extends Resource
## Fight flow timing (FightFlow): the intro and the end screens.

## Intro length in seconds; the monster walks in from intro_monster_from to
## the arena's monster start.
@export var intro_time: float
@export var intro_monster_from: Vector3
## Seconds of the intro the HUD takes to boot.
@export var boot_time: float
## Comms keys (comms_script.tres) spoken during the intro -> seconds in.
@export var intro_cues: Dictionary = {}
## Unscaled seconds from the win / loss to its end screen.
@export var victory_delay: float
@export var defeat_delay: float
