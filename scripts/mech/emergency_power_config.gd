class_name EmergencyPowerConfig
extends Resource
## Tunables for Emergency Power reserve countdown (spec v2.1 1.8).

const PATH: String = "res://data/mech/emergency_power_config.tres"

static var _cache: EmergencyPowerConfig = null

## Reactor HP fraction below which emergency reserve triggers (default 0.30).
@export var reactor_threshold: float = 0.30
## Emergency battery reserve (seconds) on reactor damage (default 300 s = 5:00).
@export var reactor_reserve_sec: float = 300.0
## Overdrive reserve duration (seconds, default 8.0 s matching v2 7.5).
@export var overdrive_reserve_sec: float = 8.0
## Power output multiplier while running on reactor emergency reserve.
@export var reduced_output_mult: float = 0.65
## Full shutdown duration (seconds) when emergency reserve reaches 0.
@export var shutdown_duration: float = 5.0


static func get_config() -> EmergencyPowerConfig:
	if _cache == null:
		_cache = load(PATH) as EmergencyPowerConfig
		if _cache == null:
			_cache = EmergencyPowerConfig.new()
	return _cache
