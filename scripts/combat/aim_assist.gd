class_name AimAssist
extends RefCounted
## Soft aim assist (spec v2.2 2.3). Applied at fire time to the player's arm
## weapons only, never to enemy shots and never homing: a shot whose reticle
## is inside a target's cone (but not on the target) leaves bent toward the
## target's centre by at most max_deg for the level. Stickiness slows aim
## input while the reticle is on a target (`Mech._update_aim`). Levels are
## Off, Low, Medium, High; the mouse and the gamepad have their own setting
## (defaults Low and Medium).

const PATH: String = "res://data/balance/aim_assist.tres"

static var _config: AimAssistConfig = null


static func config() -> AimAssistConfig:
	if _config == null:
		_config = load(PATH) as AimAssistConfig
	return _config


## The active level: the gamepad's while a pad was used last.
static func level() -> int:
	return Settings.aim_assist_pad if Settings.using_pad else Settings.aim_assist_mouse


static func sticky() -> float:
	return config().sticky[clampi(level(), 0, 3)]


## The cone around the reticle (degrees) for a target.
static func cone_deg(target: Node3D) -> float:
	var c: AimAssistConfig = config()
	var mon := target as Monster
	if mon:
		return c.cone_deg_large if mon.stats.size_class == &"large" else c.cone_deg_standard
	return c.cone_deg_mech


## `aim` (a shot direction from `muzzle`) bent toward the centre of the
## target nearest the reticle (`view` from `eye`) inside its cone.
static func bend(aim: Vector3, muzzle: Vector3, eye: Vector3, view: Vector3, lvl: int) -> Vector3:
	if lvl <= 0:
		return aim
	var best := Vector3.INF
	var best_a: float = INF
	for cap: Array in HitProxy.capsules():
		var centre: Vector3 = ((cap[1] as Vector3) + (cap[2] as Vector3)) * 0.5
		var a: float = view.angle_to(centre - eye)
		if a <= deg_to_rad(cone_deg(cap[0] as Node3D)) and a < best_a:
			best_a = a
			best = centre
	if not best.is_finite():
		return aim
	return turn_toward(aim, (best - muzzle).normalized(), deg_to_rad(config().max_deg[clampi(lvl, 0, 3)]))


## `from` turned toward `to` by at most `max_rad`.
static func turn_toward(from: Vector3, to: Vector3, max_rad: float) -> Vector3:
	var a: float = from.angle_to(to)
	if a <= max_rad:
		return to
	return from.slerp(to, max_rad / a).normalized()
