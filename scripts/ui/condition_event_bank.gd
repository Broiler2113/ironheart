class_name ConditionEventBank
extends Resource
## Collection of ConditionEvent definitions (data/ui/condition_events.tres).

const PATH: String = "res://data/ui/condition_events.tres"
static var _cache: ConditionEventBank = null

@export var events: Array[ConditionEvent] = []


static func get_bank() -> ConditionEventBank:
	if _cache == null:
		_cache = load(PATH) as ConditionEventBank
	return _cache


func get_event(event_id: StringName) -> ConditionEvent:
	for e: ConditionEvent in events:
		if e and e.id == event_id:
			return e
	return null
