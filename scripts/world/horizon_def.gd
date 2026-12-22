class_name HorizonDef
extends Resource
## Cosmetic tuning for the far horizon wrapped around a mission map
## (HorizonWorld). The rings sit past the map's edge so the player never
## sees a square end to the city; see docs/TUNING.md.

@export var ground_margin: float = 1500.0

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
