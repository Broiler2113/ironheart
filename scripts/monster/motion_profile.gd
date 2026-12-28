class_name MotionProfile
extends Resource
## Spec v2.2 4.6: how a body plan moves (`data/monster/motion/<plan>.tres`).
## Lengths are fractions of the plan's leg length, so a bigger monster takes
## longer steps at a slower cadence for the same speed; times grow with the
## square root of its size.

## A step's length (one foot's travel per half cycle), in leg lengths.
@export var stride: float
## Share of a cycle each foot spends in the air (0.3 to 0.45 for a walk).
@export var swing: float
## How high a foot lifts, in leg lengths.
@export var lift: float
## How far the pelvis drops mid-step and sways over the foot that carries it, in leg lengths.
@export var bob: float
@export var sway: float
## Seconds to reach walk speed from a stand, and to stop from it, at body scale 1.
@export var accel_time: float
@export var brake_time: float
## Breaths per second unhurt, and with half its parts' HP gone or more.
@export var breath_rate: float
@export var breath_rate_hurt: float
## Tail lag behind a turn (rad per rad/s of turning) and its spring (Hz).
@export var tail_lag: float
@export var tail_hz: float
## How far each tail joint bends aside at rest (rad): the tail lies in a curl.
@export var tail_curl: float
## How far each tail joint lifts at rest (rad), for a sculpt whose tail hangs between its legs.
@export var tail_lift: float
## How far the head wanders (rad) while the monster stands idle.
@export var idle_look: float


static func for_plan(plan: BodyPlan.Style) -> MotionProfile:
	return load("res://data/monster/motion/%s.tres" % String(BodyPlan.Style.keys()[plan]).to_lower()) as MotionProfile


## Seconds a body of `scale` takes to go from 0 to `speed` (or back).
func ramp_time(scale: float, braking: bool) -> float:
	return (brake_time if braking else accel_time) * sqrt(maxf(scale, 0.01))
