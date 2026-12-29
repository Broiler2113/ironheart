class_name WeatherDef
extends Resource
## One weather state (spec v2 12.3): its look and its gameplay modifiers.
## WeatherManager blends two of them during a mid-mission change. Values
## are in data/weather/weather_table.tres; defaults are neutral.

@export var id: StringName
@export var display_name: String
## Exponential fog density (visibility is about 3 / density metres) and
## its colour.
@export var fog_density: float
@export var fog_color: Color
## Sun and sky light multiplier (overcast and storms dim the day).
@export var light_mult: float
## Missile lock and sensor range (m).
@export var lock_range: float
## Damage multipliers by type, for the mech and the monster alike.
@export var shock_mult: float
@export var fire_mult: float
## Fire spread rate multiplier.
@export var fire_spread_mult: float
## Mech heat dissipation multiplier.
@export var heat_dissipation_mult: float
## Speed lost by a light mech (a medium one loses half, a heavy none).
@export var snow_slow: float
## Ground moisture (0..1) for fires lit while it holds, and wind (m/s).
@export var moisture: float
@export var wind: float
## Projectile push per m/s of wind (m/s² per m/s).
@export var projectile_drift: float
## Rain on the hull and storm level (0..1) for the audio ambience.
@export var rain: float
@export var storm: float
## Mean seconds between lightning strikes (0 = none).
@export var lightning_interval: float
## Particles around the mech (an EffectLibrary continuous effect, or empty)
## and their share of the effect's amount.
@export var particles: StringName
@export var particle_amount: float
## Windshield films the weather drives: water and frost levels (0..1) and
## sand or ash scouring the glass (dust per second); snow that settles on it
## (per second) and the breath that fogs its inside (0..1).
@export var glass_wet: float
@export var glass_frost: float
@export var glass_dust: float
@export var glass_snow: float
@export var glass_fog: float
