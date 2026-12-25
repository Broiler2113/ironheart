class_name CityLayout
extends Resource
## The district (data/city/city_layout.tres, spec 9): seed, streets and
## blocks, its special buildings, and the collapse and debris tuning. What
## stands on the blocks is their zone's (ZoneDef). See docs/TUNING.md.

@export_group("Layout")
## The city of scenarios and captures; in the game every fight has its own (Arena.city_seed).
@export var layout_seed: int
## Arena half extent (m); the edge walls stand just inside it.
@export var half_size: float
## Width of one building cell (m); floor height comes from the archetype.
@export var cell_size: float
## StreetPlan cuts the land until a piece is block_size to block_size x
## block_vary metres long; no side of a block comes out under block_min.
@export var block_size: float
@export var block_vary: float
@export var block_min: float
## Street widths (m): between small pieces of land, between big ones and the avenues.
@export var street_width: Vector2
## How far off square streets run (degrees, a standard deviation).
@export var street_tilt: float
## The sidewalk: lots start this far in from the kerb (m).
@export var lot_margin: float
## Metres of paved street to a street lamp, on its two sides in turn.
@export var lamp_spacing: float
## The tallest building, placed on the block nearest landmark_pos (x, z).
@export var landmark: BuildingArchetype
@export var landmark_pos: Vector2
## Elevated highway along x = highway_x (a street runs under it) from
## z = highway_z.x to highway_z.y.
@export var highway: BuildingArchetype
@export var highway_x: float
@export var highway_z: Vector2
## x/z rectangles kept free of buildings (boulevard, monster plaza), as wide
## on either side of x = 0.
@export var clear_zones: Array[Rect2]

@export_group("Collapse")
## Frame budget for structural-integrity passes (ms).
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
## Metres round a blast where cells go to pieces; what it breaks further out
## tears loose in whole sections.
@export var blast_core: float
## Chunks thrown per falling section (at most).
@export var debris_per_section: int
## Longest a small chunk stays a rigid body (s), and extra seconds per metre
## of size; then (or at rest) it is baked onto the map for good.
@export var debris_life: float
@export var debris_life_per_m: float
## Chunks at least this big (m) and this fast (m/s) hurt what they hit.
@export var debris_damage_size: float
@export var debris_damage_speed: float
## Damage per metre of size per 10 m/s.
@export var debris_damage: float
## Most one chunk deals (a monster's tail can bat chunks at 80 m/s).
@export var debris_damage_max: float
## Seconds until another chunk or falling section can hurt the same mech.
@export var debris_damage_every: float

@export_group("Props and hazards")
## One PropStats per PropStats.Kind used (cars, lamps, trees, station parts).
@export var props: Array[PropStats]
@export var ambient: AmbientConfig  ## traffic and crowds on the core's streets (spec v2.3 4.4)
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

@export_group("World sims")
## Fire spread (FireGrid, spec v2 13.6): cell size (m), seconds per step.
@export var fire_cell: float
@export var fire_tick: float
## Ignition chance per second of a dry, fuelled neighbour in still air.
@export var fire_spread_rate: float
## Fuel burnt per second (a full cell burns for 1 / this).
@export var fire_burn_rate: float
## Spread multiplier per m/s of wind along the spread direction.
@export var fire_wind_factor: float
## Ember chance per second per m/s of wind, and their reach in cells.
@export var fire_ember_chance: float
@export var fire_ember_range: int
## Fuel by ground: building footprints, parks, everything else.
@export var fuel_building: float
@export var fuel_park: float
@export var fuel_ground: float
## Smoke (SmokeGrid, spec v2 13.7): cell size (m), share left after a second.
@export var smoke_cell: float
@export var smoke_keep: float
## Smoke added per step by each burning cell, by a landing section, by a blast.
@export var smoke_per_fire: float
@export var smoke_per_collapse: float
@export var smoke_per_blast: float
## Lock time grows by this per density-metre of smoke between the mech and
## the monster; past smoke_lock_block no lock holds.
@export var smoke_lock_mult: float
@export var smoke_lock_block: float
## Utilities (UtilityGraph, spec v2 13.5): a district (block) hangs off its
## nearest substation within this range, else straight off the grid.
@export var substation_range: float
## A gas node going off reaches the nodes this many hops along its mains,
## after this delay each.
@export var gas_chain_hops: int
@export var gas_chain_delay: float
@export_group("Structure (spec v2.3 6.1-6.2)")
## Seconds between a building's structural passes while columns fail or buckle.
@export var stress_step_time: float
## Columns that may fail in one pass (each after the next solve).
@export var stress_failures_per_pass: int
## Cells a structural solve covers in one integrity job (whole floors; a
## taller building's solve runs over several jobs).
@export var stress_cells_per_job: int
## Share of its strength a column keeps as its HP runs out (strength goes
## from this at 0 HP to 1 at full HP).
@export var damaged_strength: float
## Floors whose columns a fire under the building heats.
@export var fire_floors: int
## A toppling section's angular acceleration (rad/s^2, times 0.25 + sin of its lean) and the lean where it lets go.
@export var topple_accel: float
@export var topple_angle: float
## Share of reinforced cells whose chunk hangs from rebar, and how long it hangs.
@export var rebar_chance: float
@export var rebar_hold_min: float
@export var rebar_hold_max: float
## Glass cascades: panels within this many cells of a broken one burst, this many seconds per cell of distance later.
@export var cascade_reach: int
@export var cascade_step: float
@export_group("Set pieces (spec v2.3 6.5)")
## m a bridge or elevated highway span sinks before it drops.
@export var span_sag: float
## m/s a hero shatter's shards fly apart.
@export var hero_spread: float


## The layout of city `sd`: in half of them the landmark, the highway, the gas
## station and the substation stand on the other side of the middle avenue.
func for_seed(sd: int) -> CityLayout:
	if sd & 2 == 0:
		return self
	var l := duplicate() as CityLayout
	for f: StringName in [&"landmark_pos", &"gas_station_pos", &"substation_pos"]:
		l.set(f, (get(f) as Vector2) * Vector2(-1.0, 1.0))
	l.highway_x = -highway_x
	return l
