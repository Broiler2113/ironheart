class_name BiomeDef
extends Resource
## One biome (spec v2 12.2): data/world/biomes/<id>.tres. The arena city is
## built from the district layout with this biome's overrides, then
## BiomeGen places its features (peaks, avalanche slabs, ice, vents and
## lava, mud, pipelines, the dam) and BiomeWorld runs their mechanics.
## A feature whose count is 0 is absent. See docs/TUNING.md.

const DIR: String = "res://data/world/biomes/"

@export var id: StringName
@export var display_name: String
@export_multiline var description: String

@export_group("Run map")
## Run map regions (0-based) whose nodes can roll this biome, and its weight there.
@export var regions: PackedInt32Array
@export var weight: float

@export_group("Layout")
## CityLayout fields set over the district's (numbers, colours, null to drop
## the landmark or the highway).
@export var layout: Dictionary[StringName, Variant]
## What its blocks hold, over WorldLayout.wild (no archetypes: the city's
## zones): its buildings, the chance a block is left to nature and the
## chance a building stands in its place in the row, its dressing (spec
## v2.3 4.1).
@export var archetypes: Array[BuildingArchetype]
@export var park_chance: float
@export var fill_chance: float
@export var density: Array[ScatterDef]
## Share of the city's cars and people (AmbientConfig) on its roads.
@export var traffic: float
## Extra fog density (dense forest, swamp haze).
@export var fog_add: float

@export_group("Weather")
## Season weights instead of the table's (empty: the table's).
@export var seasons: Dictionary[StringName, float]
## Weather weights set over the season's (sandstorm and ash fall only
## come this way; a missing weather keeps the season's weight).
@export var weathers: Dictionary[StringName, float]
## Added to the weather's ground moisture (fire spread).
@export var moisture_add: float

@export_group("Monsters")
## Trait weight multipliers for this biome's monsters (swamp ambushers).
@export var trait_weights: Dictionary[StringName, float]
## Grime on the monsters' hide (rgb colour, alpha amount; MasterOrganic
## dirt layer) and extra wetness (0..1) in this biome.
@export var organic_dirt: Color
@export var organic_wetness: float

@export_group("Triggers")
## Impact force of a monster footstep at full stride (times its body scale)
## on ice and snow slabs; blasts count their damage.
@export var step_force: float

@export_group("Peaks and avalanches")
## Blocks raised into rock peaks, their height range (m) and the share of
## the block their top keeps.
@export var peaks: int
@export var peak_height: Vector2
@export var peak_top: float
## Snow slabs on each peak's slopes; a blast within avalanche_reach of one
## dealing at least avalanche_force (or a footstep that strong) sets it off.
@export var slabs: int
@export var slab_size: Vector3
@export var avalanche_reach: float
@export var avalanche_force: float
## Chunks a released slab breaks into and their speed down the slope (m/s).
@export var avalanche_chunks: int
@export var avalanche_speed: float

@export_group("Ice")
## Blocks turned into frozen lakes (open ponds where ice_hp is 0, a city's one
## on its plaza), the cell size of their ice (m), each cell's HP; impacts under
## ice_force do nothing.
@export var lakes: int
@export var ice_cell: float
@export var ice_hp: float
@export var ice_force: float
## Movement in the water of broken ice.
@export var water_move_mult: float

@export_group("Volcanic")
## Blocks holding a vent; seconds between eruptions, the warning before one.
@export var vents: int
@export var eruption_interval: Vector2
@export var eruption_warning: float
@export var eruption_radius: float
@export var eruption_damage: float
## Rocks thrown per eruption.
@export var eruption_rocks: int
## Lava pool around a vent: start radius, growth per eruption, cap, damage per second.
@export var lava_radius: float
@export var lava_grow: float
@export var lava_max: float
@export var lava_dps: float

@export_group("Mud")
## Mud patches anywhere on the map, their radius range and movement in them.
@export var mud: int
@export var mud_radius: Vector2
@export var mud_move_mult: float

@export_group("Pipelines")
## Oil pipelines along the streets: gas nodes this far apart that chain
## their blasts (UtilityGraph).
@export var pipelines: int
@export var pipe_spacing: float

@export_group("Dam")
## A dam across the north end; losing this share of its cells breaches it.
@export var dam: BuildingArchetype
@export var dam_breach: float
## The flood: full depth (m), seconds to reach it, damage per second while
## it rises (the surge; armor takes its share) and movement at full depth.
@export var flood_depth: float
@export var flood_rise: float
@export var flood_dps: float
@export var flood_move_mult: float


static func get_def(p_id: StringName) -> BiomeDef:
	return load(DIR + String(p_id) + ".tres") as BiomeDef


## Every biome, city first, then by id.
static func all() -> Array[BiomeDef]:
	if _all.is_empty():
		var files: PackedStringArray = ResourceLoader.list_directory(DIR)
		files.sort()
		_all.append(get_def(&"city"))
		for f: String in files:
			if f.ends_with(".tres") and f != "city.tres":
				_all.append(load(DIR + f) as BiomeDef)
	return _all


static var _all: Array[BiomeDef] = []
