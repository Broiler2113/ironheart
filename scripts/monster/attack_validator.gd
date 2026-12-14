class_name AttackValidator
extends RefCounted
## Fairness checks for a monster's moveset (spec v2 11.3): telegraph and
## recovery minimums per shape, bounded combos, a distinct audio and visual
## cue per attack, and a bot dodge simulation. The bot stands at a distance
## from the attack's range bands, reacts `reaction_time` after the telegraph
## starts or later, then dashes (and sprints on) in one of a few directions;
## an attack passes when some response survives it from every distance, for
## either sweep direction. It mirrors MonsterAI's hit tests in 2D: tracking
## and walking in during the windup, the sweep, ring front, spit lead and
## charge contact (each connects once, at first contact, which a boost spends
## on a dodge_by_boost attack) and the grab, which a boost keeps out of. The dash's invulnerability window is not used. armor_check
## attacks skip the dodge. The worst case is checked: the given (hardest)
## telegraph multiplier and the fastest phase the attack is used in. Pure
## logic: tests run it on the moveset; the monster generator (M17) runs it
## on what it builds.

const STEP: float = 1.0 / 60.0
const START_STEP: float = 0.05
## Dodge directions (degrees from straight away from the monster); none
## runs into the body.
const DIRS_DEG: Array[float] = [0.0, 45.0, -45.0, 90.0, -90.0]


## Problems with the moveset; empty when it is fair.
static func validate(s: MonsterStats, rules: AttackRules, mech: MechStats, telegraph_mult: float) -> PackedStringArray:
	var errors: PackedStringArray = []
	var sounds: Dictionary = {}
	var looks: Dictionary = {}
	for a: AttackStats in s.attacks:
		var speed: float = fastest_speed(s, a)
		var windup: float = a.windup * telegraph_mult / speed
		if a.telegraph_sfx == &"" or a.pose == &"":
			errors.append("%s: needs an audio cue and a pose" % a.id)
		var look: String = "%s/%s" % [a.pose, a.telegraph_fx]
		if sounds.has(a.telegraph_sfx) or looks.has(look):
			errors.append("%s: telegraph not distinct from %s" % [a.id, sounds.get(a.telegraph_sfx, looks.get(look))])
		sounds[a.telegraph_sfx] = a.id
		looks[look] = a.id
		if windup < rules.min_telegraph[a.shape] - 0.0001:
			errors.append("%s: telegraph %.2f s under %.2f s" % [a.id, windup, rules.min_telegraph[a.shape]])
		if a.recovery / speed < rules.min_recovery[a.shape] - 0.0001:
			errors.append("%s: recovery %.2f s under %.2f s" % [a.id, a.recovery / speed, rules.min_recovery[a.shape]])
		if a.combo_hits > rules.max_combo_hits:
			errors.append("%s: combo of %d hits" % [a.id, a.combo_hits])
		if a.combo_hits > 1 and windup * s.combo_windup_mult < rules.min_combo_telegraph - 0.0001:
			errors.append("%s: combo follow-up telegraph %.2f s" % [a.id, windup * s.combo_windup_mult])
		if a.armor_check:
			continue
		for d: float in distances(s, a, rules.distance_samples):
			if not dodgeable(s, a, mech, rules.reaction_time, windup, d):
				errors.append("%s: no dodge from %.0f m" % [a.id, d])
				break
	return errors


## Highest attack_speed among the phases the attack is used in.
static func fastest_speed(s: MonsterStats, a: AttackStats) -> float:
	var best: float = 0.0
	for p: int in range(a.min_phase, mini(a.max_phase, s.phase_thresholds.size() + 1) + 1):
		best = maxf(best, s.attack_speed[clampi(p - 1, 0, s.attack_speed.size() - 1)])
	return best if best > 0.0 else 1.0


## Mech distances to try, `n` per band the attack starts from.
static func distances(s: MonsterStats, a: AttackStats, n: int) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	var ranges: Array[Vector2] = []
	if a.bands & AttackStats.Band.CLOSE:
		ranges.append(Vector2(MonsterAI.BODY_RADIUS + MonsterAI.MECH_RADIUS, s.band_close))
	if a.bands & AttackStats.Band.MID:
		ranges.append(Vector2(s.band_close, s.band_mid))
	if a.bands & AttackStats.Band.FAR:
		ranges.append(Vector2(s.band_mid, maxf(s.band_mid, a.reach + MonsterAI.MECH_RADIUS)))
	for r: Vector2 in ranges:
		for i: int in n:
			out.append(lerpf(r.x, r.y, (float(i) + 0.5) / float(n)))
	return out


## Some response survives the attack from distance `d`, whichever way the
## sweep goes (the windup shows the side).
static func dodgeable(s: MonsterStats, a: AttackStats, mech: MechStats, reaction: float, windup: float, d: float) -> bool:
	var sides: Array[float] = [1.0]
	if a.shape in [AttackStats.Shape.ARC, AttackStats.Shape.SWEEP]:
		sides.append(-1.0)
	for side: float in sides:
		if not _any_response(s, a, mech, reaction, windup, d, side):
			return false
	return true


