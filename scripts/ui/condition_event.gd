class_name ConditionEvent
extends Resource
## Non-numeric enemy condition event cue (spec v2.1 1.5).
## Players read enemy state from world visuals, audio and these banner cues
## instead of health bars or percentages.

@export var id: StringName = &""
@export var banner_text: String = ""
@export var secondary_label: String = ""
@export var color: Color = Color.WHITE
@export var audio_cue: StringName = &""
@export var priority: int = 0
@export var cooldown: float = 0.0
@export var duration: float = 0.0
