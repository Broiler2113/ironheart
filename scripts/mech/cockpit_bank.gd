class_name CockpitBank
extends Resource
## Registry of all purchasable CockpitDef layouts (data/mech/cockpit_bank.tres).

const PATH: String = "res://data/mech/cockpit_bank.tres"
const DEFAULT_ID: StringName = &"wide_visor"

static var _cache: CockpitBank = null

@export var cockpits: Array[CockpitDef] = []


static func get_bank() -> CockpitBank:
	if _cache == null:
		_cache = load(PATH) as CockpitBank
	return _cache


func get_def(cockpit_id: StringName) -> CockpitDef:
	for c: CockpitDef in cockpits:
		if c and c.id == cockpit_id:
			return c
	return cockpits[0] if not cockpits.is_empty() else null


func all_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for c: CockpitDef in cockpits:
		if c:
			out.append(c.id)
	return out
