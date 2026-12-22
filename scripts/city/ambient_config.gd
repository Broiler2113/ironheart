class_name AmbientConfig
extends Resource
## Spec v2.3 4.4 ambient life on the fight core's streets (AmbientSim):
## counts at full density (QualityPreset.ambient_life and the governor scale
## them), speeds, lanes and when traffic and people react to the monster.

@export_group("Counts")
@export var cars: int  ## driving cars (spec: 25+ vehicles a km of road with the parked ones)
@export var people: int
@export_group("Movement")
@export var car_speed: float  ## m/s
@export var walk_speed: float
@export var run_speed: float
@export var car_lane: float  ## a car's offset right of the street's centre line (m)
@export var sidewalk: float  ## people's offset either side of the centre line (m)
@export var turn_chance: float  ## of turning at a crossing, when not fleeing
@export var walk_rate: float  ## walk cycles a second
@export var run_rate: float
@export_group("Reaction")
@export var abandon_radius: float  ## cars this close to the monster stop for good
@export var flee_radius: float  ## cars and people this close flee it along the streets
@export_group("Look")
@export var car_colors: PackedColorArray