static func _any_response(s: MonsterStats, a: AttackStats, mech: MechStats, reaction: float, windup: float, d: float, side: float) -> bool:
	var last: float = windup + _duration(a, d)
	for dir: float in DIRS_DEG:
		var start: float = reaction
		while start <= last:
			if not hits(s, a, mech, windup, d, side, deg_to_rad(dir), start):
				return true
			start += START_STEP
	return false


static func _duration(a: AttackStats, d: float) -> float:
	match a.shape:
		AttackStats.Shape.RING:
			return a.reach / a.speed
		AttackStats.Shape.PROJECTILE:
			return clampf(d / a.speed, 0.8, 4.0)
		AttackStats.Shape.CHARGE:
			return a.reach / a.speed * 1.5
	return a.active


## Runs one response: the mech stands still until `start`, then dashes
## along `dir` (radians off straight away from the monster) and sprints on.
## True if the attack connects.
static func hits(s: MonsterStats, a: AttackStats, mech: MechStats, windup: float, d: float, side: float,
		dir: float, start: float) -> bool:
	var mr: float = MonsterAI.MECH_RADIUS
	var rear: bool = a.shape == AttackStats.Shape.SWEEP
	var p := Vector2(0.0, -d if rear else d)
	var m := Vector2.ZERO
	var face := Vector2(0.0, 1.0)
	var move := Vector2.ZERO
	var vel := Vector2.ZERO
	var half: float = deg_to_rad(a.arc_deg) * 0.5
	var contact: bool = a.shape in [AttackStats.Shape.ARC, AttackStats.Shape.SWEEP, AttackStats.Shape.GRAB]
	var prev_ang: float = -half * side
	var center := Vector2.ZERO
	var target := Vector2.ZERO
	var land: float = 0.0
	var charged: float = 0.0
	var end: float = windup + _duration(a, d)
	var t: float = 0.0
	while t <= end:
		if t >= start:
			if move == Vector2.ZERO:
				move = (p - m).normalized().rotated(dir)
			vel = move * (mech.boost_speed if t < start + mech.boost_duration else mech.sprint_speed)
			p += vel * STEP
		var boosting: bool = mech.boost_charges > 0 and t >= start and t < start + mech.boost_duration
		var to: Vector2 = p - m
		if t < windup:
			face = _turn(face, to, deg_to_rad(a.tracking_deg) * STEP)
			if contact and to.length() > a.reach * 0.75:
				m += face * s.walk_speed * 0.6 * STEP
		else:
			var at: float = t - windup
			match a.shape:
				AttackStats.Shape.ARC, AttackStats.Shape.SWEEP:
					var ang: float = lerpf(-half * side, half * side, smoothstep(0.0, 1.0, at / maxf(a.active, 0.01)))
					var bearing: float = (-face if rear else face).angle_to(to)
					var tol: float = atan2(mr, maxf(to.length(), 1.0))
					if to.length() <= a.reach + mr and bearing >= minf(prev_ang, ang) - tol \
							and bearing <= maxf(prev_ang, ang) + tol:
						return not (a.dodge_by_boost and boosting)
					prev_ang = ang
				AttackStats.Shape.GRAB:
					if to.length() <= a.reach + mr and absf(face.angle_to(to)) <= half and not boosting:
						return true
				AttackStats.Shape.RING:
					if at < STEP:
						center = m
					var r: float = a.speed * at
					var dc: float = (p - center).length()
					if r - a.speed * STEP < a.reach and dc <= r + mr and dc >= r - a.speed * STEP - mr:
						return not (a.dodge_by_boost and boosting)
				AttackStats.Shape.PROJECTILE:
					if at < STEP:
						var tf: float = clampf(to.length() / a.speed, 0.8, 4.0)
						target = p + vel * tf
						land = t + tf
					if t >= land and land > 0.0:
						return (p - target).length() <= mr
				AttackStats.Shape.CHARGE:
					if at < STEP:
						face = to.normalized()
					var spd: float = a.speed * clampf(0.35 + at * 1.5, 0.35, 1.0)
					m += face * spd * STEP
					charged += spd * STEP
					to = p - m
					if to.length() < MonsterAI.BODY_RADIUS + mr + 6.0 and to.dot(face) > -2.0:
						return not (a.dodge_by_boost and boosting)
					if charged >= a.reach:
						return false
				AttackStats.Shape.BEAM:
					return true
		t += STEP
	return false


static func _turn(face: Vector2, to: Vector2, max_rad: float) -> Vector2:
	if to.length_squared() < 0.01:
		return face
	var ang: float = face.angle_to(to)
	return face.rotated(clampf(ang, -max_rad, max_rad))
