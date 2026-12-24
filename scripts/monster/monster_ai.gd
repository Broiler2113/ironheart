class_name MonsterAI
extends Node3D
## Acts out MonsterBrain decisions on the Monster: senses the mech, steers
## into the planned attack's range band (raycast obstacle avoidance), plays
## telegraphs and attack poses, resolves the hit shapes against the mech's
## hitboxes through Combat.hit, runs the grab struggle and the phase
## transitions. Monster calls tick() every physics frame before moving.

const MECH_RADIUS: float = 6.0
const ACID_GRAVITY: float = 30.0
const MAX_POOLS: int = 10
## Sideways spread (m) of blows on the mech, so they reach the arms.
const HIT_SPREAD: float = 5.0
const CRUSH_TICK: float = 0.1

var monster: Monster = null
## Scenarios that test parts in isolation stand the monster still.
var frozen: bool = false
## Before the fight (the intro) the idle monster walks here; INF = stand.
var walk_target: Vector3 = Vector3.INF
## A contract's site (spec v2 5.4): the monster heads for it while the mech
## is farther than goal_engage, and fights the mech once it comes close.
var goal: Vector3 = Vector3.INF
var goal_engage: float = 0.0
var brain := MonsterBrain.new()
var sense := MonsterBrain.Sense.new()

var _mech: Mech = null
var _seen: int = 0
var _last_state: int = MonsterBrain.State.IDLE
var _hit_done: bool = false
var _roared: bool = false
## Monster forward when the active window began (sweeps are relative to it).
var _ref_fwd: Vector3 = Vector3.FORWARD
var _sweep_from: float = 0.0
var _sweep_to: float = 0.0
var _sweep_prev: float = 0.0
var _arm: int = 1  ## 0 left, 1 right
var _charge_dir: Vector3 = Vector3.ZERO
var _charged: float = 0.0
var _struggle: float = 0.0
var _presses_seen: int = 0
var _rings: Array[Dictionary] = []
## Where the monster heads and faces: the mech, or the nearest wall of the
## building a high mech stands on.
var _target: Vector3 = Vector3.ZERO
var _pools: Array = []  # AcidPools; untyped because a pool frees itself when it dries
var _acid: AttackStats = null
var _roar: AttackStats = null
var _beam: MeshInstance3D = null
var _spark_cd: float = 0.0
var _crush_wait: float = 0.0
var _last_move: Vector3 = Vector3.ZERO  ## horizontal velocity asked for last frame
var _ray := PhysicsRayQueryParameters3D.new()


