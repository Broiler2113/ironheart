class_name AmbientConfig
extends Resource
## Spec v2.3 4.4 ambient life on the streets round the player (AmbientSim):
## how much of it there is at full density (QualityPreset.ambient_life and
## the biome's traffic scale it), how it moves when all is well, and what
## panic does to it.

@export_group("Counts")
@export var cars: int  ## driving cars (spec v2.3 4.1: 25+ a km of road at full density)
@export var people: int
@export var drivers: int  ## more people, kept back to step out of cars and houses
@export var crowd: int  ## people walk in groups of 1 to this many, who take the same turns
@export var reach: float  ## all of it is this near the player (m)
@export var unseen: float  ## and appears no nearer than this
@export var behind: float  ## or than this behind the player's back
@export_group("Calm")
@export var car_speed: float  ## m/s
@export var car_accel: float
@export var turn_speed: float  ## round a corner
@export var headway: float  ## s behind the car in front
@export var car_lanes: Vector2  ## the inner and the outer lane's middle, as shares of the street's width off its own
@export var walk_speed: float
@export var sidewalk: float  ## people walk this far in from the kerb (m)
@export var turn_chance: float  ## of turning at a crossing
@export var light_green: Vector2  ## s of green for the street that goes on and for the one that ends on it
@export var light_clear: float  ## s of red for both between
@export_group("Panic")
@export var flee_radius: float  ## how far off (m) the monster frightens
@export var mech_radius: float  ## a mech
@export var blast_radius: float  ## and a blast, in times its own radius
@export var flee_speed: float  ## a car's
@export var flee_accel: float
@export var run_speed: float
@export var nerve: float  ## how much faster or slower than that someone may be (share)
@export var crash_chance: float  ## of a racing driver not looking where a leg takes the car: the others brake or go round
@export var ruthless: float  ## share of the fleeing drivers who stop for nobody
@export var dodge: float  ## share of those in such a car's way who leap aside in time; from the others all do
@export var patience: float  ## s a driver sits in a jam before trying the other way, and then before leaving the car
@export var abandon_radius: float  ## drivers this close may leave the car at once
@export var abandon_chance: float
@export var hide_chance: float  ## of running into the nearest house
@export var hide_reach: float  ## m to it at most
@export var stragglers: float  ## how many still come to where there is something to run from, of those who would when all is well
@export var evacuees: float  ## people a second who run out of the houses round the monster
@export var calm_time: float  ## s without a danger in reach until they mind the rules again
@export_group("Look")
@export var walk_rate: float  ## walk cycles a second
@export var run_rate: float
@export var car_models: PackedInt32Array  ## which of prop_car.glb's cars drive about, each as often as it is listed
@export var car_colors: PackedColorArray  ## at most 8
@export var skin_tones: PackedColorArray  ## people's, each as often as it is listed
@export var hair_colors: PackedColorArray
@export var tops: PackedColorArray
@export var trousers: PackedColorArray
