class_name CityLayout
extends Resource
## The district (data/city/city_layout.tres, spec 9): seed, block grid,
## which archetypes go where, and the collapse and debris tuning. See
## docs/TUNING.md.

@export_group("Layout")
@export var layout_seed: int
## A new layout every fight instead of `layout_seed`.
@export var randomise: bool
## Arena half extent (m); the edge walls stand just inside it.
@export var half_size: float
## Width of one building cell (m); floor height comes from the archetype.
@export var cell_size: float
@export var block_size: float
@export var street_width: float
@export var buildings_min: int
@export var buildings_max: int
@export var park_chance: float
## Chance a block is split into two lots.
@export var two_lot_chance: float
## Gap between a building and its lot edge (m).
@export var lot_margin: float
@export var archetypes: Array[BuildingArchetype]
## The tallest building, placed on the block nearest landmark_pos (x, z).
@export var landmark: BuildingArchetype
@export var landmark_pos: Vector2
## Elevated highway along x = highway_x from z = highway_z.x to highway_z.y.
@export var highway: BuildingArchetype
@export var highway_x: float
@export var highway_z: Vector2
## x/z rectangles kept free of blocks (boulevard, monster plaza).
@export var clear_zones: Array[Rect2]

@export_group("Collapse")
## Frame budget for structural-integrity passes (ms).
@export var integrity_budget_ms: float
## Frames between collision rebuilds of a damaged building.
@export var collision_interval: int
## Floors per falling section.
@export var section_floors: int
## Seconds between one section starting to fall and the next one up.
@export var section_stagger: float
## Fall acceleration of a section (m/s², slower than free fall).
@export var collapse_gravity: float
## Share of the collapsed volume left as rubble.
@export var rubble_fill: float
## Rubble height limit as a share of the footprint's short side (slope).
@export var rubble_max_ratio: float
## Damage a landing section deals per cell around its footprint.
@export var collapse_damage_per_cell: float
## A building counts as destroyed when this share of its cells is left.
@export var destroyed_ratio: float
## Poise (stagger) a landing section deals per cell.
@export var collapse_poise_per_cell: float

## Pre-baked shard sets for debris (tools/gen_fracture.gd).
@export var fracture: FracturePatterns
## Damage stages (spec v2 13.1): a cell under this share of its HP shows
## cracked, under the next exposed rebar.
@export var stage_cracked_below: float
@export var stage_rebar_below: float

@export_group("Debris")
## Chance a cell destroyed by a hit throws a debris body.
@export var debris_per_cell: float
## Chunks thrown per falling section (at most).
@export var debris_per_section: int
## Seconds a small chunk lives, and extra seconds per metre of size.
@export var debris_life: float
@export var debris_life_per_m: float
## Chunks at least this big (m) and this fast (m/s) hurt what they hit.
@export var debris_damage_size: float
@export var debris_damage_speed: float
## Damage per metre of size per 10 m/s.
@export var debris_damage: float

@export_group("Props and hazards")
## One PropStats per PropStats.Kind used (cars, lamps, trees, station parts).
@export var props: Array[PropStats]
@export var cars: int
@export var trees_min: int
@export var trees_max: int
## The gas station and substation take the blocks nearest these (x, z).
@export var gas_station_pos: Vector2
@export var substation_pos: Vector2
## Fires burning at once (the oldest goes out) and their damage per second.
@export var max_fires: int
@export var fire_dps: float
## A destroyed building's rubble catches fire with this chance.
@export var collapse_fire_chance: float
@export var collapse_fire_time: float
@export var collapse_fire_radius: float
## Chance a ground-floor cell shot out breaks a gas line (a small fire).
@export var gas_line_chance: float
@export var gas_line_fire_time: float
## Phase 2 (spec 8.6): the arena starts burning, this many fires at the
## foot of random standing buildings.
@export var phase_fires: int
@export var phase_fire_time: float
@export var phase_fire_radius: float
