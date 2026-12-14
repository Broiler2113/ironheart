extends Node
## Weather, season and time of day (spec v2 section 12.3). States,
## transitions, forecasts and their gameplay modifiers come with v2 M13;
## until then every mission is clear, in summer, by day.

var weather: StringName = &"clear"
var season: StringName = &"summer"
var time_of_day: StringName = &"day"
