class_name WorldLayout
extends Resource
## The streamed large city (spec v2 12.1, 12.4): map size, zones, streaming
## rings and budgets. Block and street sizes, cell size and archetype
## tuning come from the CityLayout it is used with.

@export var map_half: float  ## the map is 2 x map_half metres square
@export var chunk_size: float  ## metres
@export var edge_margin: float  ## no blocks this close to the boundary
@export var centre_radius: float  ## blocks this close to the middle are the centre, with its towers ...
@export var downtown_radius: float  ## ... and this close downtown
@export var industrial_from: float  ## blocks east of this x are industrial
@export var centre: ZoneDef
@export var downtown: ZoneDef
@export var suburbs: ZoneDef
@export var industrial: ZoneDef
@export var wild: ZoneDef  ## a biome's blocks, with the BiomeDef's buildings, parks and dressing
@export_group("Streaming")
@export var near_radius: float  ## chunks this close get real buildings and physics
@export var far_radius: float  ## ... this close a merged box mesh (HLOD)
@export var prefetch_time: float  ## seconds of travel ahead that also count as near
@export var commit_budget_ms: float  ## main-thread work per frame on loading
@export var max_tasks: int  ## chunk generations running at once
@export var shift_distance: float  ## the origin moves when the mech is this far out
