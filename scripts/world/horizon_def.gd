class_name HorizonDef
extends Resource
## Cosmetic tuning for the far horizon wrapped around the 1.28 km fight
## arena (HorizonWorld). The rings sit past the playable city so the player
## never sees a square map edge; see docs/TUNING.md.

@export var ground_extent: float = 4200.0
@export var bounds_radius: float = 1700.0

@export_group("City skyline")
@export var skyline_count: int = 190
## Distances beyond the playable half extent (m).
@export var skyline_radius: Vector2 = Vector2(120.0, 540.0)
@export var skyline_height: Vector2 = Vector2(45.0, 210.0)
@export var skyline_width: Vector2 = Vector2(38.0, 95.0)

@export_group("Mountain skirt")
@export var mountain_count: int = 150
## Distances beyond the playable half extent (m).
@export var mountain_radius: Vector2 = Vector2(660.0, 1460.0)
@export var mountain_height: Vector2 = Vector2(130.0, 460.0)
@export var mountain_width: Vector2 = Vector2(180.0, 520.0)
