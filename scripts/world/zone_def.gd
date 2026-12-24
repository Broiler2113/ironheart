class_name ZoneDef
extends Resource
## One zone of the large city (spec v2 12.2): what its blocks hold.

@export var id: StringName = &""
@export var archetypes: Array[BuildingArchetype] = []
@export var park_chance: float  ## a block is a park
@export var park_under: float  ## ... and always when it is smaller than this (m2)
@export var fill_chance: float  ## a building stands in its place in the row
@export var gap: Vector2  ## m between neighbours, least and most
@export var setback: Vector2  ## m from the sidewalk to the front
@export var turn: float  ## degrees a building may stand off its street's line
@export var pad: int = -1  ## what fills its blocks' slabs (Ground.Layer; -1: no slabs, the wild)
## Its dressing (spec v2.3 4.1): kerbs, yards, parks, roofs.
@export var scatter: Array[ScatterDef] = []