func setup(m: Monster) -> void:
	monster = m
	brain.configure(m.stats, GameState.difficulty.telegraph_mult)
	brain.rng.seed = RunRng.derive(&"monster")
	for a: AttackStats in m.stats.attacks:
		if a.shape == AttackStats.Shape.PROJECTILE:
			_acid = a
		elif a.id == &"roar":
			_roar = a
	if GameState.projectiles:
		GameState.projectiles.impacted.connect(_on_projectile_impact)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.6
	cyl.bottom_radius = 1.6
	cyl.height = 1.0
	cyl.radial_segments = 12
	cyl.rings = 1
	var mat := MeshUtil.mat(Color(1.0, 0.6, 0.3), 0.5, 0.0, Color(1.0, 0.5, 0.15), 8.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam = MeshUtil.add(cyl, mat, self)
	_beam.name = "CoreBeam"
	_beam.top_level = true
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false


func tick(delta: float) -> void:
	_mech = GameState.mech as Mech
	if _mech == null or frozen:
		monster.velocity = Vector3(0.0, monster.velocity.y, 0.0)
		monster.gait = 0.0
		return
	if brain.state == MonsterBrain.State.IDLE and GameState.in_fight():
		brain.start()
	elif GameState.flow == GameState.Flow.LOST or GameState.flow == GameState.Flow.WON:
		brain.stand_down()
	_sense()
	brain.update(delta, sense)
	_sync()
	_fly(delta)
	var b: MonsterBody = monster.body
	b.act_target.fill(0.0)
	b.jaw_open = 0.0
	b.eye_flare = 0.0
	monster.look_target = _mech.global_position + Vector3(0.0, 16.0, 0.0)
	var move: Vector3 = _act(delta)
	_sync()
	if brain.state in [MonsterBrain.State.IDLE, MonsterBrain.State.REPOSITION, MonsterBrain.State.TELEGRAPH]:
		move = _ease_move(move, delta)  # walking eases in and out; attacks lunge at once
	_last_move = move
	monster.velocity.x = move.x
	monster.velocity.z = move.z
	monster.gait = clampf(Vector2(move.x, move.z).length() / monster.stats.walk_speed, 0.0, 1.6)
	b.idle = monster.gait < 0.05 and brain.state in [MonsterBrain.State.IDLE, MonsterBrain.State.REPOSITION, MonsterBrain.State.RECOVER]
	b.rage = clampf(float(brain.phase - 1) / float(maxi(monster.stats.final_phase() - 1, 1)), 0.0, 1.0)
	_crush(delta, move)
	_update_rings(delta)
	monster.model.invulnerable = brain.state == MonsterBrain.State.PHASE_TRANSITION


## Walking speeds up and slows down over the body's MotionProfile ramp
## times (longer for bigger bodies) instead of jumping (spec v2.2 4.6).
func _ease_move(move: Vector3, delta: float) -> Vector3:
	var want := Vector2(move.x, move.z)
	var cur := Vector2(_last_move.x, _last_move.z)
	var ramp: float = monster.body.motion.ramp_time(monster.stats.body_scale, want.length() < cur.length())
	cur = cur.move_toward(want, monster.stats.walk_speed / maxf(ramp, 0.01) * delta)
	return Vector3(cur.x, move.y, cur.y)


## The monster died: drop everything.
func stop() -> void:
	sense.dead = true
	brain.update(0.0, sense)
	_sync()


func _sense() -> void:
	var s: MonsterStats = monster.stats
	var m: Vector3 = _mech.global_position
	sense.high = m.y - monster.global_position.y > s.reach_height
	var perch: Node3D = _perch() if sense.high else null
	sense.perched = perch != null
	_target = _nearest_on(perch as Building, monster.global_position, s.reach_height) if perch is Building else m
	var to: Vector3 = _flat(_target - monster.global_position)
	var model: MonsterDamageModel = monster.model
	sense.distance = to.length()
	sense.band = MonsterBrain.band_for(sense.distance, s.band_close, s.band_mid)
	if sense.perched:  # blows and stomps start at the wall; from further, charge or spit
		sense.band = AttackStats.Band.CLOSE if sense.distance < monster.stats.body_radius + 8.0 else AttackStats.Band.FAR
	sense.flank = sense.distance > 1.0 and absf(_forward().signed_angle_to(to, Vector3.UP)) > deg_to_rad(s.flank_angle_deg)
	sense.mech_stunned = _mech.stunned()
	sense.health = model.overall_health()
	sense.staggered = model.is_staggered()
	sense.collapsed = model.is_collapsed()
	sense.dead = monster.dead
	var arms: int = int(model.alive(&"left_arm")) + int(model.alive(&"right_arm"))
	sense.conditions = {
		&"arm": arms > 0,
		&"arm_lost": arms < 2,
		&"tail": model.alive(&"tail"),
		&"jaw": not model.jaw_broken(),
		&"jaw_broken": model.jaw_broken(),
		&"core_open": model.core_exposed(),
	}


func _sync() -> void:
	if brain.transitions == _seen:
		return
	_seen = brain.transitions
	var old: int = _last_state
	_exit_state(old)
	_last_state = brain.state
	_enter_state(brain.state)
	Events.monster_state_changed.emit(old, brain.state)


func _enter_state(s: int) -> void:
	match s:
		MonsterBrain.State.ROAR_INTRO:
			_roared = false
			AudioManager.play_3d(&"monster_roar", monster.body.head.global_position)
		MonsterBrain.State.PHASE_TRANSITION:
			_roared = false
			monster.model.phase = brain.phase
			Events.phase_changed.emit(brain.phase - 1, brain.phase)
			AudioManager.play_3d(&"monster_roar", monster.body.head.global_position)
			if brain.phase == 2:
				_transition_smash()
			if brain.phase >= monster.stats.final_phase():
				monster.force_core_open()
		MonsterBrain.State.TELEGRAPH:
			_on_telegraph(brain.current)
		MonsterBrain.State.ATTACK:
			_on_attack(brain.current)


func _exit_state(s: int) -> void:
	if s == MonsterBrain.State.ATTACK:
		_beam.visible = false
	elif s == MonsterBrain.State.GRABBING and _mech and _mech.held_by:
		var p: Vector3 = _drop_point()
		_mech.release(Vector3(p.x, _mech.global_position.y, p.z), Vector3.ZERO, 0.5)


# --- per-state behaviour -------------------------------------------------------

func _act(delta: float) -> Vector3:
	var a: AttackStats = brain.current
	var b: MonsterBody = monster.body
	match brain.state:
		MonsterBrain.State.IDLE:
			return _walk_in(delta)
		MonsterBrain.State.REPOSITION:
			return _steer(delta)
		MonsterBrain.State.TELEGRAPH:
			var t: float = clampf(brain.state_time / maxf(brain.windup_time(), 0.01), 0.0, 1.0)
			var track: float = a.tracking_deg * (monster.stats.broken_head_tracking_mult if bool(monster.model.broken[&"head"]) else 1.0)
			_turn_toward(_to_mech(), track, delta)
			b.eye_flare = t
			_attack_pose(a, 0.0)
			if _is_contact(a) and sense.distance > a.reach * 0.75:
				return _forward() * _walk_speed() * 0.6
		MonsterBrain.State.ATTACK:
			var t: float = clampf(brain.state_time / maxf(a.active, 0.01), 0.0, 1.0)
			b.eye_flare = 1.0
			_attack_pose(a, t)
			return _attack(a, t, delta)
		MonsterBrain.State.RECOVER:
			if a:
				_attack_pose(a, 1.0)
		MonsterBrain.State.GRABBING:
			_grab(a, delta)
		MonsterBrain.State.ROAR_INTRO, MonsterBrain.State.PHASE_TRANSITION:
			_roar_moment()
	return Vector3.ZERO


## Monster rears up and roars at the sky; the phase 2 transition roar is an
## EMP blast (spec 8.6).
func _roar_moment() -> void:
	var b: MonsterBody = monster.body
	var t: float = brain.state_time
	b.act_target[MonsterBody.Act.REAR] = 0.9 if t > 0.6 else 0.4
	b.jaw_open = 1.0 if t > 0.8 else 0.2
	b.eye_flare = 1.0
	monster.look_target = monster.global_position + _forward() * 40.0 + Vector3(0.0, 90.0, 0.0)
	if t > 1.0 and not _roared:
		_roared = true
		_impact(&"roar", monster.body.head.global_position)
		if brain.state == MonsterBrain.State.PHASE_TRANSITION and brain.phase == 2 and _roar:
			_spawn_ring(_roar, monster.body.head.global_position)


## Phase 2 set piece (spec 8.6): the monster smashes the nearest standing
## building before it roars.
## A flyer (spec v2 11.6) climbs to its hover height between attacks and
## for ranged ones, and dives to the ground for the rest; staggered, down,
## grabbing or dying, it drops.
func _fly(delta: float) -> void:
	var h: float = monster.stats.fly_height
	if h <= 0.0:
		return
	var st: int = brain.state
	var ranged: bool = brain.current != null and brain.current.shape in [AttackStats.Shape.PROJECTILE, AttackStats.Shape.BEAM]
	var air: bool = st in [MonsterBrain.State.REPOSITION, MonsterBrain.State.RECOVER, MonsterBrain.State.PHASE_TRANSITION] \
		or (st in [MonsterBrain.State.TELEGRAPH, MonsterBrain.State.ATTACK] and ranged)
	var target: float = h if air and not monster.dead else 0.0
	monster.hover = move_toward(monster.hover, target, delta * h * (0.5 if target > monster.hover else 1.0))


func _transition_smash() -> void:
	var city := GameState.city as City
	if city == null:
		return
	var best: Building = null
	var best_d: float = monster.stats.transition_smash_range
	for b: Building in city.buildings:
		var d: float = _flat(b.global_position - monster.global_position).length()
		if d < best_d and not b.destroyed and b.grid.alive_count > 0:
			best = b
			best_d = d
	if best == null:
		return
	var at: Vector3 = _nearest_on(best, monster.global_position, monster.stats.reach_height) + Vector3(0.0, 8.0, 0.0)
	_smash(at, 20.0, DamageInfo.Type.KINETIC, monster.stats.transition_smash_damage)
	VfxManager.spawn(&"debris_dust", at, _flat(monster.global_position - at).normalized(), 2.5)
	_impact(&"thrash", at)


func _steer(delta: float) -> Vector3:
	var s: MonsterStats = monster.stats
	var to: Vector3 = _to_mech()
	if goal.is_finite() and sense.distance > goal_engage:
		var g: Vector3 = _flat(goal - monster.global_position)
		if g.length() < 4.0:
			_turn_toward(to, s.turn_rate_deg, delta)
			return Vector3.ZERO
		var gd: Vector3 = _avoid(g.normalized())
		_turn_toward(gd, s.turn_rate_deg, delta)
		return gd * _walk_speed() * clampf(_forward().dot(gd), 0.0, 1.0)
	var err: float = sense.distance - _preferred_distance(brain.planned)
	if absf(err) < 5.0:
		_turn_toward(to, s.turn_rate_deg, delta)
		return Vector3.ZERO
	if err < 0.0:
		_turn_toward(to, s.turn_rate_deg, delta)
		return -to * _walk_speed() * 0.8
	var dir: Vector3 = _avoid(to)
	_turn_toward(dir, s.turn_rate_deg, delta)
	return dir * _walk_speed() * clampf(_forward().dot(dir), 0.0, 1.0)



func _walk_in(delta: float) -> Vector3:
	if not walk_target.is_finite():
		return Vector3.ZERO
	var to: Vector3 = _flat(walk_target - monster.global_position)
	if to.length() < 3.0:
		walk_target = Vector3.INF
		return Vector3.ZERO
	var dir: Vector3 = to.normalized()
	_turn_toward(dir, monster.stats.turn_rate_deg, delta)
	return dir * _walk_speed() * clampf(_forward().dot(dir), 0.0, 1.0)


## Contact attacks close in (against a perch, right up to its wall); others
## move just inside the nearest band they can start from.
func _preferred_distance(a: AttackStats) -> float:
	var s: MonsterStats = monster.stats
	if sense.perched and a and (_is_contact(a) or a.shape == AttackStats.Shape.RING):
		return monster.stats.body_radius
	if a == null or _is_contact(a):
		return s.band_close * 0.6
	if (a.bands & sense.band) != 0:
		return sense.distance
	if sense.band == AttackStats.Band.CLOSE:
		return s.band_close + 12.0
	if (a.bands & AttackStats.Band.MID) != 0:
		return s.band_mid - 15.0
	if (a.bands & AttackStats.Band.FAR) != 0:
		return s.band_mid + 15.0
	return s.band_close * 0.6


## Raycasts ahead at body height and veers round tall buildings.
func _avoid(dir: Vector3) -> Vector3:
	var origin: Vector3 = monster.global_position + Vector3(0.0, 20.0 * monster.stats.body_scale, 0.0)
	# Stops short of the target, so the building a mech stands on is not avoided.
	var reach: float = minf(monster.stats.avoid_distance, sense.distance - 1.0)
	if reach <= 0.0:
		return dir
	for ang: float in [0.0, 0.6, -0.6, 1.2, -1.2]:
		var d: Vector3 = dir.rotated(Vector3.UP, ang)
		if _cast(origin, origin + d * reach, Layers.BUILDINGS).is_empty():
			return d
	return dir


# --- telegraph and attack ------------------------------------------------------

func _on_telegraph(a: AttackStats) -> void:
	_hit_done = false
	var half: float = deg_to_rad(a.arc_deg) * 0.5
	if a.pose == &"swipe" or a.pose == &"grab":
		var prev: int = _arm
		_arm = _pick_arm()
		if a.pose == &"swipe" and brain.in_combo and _arm == prev:
			_sweep_from = _sweep_to  # same arm again: swing back
		else:
			_sweep_from = -half if _arm == 1 else half
	elif a.pose == &"thrash":
		_sweep_from = -_sweep_from if brain.in_combo else half
	else:
		_sweep_from = half if brain.rng.randf() < 0.5 else -half
	_sweep_to = -_sweep_from
	var node: Node3D = _telegraph_node(a)
	var at: Vector3 = node.global_position
	if a.telegraph_fx != &"" and not brain.in_combo:
		if EffectLibrary.CONTINUOUS.has(a.telegraph_fx):
			VfxManager.attach(a.telegraph_fx, node, Vector3.ZERO, Vector3.UP, brain.windup_time())
		else:
			VfxManager.spawn(a.telegraph_fx, Vector3(at.x, 1.0, at.z) if a.telegraph_fx == &"dust_cloud" else at, Vector3.UP, 1.5)
	AudioManager.play_3d(a.telegraph_sfx, at)
	Events.monster_telegraph.emit(a.id, at)


## Every enemy attack lands as an ImpactEvent with the attack's own profile
## (spec v2.1 4.1): camera, cockpit, audio, shockwave feel by distance.
func _impact(id: StringName, at: Vector3) -> void:
	ImpactDirector.trigger(&"enemy_attack", id, at, _flat(at - monster.global_position).normalized(), -1.0, &"ground", monster)


func _on_attack(a: AttackStats) -> void:
	Events.monster_attack_started.emit(a.id)
	AudioManager.play_3d(a.id, _telegraph_node(a).global_position)
	# A charge lands when it hits (a wall, or the mech as a player hit); a grab when it closes.
	if a.shape != AttackStats.Shape.RING and a.shape != AttackStats.Shape.CHARGE and a.shape != AttackStats.Shape.GRAB:
		_impact(a.id, _telegraph_node(a).global_position)
	_ref_fwd = _forward()
	_sweep_prev = _sweep_from
	_hit_done = false
	match a.shape:
		AttackStats.Shape.RING:
			var stomp: bool = a.pose == &"stomp"
			var at: Vector3 = monster.body.ankles[1].global_position if stomp else monster.body.head.global_position
			_spawn_ring(a, at)
			_impact(a.id, at)
			if stomp:
				VfxManager.spawn(&"dust_cloud", Vector3(at.x, 1.0, at.z), Vector3.UP, 2.0)
				Events.monster_footstep.emit(at, 1.0)
				_smash(Vector3(at.x, 4.0, at.z), 24.0, a.damage_type, a.building_damage)
		AttackStats.Shape.PROJECTILE:
			_spit(a)
		AttackStats.Shape.CHARGE:
			_charge_dir = _to_mech()
			_charged = 0.0
		AttackStats.Shape.BEAM:
			_beam.visible = true
		AttackStats.Shape.ARC, AttackStats.Shape.SWEEP:
			var rear: bool = a.shape == AttackStats.Shape.SWEEP
			var mid: Vector3 = monster.global_position + (-_ref_fwd if rear else _ref_fwd) * a.reach * 0.6
			_smash(mid + Vector3(0.0, (10.0 if rear else 22.0) * monster.stats.body_scale, 0.0), a.reach * 0.5, a.damage_type, a.building_damage)


func _attack(a: AttackStats, t: float, delta: float) -> Vector3:
	match a.shape:
		AttackStats.Shape.ARC, AttackStats.Shape.SWEEP, AttackStats.Shape.BEAM:
			var ang: float = lerpf(_sweep_from, _sweep_to, smoothstep(0.0, 1.0, t))
			if a.shape == AttackStats.Shape.BEAM:
				_update_beam(a, ang, delta)
			if not _hit_done and _swept_over_mech(a, _sweep_prev, ang):
				_hit_done = true
				_deliver(a, _hit_point(a))
			_sweep_prev = ang
		AttackStats.Shape.CHARGE:
			return _charge(a, delta)
		AttackStats.Shape.GRAB:
			if not _hit_done and _in_grab_cone(a):
				_hit_done = true
				_start_grab(a)
	return Vector3.ZERO


## Did the sweep (swipe, tail, beam) pass over the mech this frame?
func _swept_over_mech(a: AttackStats, from_ang: float, to_ang: float) -> bool:
	var to: Vector3 = _flat(_mech.global_position - monster.global_position)
	var dist: float = to.length()
	if dist > a.reach + MECH_RADIUS or (a.shape != AttackStats.Shape.BEAM and not _in_reach()):
		return false
	var ref: Vector3 = -_ref_fwd if a.shape == AttackStats.Shape.SWEEP else _ref_fwd
	var bearing: float = ref.signed_angle_to(to, Vector3.UP)
	var tol: float = atan2(MECH_RADIUS, maxf(dist, 1.0))
	if bearing < minf(from_ang, to_ang) - tol or bearing > maxf(from_ang, to_ang) + tol:
		return false
	return a.shape != AttackStats.Shape.BEAM or _beam_blocked(a).is_empty()


## Hits the mech component nearest to `point` (boost dodges ground hits).
func _deliver(a: AttackStats, point: Vector3, mult: float = 1.0) -> void:
	if a.dodge_by_boost and _mech.boost.is_active():
		return
	var dir: Vector3 = _flat(_mech.global_position - monster.global_position).normalized()
	var info := DamageInfo.make(a.damage * mult * GameState.difficulty.monster_damage_mult, a.damage_type, point, dir, monster)
	info.is_melee = _is_contact(a) or a.shape == AttackStats.Shape.CHARGE
	var hit: int = Combat.hit(_mech.body.nearest_hitbox(point), info)
	if hit == DamageInfo.Hit.NONE:
		return
	_mech.knockback(dir * a.knockback, a.mech_stagger * (0.3 if hit == DamageInfo.Hit.SHIELD else 1.0))
	if a.emp_time > 0.0:
		_mech.emp(a.emp_time, monster.global_position)
	if info.is_melee:
		VfxManager.spawn(&"sparks", point, -dir, 1.5)


## Where a blow lands on the mech: low for sweeps and ground rings, else
## chest high on the side facing the monster, spread sideways and up so it
## finds the arms and cockpit too (Mech maps it to the nearest component).
func _hit_point(a: AttackStats) -> Vector3:
	var m: Vector3 = _mech.global_position
	var back: Vector3 = _flat(monster.global_position - m).normalized()
	var side: Vector3 = back.cross(Vector3.UP) * brain.rng.randf_range(-HIT_SPREAD, HIT_SPREAD)
	if a.shape == AttackStats.Shape.SWEEP or (a.shape == AttackStats.Shape.RING and a.emp_time <= 0.0):
		return m + Vector3(0.0, 4.0, 0.0) + back * 3.0 + side * 0.3
	return m + Vector3(0.0, brain.rng.randf_range(15.0, 23.0), 0.0) + back * 3.0 + side


func _spawn_ring(a: AttackStats, at: Vector3) -> void:
	var emp: bool = a.emp_time > 0.0
	var torus := TorusMesh.new()
	torus.inner_radius = 0.94
	torus.outer_radius = 1.0
	torus.rings = 64
	torus.ring_segments = 8
	var mat := MeshUtil.mat(Color(0.75, 0.88, 1.0, 0.5) if emp else Color(0.45, 0.38, 0.3, 0.8), 1.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	monster.get_parent().add_child(mi)
	mi.global_position = Vector3(at.x, 14.0 if emp else 1.0, at.z)
	mi.scale = Vector3(0.1, 1.0, 0.1)
	_rings.append({"attack": a, "center": Vector3(at.x, 0.0, at.z), "r": 0.0, "hit": false, "mesh": mi, "mat": mat, "alpha": mat.albedo_color.a})


## Rings expand at their speed; the front hits the mech once as it passes.
func _update_rings(delta: float) -> void:
	for i: int in range(_rings.size() - 1, -1, -1):
		var ring: Dictionary = _rings[i]
		var a: AttackStats = ring["attack"]
		var prev: float = float(ring["r"])
		var r: float = prev + a.speed * delta
		ring["r"] = r
		if not bool(ring["hit"]) and _mech and not monster.dead:
			var d: float = _flat(_mech.global_position - (ring["center"] as Vector3)).length()
			if d <= r + MECH_RADIUS and d >= prev - MECH_RADIUS and (a.emp_time > 0.0 or _in_reach()):
				ring["hit"] = true
				_deliver(a, _hit_point(a))
		var mi: MeshInstance3D = ring["mesh"]
		if r >= a.reach or not is_instance_valid(mi):
			if is_instance_valid(mi):
				mi.queue_free()
			_rings.remove_at(i)
			continue
		mi.scale = Vector3(r, 60.0, r)
		(ring["mat"] as StandardMaterial3D).albedo_color.a = float(ring["alpha"]) * (1.0 - r / a.reach)


func _spit(a: AttackStats) -> void:
	var pm: ProjectileManager = GameState.projectiles
	if pm == null:
		return
	var from: Vector3 = (monster.body.aim_nodes[&"jaw"] as Node3D).global_position + _forward() * 6.0
	var target: Vector3 = _mech.global_position + Vector3(0.0, 10.0, 0.0)
	var t: float = clampf(from.distance_to(target) / a.speed, 0.8, 4.0)
	target += _flat(_mech.velocity) * t
	var vel: Vector3 = (target - from) / t + Vector3.UP * (0.5 * ACID_GRAVITY * t)
	var info := DamageInfo.make(a.damage * GameState.difficulty.monster_damage_mult, a.damage_type, from, vel.normalized(), monster)
	pm.fire(ProjectileManager.Kind.ACID, from, vel, info, Layers.MONSTER_SHOTS, t + 3.0, ACID_GRAVITY)
	VfxManager.spawn(&"acid_splash", from, _forward(), 1.2)



## Acid that lands on the ground leaves a pool.
func _on_projectile_impact(kind: int, collider: Object, pos: Vector3, _hit: int) -> void:
	if kind != ProjectileManager.Kind.ACID or _acid == null or pos.y > 6.0 or monster.dead:
		return
	if collider and collider.has_meta(&"component"):
		return
	var pool := AcidPool.new()
	pool.radius = _acid.pool_radius
	pool.life = _acid.pool_time
	pool.dps = _acid.pool_dps * GameState.difficulty.monster_damage_mult
	pool.building_dps = _acid.pool_building_dps
	pool.source = monster
	monster.get_parent().add_child(pool)
	pool.global_position = Vector3(pos.x, 0.0, pos.z)
	_pools.append(pool)
	while _pools.size() > MAX_POOLS:
		var old: Variant = _pools.pop_front()
		if is_instance_valid(old):
			(old as Node).queue_free()


## Line rush that ploughs through what is in the way (see _crush); a tall
## building met at full speed stops and stuns the monster.
func _charge(a: AttackStats, delta: float) -> Vector3:
	var ramp: float = clampf(0.35 + brain.state_time * 1.5, 0.35, 1.0)
	var spd: float = a.speed * ramp
	_charged += spd * delta
	_turn_toward(_charge_dir, 120.0, delta)
	var origin: Vector3 = monster.global_position + Vector3(0.0, 22.0 * monster.stats.body_scale, 0.0)
	var wall: Dictionary = _cast(origin, origin + _charge_dir * (monster.stats.body_radius + 8.0), Layers.BUILDINGS) if ramp >= 1.0 else {}
	if not wall.is_empty():
		var at: Vector3 = wall["position"]
		_smash(at, 20.0, a.damage_type, a.building_damage)
		VfxManager.spawn(&"debris_dust", at, -_charge_dir, 2.5)
		_impact(a.id, at)
		if monster.model.stagger(monster.stats.charge_stun_time):
			Events.monster_staggered.emit(false)
		brain.end_attack()
		return Vector3.ZERO
	if not _hit_done:
		var to: Vector3 = _flat(_mech.global_position - monster.global_position)
		if to.length() < monster.stats.body_radius + MECH_RADIUS + 6.0 and to.dot(_charge_dir) > -2.0 and _in_reach():
			_hit_done = true
			_deliver(a, _hit_point(a))
	if _charged >= a.reach or (brain.state_time > 0.6 and monster.is_on_wall()):
		brain.end_attack()
		return Vector3.ZERO
	return _charge_dir * spd


## The core beam comes from the chest, breath from the jaw.
func _beam_from(a: AttackStats) -> Vector3:
	return (monster.body.aim_nodes[&"jaw" if a.pose == &"breath" else &"core"] as Node3D).global_position


func _update_beam(a: AttackStats, ang: float, delta: float) -> void:
	var from: Vector3 = _beam_from(a)
	var dir: Vector3 = _beam_dir(from, ang)
	var hit: Dictionary = _cast(from + dir * 6.0, from + dir * a.reach,
		Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.MECH_HITBOX, true)
	var end: Vector3 = from + dir * a.reach if hit.is_empty() else hit["position"] as Vector3
	var length: float = from.distance_to(end)
	var side: Vector3 = dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
	_beam.global_transform = Transform3D(Basis(side, dir * length, side.cross(dir).normalized()), from + dir * length * 0.5)
	if hit.is_empty():
		return
	_spark_cd -= delta
	if _spark_cd <= 0.0:
		_spark_cd = 0.08
		VfxManager.spawn(&"sparks", end, hit["normal"] as Vector3, 1.5)
	var col: Object = hit["collider"] as Object
	if col and not col.has_meta(&"component"):
		_smash(end, 8.0, a.damage_type, a.building_damage * delta)


## Beam direction: swept horizontally, pitched to the mech's chest height.
func _beam_dir(from: Vector3, ang: float) -> Vector3:
	var to: Vector3 = _mech.global_position + Vector3(0.0, 14.0, 0.0) - from
	var flat_len: float = maxf(Vector2(to.x, to.z).length(), 20.0)
	return (_ref_fwd.rotated(Vector3.UP, ang) * flat_len + Vector3(0.0, to.y, 0.0)).normalized()


## A tall building between the beam's source and the mech (cover).
func _beam_blocked(a: AttackStats) -> Dictionary:
	var from: Vector3 = _beam_from(a)
	return _cast(from, _mech.global_position + Vector3(0.0, 14.0, 0.0), Layers.BUILDINGS)


# --- grab --------------------------------------------------------------------

func _in_grab_cone(a: AttackStats) -> bool:
	var to: Vector3 = _flat(_mech.global_position - monster.global_position)
	return to.length() <= a.reach + MECH_RADIUS and _mech.held_by == null and not _mech.boost.is_active() and _in_reach() \
		and absf(_forward().signed_angle_to(to, Vector3.UP)) <= deg_to_rad(a.arc_deg) * 0.5


func _start_grab(a: AttackStats) -> void:
	brain.grab_connected()
	_struggle = 0.0
	_presses_seen = _mech.struggle_presses
	_mech.grab(monster.body.hands[_arm])
	_impact(a.id, _mech.global_position)


## Struggle: boost presses fill the meter, which drains over time. Full
## meter = the mech breaks free and hurts the arm; time out = slam.
func _grab(a: AttackStats, delta: float) -> void:
	var b: MonsterBody = monster.body
	var lift: float = clampf(brain.state_time / 0.8, 0.0, 1.0)
	b.act_target[MonsterBody.Act.REACH_L + _arm] = 1.0 + lift * 0.6
	b.act_target[MonsterBody.Act.REAR] = 0.3 * lift
	b.jaw_open = 0.5 + 0.3 * sin(brain.state_time * 9.0)
	b.eye_flare = 1.0
	if _mech.held_by == null:
		brain.end_grab()
		return
	var presses: int = _mech.struggle_presses - _presses_seen
	_presses_seen = _mech.struggle_presses
	_struggle = clampf(_struggle + float(presses) * a.struggle_step - a.struggle_drain * delta, 0.0, 1.0)
	_mech.struggle = _struggle
	if _struggle >= 1.0:
		_escape(a)
	elif brain.state_time >= a.struggle_time:
		_slam(a)


func _escape(a: AttackStats) -> void:
	var arm_id: StringName = MonsterBody.ARM_IDS[_arm]
	var hand: Vector3 = monster.body.hands[_arm].global_position
	var p: Vector3 = _drop_point()
	_mech.release(Vector3(p.x, _mech.global_position.y, p.z), _forward() * 14.0, 0.4)
	var info := DamageInfo.make(a.escape_damage, DamageInfo.Type.KINETIC, hand, -_forward(), _mech)
	info.poise = 200.0
	Combat.hit((monster.body.hitboxes[arm_id] as Array)[0] as Object, info)
	VfxManager.spray(&"fan", hand, Vector3.UP, 2.0 * monster.spray_scale())
	brain.end_grab()


func _slam(a: AttackStats) -> void:
	var p: Vector3 = _drop_point()
	p.y = 0.5
	_mech.release(p, Vector3.ZERO, 0.0)
	_deliver(a, p + Vector3(0.0, 14.0, 0.0))
	VfxManager.spawn(&"dust_cloud", p, Vector3.UP, 2.5)
	VfxManager.spawn(&"debris_dust", p, Vector3.UP, 2.0)
	_impact(a.id, p)
	brain.end_grab()


func _drop_point() -> Vector3:
	return monster.global_position + _forward() * (monster.stats.body_radius + MECH_RADIUS + 10.0)


# --- poses -------------------------------------------------------------------

## An attack's body motion (AttackMotion): its wound-up pose and its strike
## pose (the active window at `t` 0..1) blended by the curve weights for
## the brain's state, set exactly so the strike lands on the hit frame.
func _attack_pose(a: AttackStats, t: float) -> void:
	var b: MonsterBody = monster.body
	var w: Vector2 = AttackMotion.weights(brain.state, brain.state_time, brain.windup_time(), a.active, brain.recovery_time())
	var look: Vector3 = monster.look_target
	_pose(a, false, 0.0)
	var wound: PackedFloat32Array = b.act_target.duplicate()
	var wound_jaw: float = b.jaw_open
	b.act_target.fill(0.0)
	_pose(a, true, t)
	for i: int in b.act_target.size():
		b.act_target[i] = wound[i] * w.x + b.act_target[i] * w.y
	b.jaw_open = clampf(wound_jaw * w.x + b.jaw_open * w.y, 0.0, 1.0)
	if w.y <= 0.0:
		monster.look_target = look
	b.act_snap = true


## Body pose for an attack: windup (active = false, t 0..1) or active window.
func _pose(a: AttackStats, active: bool, t: float) -> void:
	var b: MonsterBody = monster.body
	var half: float = maxf(deg_to_rad(a.arc_deg) * 0.5, 0.01)
	var sweep: float = (lerpf(_sweep_from, _sweep_to, smoothstep(0.0, 1.0, t)) if active else _sweep_from) / half
	match a.pose:
		&"swipe":
			b.act_target[MonsterBody.Act.RAISE_L + _arm] = 0.6 if active else 1.0
			b.act_target[MonsterBody.Act.SWEEP_L + _arm] = sweep
			b.act_target[MonsterBody.Act.LUNGE] = 0.3 if active else 0.0
		&"thrash":
			b.act_target[MonsterBody.Act.THRASH] = sweep
			b.jaw_open = 0.6
			monster.look_target = monster.global_position + _forward().rotated(Vector3.UP, sweep * half) * 60.0 + Vector3(0.0, 25.0, 0.0)
		&"tail":
			b.act_target[MonsterBody.Act.TAIL] = sweep
		&"stomp":
			b.act_target[MonsterBody.Act.STOMP] = 0.0 if active else 1.0
			b.act_target[MonsterBody.Act.REAR] = 0.0 if active else 0.25
		&"spit":
			b.act_target[MonsterBody.Act.REAR] = 0.0 if active else 0.4
			b.act_target[MonsterBody.Act.LUNGE] = 0.8 if active else 0.0
			b.jaw_open = 1.0 if active else 0.4
		&"charge":
			b.act_target[MonsterBody.Act.LUNGE] = 1.0 if active else 0.6
			b.jaw_open = 0.3
		&"roar":
			b.act_target[MonsterBody.Act.REAR] = 0.9 if active else 0.6
			b.jaw_open = 1.0 if active else 0.3
		&"grab":
			b.act_target[MonsterBody.Act.RAISE_L + _arm] = 0.0 if active else 0.6
			b.act_target[MonsterBody.Act.REACH_L + _arm] = 1.0 if active else 0.0
			b.act_target[MonsterBody.Act.LUNGE] = 0.5 if active else 0.0
		&"beam":
			b.act_target[MonsterBody.Act.REAR] = 0.3 if active else 0.5
		&"breath":
			b.act_target[MonsterBody.Act.REAR] = 0.0 if active else 0.5
			b.act_target[MonsterBody.Act.LUNGE] = 0.6 if active else 0.0
			b.jaw_open = 1.0 if active else 0.2
		&"aura":
			b.act_target[MonsterBody.Act.REAR] = 0.2 if active else 0.7
			b.eye_flare = 1.0


func _telegraph_node(a: AttackStats) -> Node3D:
	var b: MonsterBody = monster.body
	match a.pose:
		&"swipe", &"grab":
			return b.hands[_arm]
		&"tail":
			return b.aim_nodes[&"tail"] as Node3D
		&"stomp":
			return b.ankles[1]
		&"beam":
			return b.aim_nodes[&"core"] as Node3D
	return b.head


# --- helpers -------------------------------------------------------------------

## Alternates arms while both are attached.
func _pick_arm() -> int:
	var l: bool = monster.model.alive(&"left_arm")
	var r: bool = monster.model.alive(&"right_arm")
	if l and r:
		return 1 - _arm
	return 0 if l else 1


func _is_contact(a: AttackStats) -> bool:
	return a.shape == AttackStats.Shape.ARC or a.shape == AttackStats.Shape.SWEEP or a.shape == AttackStats.Shape.GRAB


func _walk_speed() -> float:
	var ground: float = GameState.biome.move_mult(monster.global_position) if GameState.biome else 1.0
	var city := GameState.city as City
	if city and is_instance_valid(city):  # spec v2.3 5.3: rubble slows it a little
		var pool: DebrisPool = city.debris
		ground *= lerpf(1.0, pool.cfg.monster_slow, clampf(pool.depth_at(monster.global_position) / pool.cfg.full_slow_depth, 0.0, 1.0))
	return monster.stats.walk_speed * lerpf(1.0, monster.stats.limp_speed_mult, monster.model.limp()) * ground


func _turn_toward(dir: Vector3, rate_deg: float, delta: float) -> void:
	if Vector2(dir.x, dir.z).length_squared() < 0.0001:
		return
	var mult: float = lerpf(1.0, monster.stats.limp_speed_mult, monster.model.limp())
	monster.rotation.y = rotate_toward(monster.rotation.y, atan2(-dir.x, -dir.z), deg_to_rad(rate_deg) * mult * delta)


func _forward() -> Vector3:
	return _flat(-monster.global_basis.z).normalized()


## Flat direction to the target (the mech, or the building it is perched on).
func _to_mech() -> Vector3:
	return _flat(_target - monster.global_position).normalized()


## The mech's feet are low enough for blows and ground waves.
func _in_reach() -> bool:
	return _mech.global_position.y - monster.global_position.y <= monster.stats.reach_height


## The building or the rubble heap (DebrisPool) under the mech's feet, or
## null: what it last slid on (its capsule can rest on the rim of a hole dug
## under its centre, or wedged between two blocks: walls alone do not count),
## else a ray down from its centre.
func _perch() -> Node3D:
	for i: int in _mech.get_slide_collision_count():
		var k: KinematicCollision3D = _mech.get_slide_collision(i)
		if k.get_normal().y > 0.2 and (k.get_collider() is Building or k.get_collider() is DebrisPool):
			return k.get_collider() as Node3D
	var m: Vector3 = _mech.global_position
	var hit: Dictionary = _cast(m + Vector3.UP, m + Vector3.DOWN * 4.0, Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE)
	return hit.get("collider") as Node3D if not hit.is_empty() else null


## The live cell of b nearest p on the floors within `reach` m of the ground
## (what holds its body off counts, not only the foot of the wall), so the
## monster digs in once the near wall is gone; else b's footprint edge.
static func _nearest_on(b: Building, p: Vector3, reach: float) -> Vector3:
	var g: BuildingGrid = b.grid
	var local: Vector3 = b.to_local(p) * Vector3(1.0, 0.0, 1.0)
	var best := Vector3.INF
	for i: int in mini(maxi(ceili(reach / g.cell.y), 1), g.ny) * g.nx * g.nz:  # y-major
		if g.is_alive(i):
			var c: Vector3 = g.center(i) * Vector3(1.0, 0.0, 1.0)
			if c.distance_squared_to(local) < best.distance_squared_to(local):
				best = c
	if best == Vector3.INF:
		var half: Vector2 = b.footprint_size() * 0.5
		best = Vector3(clampf(local.x, -half.x, half.x), 0.0, clampf(local.z, -half.y, half.y))
	return b.to_global(best)


## The body ploughs through what it walks into (spec 8.4): spheres up the
## body, a little ahead, smash cells, cars and posts every CRUSH_TICK. A
## charge hits much harder.
func _crush(delta: float, move: Vector3) -> void:
	_crush_wait -= delta
	var flat := Vector3(move.x, 0.0, move.z)
	if _crush_wait > 0.0 or flat.length() < 1.0:
		return
	_crush_wait = CRUSH_TICK
	var s: MonsterStats = monster.stats
	var charging: bool = brain.state == MonsterBrain.State.ATTACK and brain.current != null and brain.current.shape == AttackStats.Shape.CHARGE
	var amount: float = s.charge_crush_damage if charging else s.walk_crush_damage
	var ahead: Vector3 = monster.global_position + flat.normalized() * s.crush_ahead
	for h: float in s.crush_heights:
		_smash(ahead + Vector3(0.0, h, 0.0), s.crush_radius, DamageInfo.Type.KINETIC, amount)


## Damage to buildings and props around `pos` (buildings apply their own
## falloff).
func _smash(pos: Vector3, radius: float, type: int, amount: float) -> void:
	if amount <= 0.0:
		return
	var info := DamageInfo.make(amount, type, pos, _forward(), monster)
	info.radius = radius
	Combat.explode(monster.get_world_3d().direct_space_state, pos, radius, info,
		Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS, false)
	var city := GameState.city as City
	if city and is_instance_valid(city):  # and it digs through the rubble there
		var rubble: RubbleConfig = city.debris.cfg
		city.debris.wake(pos, radius, minf(amount * rubble.blast_wake, rubble.blast_wake_max), rubble.wake_per_frame)


func _cast(from: Vector3, to: Vector3, mask: int, areas: bool = false) -> Dictionary:
	_ray.from = from
	_ray.to = to
	_ray.collision_mask = mask
	_ray.collide_with_areas = areas
	_ray.collide_with_bodies = true
	return monster.get_world_3d().direct_space_state.intersect_ray(_ray)


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func active_danger_zone() -> DangerZone:
	if monster == null or monster.dead or brain.current == null:
		return null
	if brain.state != MonsterBrain.State.TELEGRAPH and brain.state != MonsterBrain.State.ATTACK:
		return null
	var a: AttackStats = brain.current
	var progress: float = 1.0
	if brain.state == MonsterBrain.State.TELEGRAPH:
		progress = clampf(brain.state_time / maxf(brain.windup_time(), 0.01), 0.0, 1.0)
	var fwd: Vector3 = _forward() if brain.state == MonsterBrain.State.TELEGRAPH else _ref_fwd
	var tgt: Vector3 = _mech.global_position if _mech and is_instance_valid(_mech) else monster.global_position + fwd * a.reach
	if a.shape == AttackStats.Shape.PROJECTILE and _mech and is_instance_valid(_mech):
		var t_flight: float = clampf(monster.global_position.distance_to(tgt) / maxf(a.speed, 1.0), 0.8, 4.0)
		tgt += _flat(_mech.velocity) * t_flight
	return DangerZone.from_attack(a, monster.global_position, fwd, tgt, monster.stats.body_radius, progress)


func active_pools() -> Array[AcidPool]:
	var out: Array[AcidPool] = []
	for p: Variant in _pools:
		if is_instance_valid(p):
			out.append(p as AcidPool)
	return out


func telegraph_attack() -> AttackStats:
	if brain.state == MonsterBrain.State.TELEGRAPH or brain.state == MonsterBrain.State.ATTACK:
		return brain.current
	return null


func debug_line() -> String:
	var a: AttackStats = brain.current
	return "AI %s %.1fs  attack %s  planned %s  pressure %.2f  gap %.1f  dist %.0f m" % [
		MonsterBrain.State.keys()[brain.state], brain.state_time, String(a.id) if a else "-",
		String(brain.planned.id) if brain.planned else "-", brain.pressure, brain.gap, sense.distance]
