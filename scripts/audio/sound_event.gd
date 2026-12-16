class_name SoundEvent
extends Resource
## One named sound (spec 10.3). `stream` is the asset slot: drop a real
## AudioStream in and it plays instead of the procedural recipe in `layers`
## (SoundSynth documents the layer keys).

@export var id: StringName = &""
@export var stream: AudioStream = null
@export var variants: Array[AudioStream] = []  ## optional multi-variant pool wrapped in AudioStreamRandomizer
@export var bus: StringName = &""
@export var volume_db: float = 0.0
@export var pitch_jitter: float = 0.0  ## random pitch spread, fraction of 1
@export var min_interval: float = 0.0  ## seconds before it may play again
@export var max_voices: int = 0  ## 0 = unlimited up to bus/global cap
@export var loop: bool = false
@export var loop_len: float = 0.0  ## musical loops: exact length, tails wrap to the start
@export_group("3D")
@export var unit_size: float = 0.0  ## distance (m) at which it plays at full volume
@export var max_distance: float = 0.0  ## 0 = no limit
@export_group("Size")
## play(id, size): size / size_ref scales the volume linearly and the pitch
## by (size_ref / size) ^ size_pitch, so bigger debris is louder and lower.
@export var size_ref: float = 0.0
@export var size_pitch: float = 0.0
@export var min_size: float = 0.0  ## smaller sizes stay silent (chip damage)
@export_group("Recipe")
@export var layers: Array[Dictionary] = []
