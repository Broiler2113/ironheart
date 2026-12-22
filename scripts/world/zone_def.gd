class_name ZoneDef
extends Resource
## One zone of the large city (spec v2 12.2): what its blocks hold.

@export var id: StringName = &""
@export var archetypes: Array[BuildingArchetype] = []
@export var park_chance: float  ## a block is a park
@export var two_lot_chance: float  ## a block splits in two lots
@export var four_lot_chance: float  ## ... in four
@export var fill_chance: float  ## a lot gets a building
@export var pad_color: Color  ## the block's paving in the chunk mesh
## Its dressing (spec v2.3 4.1): kerbs, yards, parks, roofs.
@export var scatter: Array[ScatterDef] = []
