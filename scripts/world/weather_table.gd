class_name WeatherTable
extends Resource
## Every weather, season and time of day, and how a mission's weather is
## rolled and changes (spec v2 12.3). WeatherManager loads it.

@export var weathers: Array[WeatherDef]
@export var seasons: Array[SeasonDef]
@export var times: Array[TimeOfDayDef]
## Chance that the weather changes during a mission, and when (mission
## seconds, x to y).
@export var change_chance: float
@export var change_window: Vector2
## Comms warning before a change (s), and how long the blend takes (s).
@export var warning_time: float
@export var transition_time: float
## Lightning: share of strikes that hit the mech (the rest hit the tallest
## building within lightning_radius m of it), and the strike's damage.
@export var lightning_mech_chance: float
@export var lightning_radius: float
@export var lightning_damage: float
## City lights die as the fight goes on: this share of lit windows is dark
## after lights_out_time s.
@export var lights_out_share: float
@export var lights_out_time: float
