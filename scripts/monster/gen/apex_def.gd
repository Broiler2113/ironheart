class_name ApexDef
extends Resource
## A hand-authored apex monster (spec v2 11.5): the Apex Hunt's boss. Its
## body plan, part types, abilities and traits are fixed, it fights in four
## phases, and each phase change sets off a set piece (ApexDirector) with a
## comms line. data/monster/apex/<id>.tres; see docs/TUNING.md.

const DIR: String = "res://data/monster/apex/"

@export var id: StringName
@export var display_name: String
## Shown after the name in the briefing ("the Last Tyrant").
@export var title: String
## BodyPlan id, size class index, standing height in m (0: the size
## class roll), hue.
@export var plan: StringName
@export var size: int
@export var height: float
@export var skin_hue: float
## Part slot -> PartVariant id (a slot left out is rolled).
@export var parts: Dictionary[StringName, StringName]
@export var abilities: Array[StringName]
@export var traits: Array[StringName]
## Overall health below which phases 2, 3 and 4 start.
@export var phase_thresholds: PackedFloat32Array
## Part HP and attack damage multipliers.
@export var hp_mult: float
@export var damage_mult: float
## Set piece and comms line at each phase change (phase 2, 3, 4):
## quake, firestorm, barrage or emp (ApexDirector).
@export var set_pieces: Array[StringName]
@export var phase_lines: PackedStringArray
## Control's line when the fight starts.
@export var intro_line: String

@export_group("Set pieces")
## quake: the buildings (up to quake_buildings) within quake_range of the
## monster lose their ground floors.
@export var quake_range: float
@export var quake_buildings: int
## firestorm: fires on a ring this far around the mech.
@export var fire_ring: float
@export var fires: int
## barrage: rocks land this far from the mech (min, max) after smoke
## marks the spots for rock_warning seconds.
@export var rocks: int
@export var rock_range: Vector2
@export var rock_warning: float
@export var rock_damage: float
@export var rock_radius: float
## emp: seconds of signal lost.
@export var emp_time: float


static func get_def(p_id: StringName) -> ApexDef:
	return load(DIR + String(p_id) + ".tres") as ApexDef


static func all() -> Array[ApexDef]:
	if _all.is_empty():
		var files: PackedStringArray = ResourceLoader.list_directory(DIR)
		files.sort()
		for f: String in files:
			if f.ends_with(".tres"):
				_all.append(load(DIR + f) as ApexDef)
	return _all


## The apex an Apex Hunt node meets, by its seed.
static func pick(p_seed: int) -> ApexDef:
	return all()[posmod(p_seed, all().size())]


static var _all: Array[ApexDef] = []
