class_name CommsScript
extends Resource
## Comms chatter (spec 10.3): subtitle lines per event key, one picked at
## random, and the objective text per phase. Placeholder text, written so
## recorded VO can hang off the same keys later.

## Event key -> PackedStringArray of lines ("SPEAKER: text").
@export var lines: Dictionary = {}
## Objective per phase (index 0 = phase 1).
@export var objectives: PackedStringArray = []
## Seconds a line stays on screen, and before the same key speaks again.
@export var line_time: float
@export var cooldown: float
