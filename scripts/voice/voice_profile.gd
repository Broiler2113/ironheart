class_name VoiceProfile
extends Resource
## Who speaks (spec v2.6 2.3): SAM's four knobs and where the voice comes from.

@export var id: StringName
## Before the subtitle, "" = the name comes with the line (a rival, a wingman).
@export var tag: String
## Speed, pitch, mouth, throat (1 to 255).
@export var knobs: Vector4i
## Over the radio (its filter, clicks and static), or from a speaker in the room.
@export var radio: bool = true
