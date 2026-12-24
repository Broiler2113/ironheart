class_name HorizonDef
extends Resource
## Cosmetic tuning for the far horizon wrapped around a mission map
## (HorizonWorld). The rings sit past the map's edge so the player never
## sees a square end to the city; see docs/TUNING.md.

@export var ground_margin: float = 1500.0

@export_group("City skyline")
## Buildings round a Small map (1.5 km from middle to edge); more round a larger one.
@export var skyline_count: int = 190
## Distances past the map's edge (m).
@export var skyline_radius: Vector2 = Vector2(120.0, 540.0)
@export var skyline_height: Vector2 = Vector2(45.0, 210.0)
@export var skyline_width: Vector2 = Vector2(38.0, 95.0)

