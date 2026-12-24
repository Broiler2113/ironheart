class_name ZoneDef
extends Resource
## One zone of the large city (spec v2 12.2): what its blocks hold.

@export var id: StringName = &""
@export var archetypes: Array[BuildingArchetype] = []
@export var park_chance: float  ## a block is a park
@export var two_lot_chance: float  ## a block splits in two lots
@export var four_lot_chance: float  ## ... in four
@export var fill_chance: float  ## a lot gets a building
@export var pad: int = -1  ## what fills its blocks' slabs (Ground.Layer; -1: no slabs, the wild)
## Its dressing (spec v2.3 4.1): kerbs, yards, parks, roofs.
@export var scatter: Array[ScatterDef] = []
