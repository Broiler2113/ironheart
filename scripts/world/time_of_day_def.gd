class_name TimeOfDayDef
extends Resource
## Dawn, day, dusk or night (spec v2 12.3): sun, ambient and city lights.

@export var id: StringName
@export var weight: float
## Sun pitch (degrees, negative is above the horizon), colour and energy.
@export var sun_pitch: float
@export var sun_color: Color
@export var sun_energy: float
@export var ambient_energy: float
## Lit window brightness (global shader parameter window_light; 2.2 reads as dusk).
@export var window_glow: float
## How bright the street lamps burn (StreetLamps; 0: off).
@export var street_light: float
