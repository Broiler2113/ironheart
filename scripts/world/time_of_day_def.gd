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
## How thick the air is that light shows in (volumetric fog, a metre).
@export var air: float
## Lit window brightness (global shader parameter window_light; 2.2 reads as dusk).
@export var window_glow: float
## How bright the street lamps burn (StreetLamps; 0: off).
@export var street_light: float
## The light outlines of the mechs and the kaiju catch (rim_light.gdshaderinc).
@export var rim_color: Color
@export var rim_energy: float
## What is brighter than this blooms (EnvironmentBuilder.set_glow).
@export var glow_from: float
