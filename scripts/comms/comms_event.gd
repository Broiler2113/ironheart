class_name CommsEvent
extends Resource
## Something that makes somebody speak (spec v2.6 3.2), and what they can say.

const FILES: String = "res://assets/audio/voice/lines"

enum Tier { FLAVOR, TACTICAL, WARNING, CRITICAL }

@export var id: StringName
@export var tier: Tier = Tier.TACTICAL
## Who speaks (VoiceProfile) and how (ReactionProfile).
@export var character: StringName
@export var reaction: StringName
## 0..1 when all is calm, and at the height of the fight.
@export var urgency_min: float
@export var urgency_max: float
## Events of one group share its silence of `cooldown` s after a line.
@export var cooldown_group: StringName
@export var cooldown: float
@export var lines: Array[CommsLine] = []


## The file tools/sam_render.gd speaks `l` to: only what may not come late,
## and holds nothing to fill in ("" for the others).
func file(l: CommsLine) -> String:
	return "" if tier < Tier.WARNING or l.text.contains("{") else "%s/%s_%d.ogg" % [FILES, id, lines.find(l)]


func who(l: CommsLine) -> StringName:
	return l.character if l.character != &"" else character


func mood(l: CommsLine) -> StringName:
	return l.reaction if l.reaction != &"" else reaction
