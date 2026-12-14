extends Node
## Weather, season and time of day (spec v2 section 12.3). States,
## transitions, forecasts and their gameplay modifiers come with v2 M13;
## until then every mission is clear, in summer, by day.

var weather: StringName = &"clear"
var season: StringName = &"summer"
var time_of_day: StringName = &"day"
## Wind (m/s on the map's x/z) and ground moisture (0..1): fire spread and
## smoke drift read them.
var wind := Vector2(3.0, 1.0)
var moisture: float = 0.1
## Rain drumming on the hull and how stormy it is (both 0..1; thunder rolls
## at storm > 0). AudioManager's ambience follows them; M13's weather
## states set them.
var rain: float = 0.0
var storm: float = 0.0
