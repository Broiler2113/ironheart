class_name AttackMotion
extends RefCounted
## Spec v2.2 4.6: every attack plays anticipation (the body winds up),
## strike (a fast move that ends exactly on the hit frame: when the windup
## ends and the active window opens), follow-through (the active window,
## with a little overshoot) and recovery (easing back to rest). MonsterAI
## blends the attack's wound-up and strike poses by these weights, so the
## animation never lands before the telegraph allows.

## Seconds a strike takes, ending on the hit frame, and its largest share
## of a short windup.
const STRIKE: float = 0.22
const STRIKE_SHARE: float = 0.35
## Overshoot at the middle of the active window.
const FOLLOW: float = 0.15


## When the strike starts within a windup of `windup` seconds.
static func strike_start(windup: float) -> float:
	return windup - minf(STRIKE, windup * STRIKE_SHARE)


## (wound-up weight, strike weight) `t` seconds into MonsterBrain state
## `state` (TELEGRAPH, ATTACK or RECOVER) of an attack with these timings.
static func weights(state: int, t: float, windup: float, active: float, recovery: float) -> Vector2:
	match state:
		MonsterBrain.State.TELEGRAPH:
			var start: float = strike_start(windup)
			if t < start:
				return Vector2(smoothstep(0.0, maxf(start, 0.001), t), 0.0)
			var s: float = clampf((t - start) / maxf(windup - start, 0.001), 0.0, 1.0)
			return Vector2(1.0 - s * s, s * s)  # accelerates into the hit
		MonsterBrain.State.ATTACK:
			return Vector2(0.0, 1.0 + FOLLOW * sin(PI * clampf(t / maxf(active, 0.001), 0.0, 1.0)))
		MonsterBrain.State.RECOVER:
			return Vector2(0.0, 1.0 - smoothstep(0.0, maxf(recovery, 0.001), t))
	return Vector2.ZERO
