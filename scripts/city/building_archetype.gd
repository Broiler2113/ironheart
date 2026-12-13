class_name BuildingArchetype
extends Resource
## One kind of building (data/city/building_archetype_*.tres, spec 9.1).
## See docs/TUNING.md.

enum Kind { TOWER, ELEVATED }
enum Roof { FLAT, WATER_TOWER, ANTENNA }

@export var display_name: String = ""
## TOWER: floors of piers, window panels, slabs and pillars. ELEVATED: a deck
## on a row of pillars (the highway).
@export var kind: Kind
## How often it is picked for a lot.
@export var weight: float
## Footprint in cells per side.
@export var footprint_min: int
@export var footprint_max: int
@export var floors_min: int
@export var floors_max: int
@export var floor_height: float
## Structural columns every N cells (plus the far edges and corners).
@export var column_spacing: int
## Cells a floor reaches out from a grounded column before it falls.
@export var max_span: int
## Floor fraction where upper floors step in by one cell (0 = no setback).
@export var setback_at: float
@export var facade_color: Color
@export var color_jitter: float
@export var glass_color: Color
@export var windows_per_cell: int
## Share of windows lit at night.
@export var lit_chance: float
@export var roof: Roof
## Damage multiplier for its cells ("weakness").
@export var weakness: float
@export var column_hp: float
@export var wall_hp: float
@export var slab_hp: float
