class_name JumpJets
extends RefCounted
## Jump jets (spec v2 7.1): while held and fuelled, thrust drives the climb
## toward climb_speed, easing off over the last EASE_HEIGHT metres below
## max_height above the takeoff point (a hover there). Fuel (0..1) lasts
## burn_time seconds of thrust and refills on the ground only.

const EASE_HEIGHT: float = 10.0

var fuel: float = 1.0
var climb_speed: float = 0.0
var accel: float = 0.0
var max_height: float = 0.0
var burn_time: float = 0.0
var refill_time: float = 0.0
var active: bool = false


func configure(stats: MechStats) -> void:
	climb_speed = stats.jet_climb_speed
	accel = stats.jet_accel
	max_height = stats.jet_max_height
	burn_time = stats.jet_burn_time
	refill_time = stats.jet_refill_time


## One step: burns fuel while held (returns true while thrusting), refills
## while on the ground and not thrusting.
func update(delta: float, held: bool, on_floor: bool) -> bool:
	active = held and fuel > 0.0
	if active:
		fuel = maxf(fuel - delta / burn_time, 0.0)
	elif on_floor:
		fuel = minf(fuel + delta / refill_time, 1.0)
	return active


## Vertical speed after one thrusting step at `height` above the takeoff
## point (no gravity while the jets fire).
func climb(vy: float, height: float, delta: float) -> float:
	var want: float = climb_speed * clampf((max_height - height) / EASE_HEIGHT, 0.0, 1.0)
	return move_toward(vy, want, accel * delta)
