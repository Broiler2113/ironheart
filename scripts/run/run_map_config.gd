class_name RunMapConfig
extends Resource
## The run's node map (spec v2 5.2 to 5.4): its shape, node types and their
## payouts, Elite and Apex monsters, the Repair Depot, the missions and
## bonus objectives, the events (data/run/run_map.tres). See docs/TUNING.md.

const PATH: String = "res://data/run/run_map.tres"

@export_group("Shape")
@export var regions: int
## Rows per region (a range); the Apex Hunt is one more row at the end.
@export var rows: Vector2i
## Lanes across the map, and nodes per row (a range).
@export var lanes: int
@export var width: Vector2i
@export var region_names: PackedStringArray

@export_group("Nodes")
## Weights in RunMap.Type order (Hunt, Elite, Contract, Depot, Market,
## Event); the first row is all Hunts, the last the Apex Hunt.
@export var type_weights: PackedFloat32Array
## Elite Hunts and the non-combat nodes appear from this row on.
@export var elite_row: int
@export var service_row: int
## Mission payout multiplier in RunMap.Type order.
@export var payout_mult: PackedFloat32Array
## Elite: one size class up, tougher, and a chance of a relic on a win.
@export var elite_hp_mult: float
@export var elite_damage_mult: float
@export var elite_relic_chance: float
## Apex: this size class on the map (the monster itself is an ApexDef).
@export var apex_size: int
## Repair Depot: every part regains this share of its max HP.
@export var depot_heal: float

@export_group("Maps")
## Half the side of a mission map (m) for Small, Medium and Large (spec v2:
## 3, 5 and 8 km): a node's region picks the size, an Elite goes
## elite_map_step sizes up, the Apex is always the largest.
@export var map_half: PackedFloat32Array
@export var elite_map_step: int

@export_group("Missions")
## The Hunt first, then the contracts.
@export var missions: Array[MissionDef]
## A met bonus objective pays bonus_pay, growing by bonus_depth per depth.
@export var bonus_pay: float
@export var bonus_depth: float
## Clean kill: parts severed; Swift kill: seconds.
@export var sever_count: int
@export var fast_time: float

@export_group("Events")
@export var events: Array[EventDef]

static var _cfg: RunMapConfig = null


static func get_config() -> RunMapConfig:
	if _cfg == null:
		_cfg = load(PATH) as RunMapConfig
	return _cfg


## Half the side (m) of the map a node's mission is fought on.
func map_half_for(node: RunMap.MapNode) -> float:
	var size: int = node.region + (elite_map_step if node.type == RunMap.Type.ELITE else 0)
	if node.type == RunMap.Type.APEX:
		size = map_half.size() - 1
	return map_half[clampi(size, 0, map_half.size() - 1)]


func mission(id: StringName) -> MissionDef:
	for m: MissionDef in missions:
		if m.id == id:
			return m
	return null


func event(id: StringName) -> EventDef:
	for e: EventDef in events:
		if e.id == id:
			return e
	return null
