class_name MaterialDef
extends Resource
## What a structure is made of (spec v2.3 6.1): load capacity, how it
## breaks, what it sheds and how fire treats it.
## data/city/materials/<id>.tres; see docs/TUNING.md.

enum Burn { NONE, BURNS, WEAKENS, EXPLODES }

@export var id: StringName = &""
## kg per cubic metre of a cell's bulk (a cell is mostly air: the fill below).
@export var density: float
## Share of a cell's box that is material.
@export var fill: float
## Capacity over the intact design load of a column.
@export var safety_factor: float
## Overload a column takes while it buckles before it fails (0 = brittle).
@export var ductility: float
## Spec v2.8 5.1: floors of its own kind that each falling floor breaks.
@export var crush: float = 1.0
## Seconds an overloaded ductile column buckles before it fails.
@export var buckle_time: float
## Spec v2.8 5.1: a low building of it shears over sideways as a frame; without
## it the wall that was hit topples outwards and stubs of the others stay.
@export var racks: bool
## Joules of impact per point of damage to a cell.
@export var energy_per_hp: float
## Energy per cubic metre that breaks a piece into its next level.
@export var fracture_energy: float
## Chunks hang from exposed rebar before they snap.
@export var rebar: bool
## Glass: a breaking panel bursts its neighbours in a cascade.
@export var cascade: bool
## Effect a breaking cell emits and its size; the dust it raises.
@export var break_effect: StringName = &""
@export var break_scale: float
@export var dust_amount: float
@export var dust_color: Color
## Sound a breaking cell makes.
@export var break_sound: StringName = &""
## Of what is built of it: coming down, and each part of it that lands.
@export var fall_sound: StringName = &""
@export var land_sound: StringName = &""
@export var fire: Burn
## Strength lost per second in a burning cell (WEAKENS), up to fire_loss_max.
@export var fire_weaken_rate: float
@export var fire_loss_max: float

const DIR: String = "res://data/city/materials/"

static var _cache: Dictionary = {}


static func get_def(p_id: StringName) -> MaterialDef:
	if not _cache.has(p_id):
		_cache[p_id] = load(DIR + String(p_id) + ".tres") as MaterialDef
	return _cache[p_id] as MaterialDef
