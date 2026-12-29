class_name CommsConfig
extends Resource
## How much is said on the radio (`data/comms/comms.tres`, spec v2.6 3.3).

const PATH: String = "res://data/comms/comms.tres"

@export var banks: Array[CommsBank] = []
## Per CommsEvent.Tier: seconds of silence before such a line, and seconds it
## waits, once the radio is free and the gap has passed, before it is dropped.
@export var gaps: PackedFloat32Array = []
@export var patience: PackedFloat32Array = []
## Cooldown groups whose critical lines cut into any other: a second later they are of no use.
@export var cut_in: Array[StringName] = []
## Seconds before the same words come again, while there are others.
@export var recency: float
## Idle talk a mission at most, and the seconds of silence that bring it.
@export var flavor_budget: int
@export var flavor_after: float
## Intensity (0..1) above which nobody chats, and above which short variants are used.
@export var no_flavor_above: float
@export var short_above: float
## Settings.chatter -> how long the gaps are and how large the budget is.
@export var chatter_gaps: Vector3
@export var chatter_budget: Vector3
## Seconds a subtitle outlasts the voice, and shows at least.
@export var linger: float
@export var shortest: float
## The objective in each of the fight's phases.
@export var objectives: PackedStringArray = []
