class_name ReactionProfile
extends Resource
## How a line is said (spec v2.6 2.4): what is added to the speaker's knobs at
## full urgency, and what else happens to the voice.

@export var id: StringName
## Added to speed, pitch, mouth, throat.
@export var knobs: Vector4i
@export_group("Speech")
@export var monotone: bool = false
## The pitch sways, and trembles (0 to 1).
@export var wobble: float = 0.0
@export var tremble: float = 0.0
## Length of the vowels and of the pauses.
@export var vowels: float = 1.0
@export var pauses: float = 1.0
## Seconds cut off the end.
@export var cut: float = 0.0
## Distortion and echo (0 to 1).
@export var drive: float = 0.0
@export var echo: float = 0.0
@export_group("Radio")
## Share of the time the signal is gone, and how loud the static is (0 to 1).
@export var dropouts: float = 0.0
@export var crackle: float = 0.0


## What SamSynth does to the voice at this urgency.
func bends(urgency: float, variation: int = 0) -> Dictionary:
	return {"monotone": monotone, "wobble": wobble * urgency, "tremble": tremble * urgency, "vowels": lerpf(1.0, vowels, urgency),
		"pauses": lerpf(1.0, pauses, urgency), "cut": cut * urgency, "drive": drive, "echo": echo, "seed": variation}
