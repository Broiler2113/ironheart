class_name SeasonDef
extends Resource
## A season (spec v2 12.3): which weathers it brings and how it changes the
## city's foliage, snow cover and fires.

@export var id: StringName
@export var weight: float
## Weather id -> roll weight; weathers not listed never happen in it.
@export var weathers: Dictionary[StringName, float]
## Added to the weather's ground moisture.
@export var moisture_add: float
@export var fire_spread_mult: float
## Tree and grass colour.
@export var foliage: Color
## How white the streets and grounds are (0..1).
@export var snow_cover: float
