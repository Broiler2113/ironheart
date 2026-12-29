class_name CommsLine
extends Resource
## One thing somebody can say on an event (spec v2.6 3.2).

## The words. {monster}, {part}, {distance}... are filled from the event's facts;
## a line whose facts are missing is not said.
@export_multiline var text: String
## Said instead when things are hectic.
@export var short: String
## Sounds for SAM where the reader gets the words wrong (SamSynth's ARPAbet).
@export var phonetic: String
## Who says it and how, where that differs from the event's.
@export var character: StringName
@export var reaction: StringName
## Fact -> the values it may have ("storm,rain"); all must hold.
@export var conditions: Dictionary[StringName, String] = {}
@export var weight: float = 1.0
@export var once_per_mission: bool = false
