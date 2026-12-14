class_name EventDef
extends Resource
## An Event node (spec v2 5.2): a short text and choices with risk and
## reward. See docs/TUNING.md.

@export var id: StringName
@export var title: String
@export_multiline var text: String
@export var weight: float
@export var choices: Array[EventChoice]
