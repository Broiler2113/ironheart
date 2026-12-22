class_name BotPilot
extends Node
## Automated pilot for the playthrough tests (M11): fights the monster
## through the same MechInput a player fills, reading the fight state
## directly instead of the screen. It keeps a stand-off range, backs out of
## contact attacks, blocks ranged ones with the shield, boost-dodges rings
## and charges on the i-frames, mashes out of grabs, vents and repairs in
## lulls. It works the head, then the weaker leg to knock the monster down;
## a downed monster gets its limbs ripped off in grapples, and whenever it
## is off the monster's axis (flanking while the monster is down or busy)
## it strips the back plates (locked missiles dive onto them). In phase 4
## it finishes the monster with the pile bunker. With `idle` set it just
## stands there.

const PLATES: Array[StringName] = [&"plate_1", &"plate_2", &"plate_3", &"plate_4"]
const FRONT: Array[StringName] = [&"jaw", &"left_arm", &"right_arm", &"tail"]
const REPAIR_FIRST: Array[StringName] = [&"reactor", &"cockpit", &"torso", &"legs"]

var target: MechInput = null
var stats: MechStats = null
var idle: bool = false
## Stand-off distance, how close it goes to grapple or finish, and the
## radius it circles a downed monster at to reach the plates (for the 60 m
## monster; poll() scales them to the monster's size).
var standoff: float = 62.0
var close_in: float = 22.0
var flank_range: float = 45.0

var mech: Mech = null
var aim_part: StringName = &""

var _t: float = 0.0
var _rotary_hot: bool = false
var _venting: bool = false
var _next_press: float = 0.0
var _press_melee: bool = false
var _repair_step: int = 0
var _stuck: float = 0.0
var _side: float = 1.0
var _detour: float = 0.0
var _dodged: int = -1  ## brain.transitions of the attack already dodged
## A part it has fired at for STALE_TIME without taking a tenth of its HP
## off (out of sight, too small, regrowing) is skipped for SKIP_TIME.
const STALE_TIME: float = 12.0
const SKIP_TIME: float = 30.0
var _skip: Dictionary = {}  ## part -> time it may be aimed at again
var _aim_hp: float = 0.0
var _aim_since: float = 0.0
var _aim_point: Vector3 = Vector3.ZERO  ## where _aim pointed the guns (the part plus lead)
var _jet_t: float = 0.0  ## seconds of jets left before the air slam dive
var _next_slam: float = 0.0


func poll(delta: float) -> void:
	var c: MechInput = target
	c.clear_impulses()
	_t += delta
	mech = get_parent() as Mech
	var mon: Monster = GameState.monster as Monster
	if idle or mech == null or not GameState.in_fight():
		c.clear_all()
		return
	if mon == null or mon.dead:
		_poll_enemy_mechs(c, delta)
		return
	if mech.held_by:
		if _t >= _next_press:
			_next_press = _t + 0.09
			c.boost_pressed = true
		return
	if mech.grapple.active():
		_struggle(c)
		return
	if not mech.prompt.is_empty():
		if mech.prompt["action"] == &"alt_fire_left":
			c.alt_left_pressed = true
		else:
			c.melee_pressed = true
		_press_melee = false
		_next_press = _t + 0.2
		return
	var k: float = mon.stats.body_scale
	standoff = clampf(62.0 * k, 50.0, 62.0)  # nearer, a small monster is under the guns' lowest pitch
	flank_range = clampf(45.0 * k, 30.0, 45.0)
	close_in = mon.stats.body_radius + 13.0
	var brain: MonsterBrain = mon.ai.brain
	var to: Vector3 = _flat(mon.global_position - mech.global_position)
	var dist: float = to.length()
	var threat: AttackStats = brain.current if brain.state == MonsterBrain.State.TELEGRAPH or brain.state == MonsterBrain.State.ATTACK else null
	_choose_target(mon, dist)
	_aim(c, mon)
	_move(c, mon, brain, threat, to, dist, delta)
	_defend(c, mon, brain, threat, dist)
	_heat_and_repair(c, threat, dist)
	_weapons(c, mon, dist)
	_close(c, mon, dist, delta)


## V2.1 X7: no living monster — engage the nearest living enemy mech
## through the same MechInput (stand-off ~90 m, strafe, fire on target,
## shield up close, vent when hot).
func _poll_enemy_mechs(c: MechInput, delta: float) -> void:
	var foe: Mech = null
	var best: float = INF
	for n: Node3D in GameState.enemy_mechs:
		var m: Mech = n as Mech
		if m == null or not is_instance_valid(m) or m.destroyed or m.ejected:
			continue
		var d: float = mech.global_position.distance_squared_to(m.global_position)
		if d < best:
			best = d
			foe = m
	if foe == null:
		c.clear_all()
		return
	if mech.held_by or mech.grapple.active():
		c.clear_all()
		return
	var to: Vector3 = _flat(foe.global_position - mech.global_position)
	var dist: float = to.length()
	var dir: Vector3 = to / maxf(dist, 0.01)
	var lead: float = dist / maxf(mech.weapons.lead_speed(), 60.0)
	_aim_point = foe.global_position + Vector3(0.0, 14.0, 0.0) + foe.velocity * lead
	c.aim_target = _aim_point
	# Movement: hold ~90 m, circle the foe, flip side periodically.
	_detour -= delta
	if _detour <= 0.0:
		_detour = 3.0
		_side = -_side
	var tangent: Vector3 = dir.cross(Vector3.UP) * _side
	var fai: EnemyMechAI = foe.controller as EnemyMechAI
	var hold: float = 40.0 if fai != null and fai.def != null and (fai.def.is_siege or fai.def.is_sniper) else 90.0  # close on the long guns
	var want: Vector3 = dir * clampf((dist - hold) / 30.0, -1.0, 1.0) + tangent * 0.6
	c.strafe_mode = false
	c.turn = _turn_to(want if want.length_squared() > 0.01 else dir)
	c.move = clampf(want.length(), 0.0, 1.0)
	c.sprint = dist > 180.0
	# A telegraphed heavy shot (lock warning) about to fire: dash across its line.
	for n: Node3D in GameState.enemy_mechs:
		var m: Mech = n as Mech
		var ai: EnemyMechAI = m.controller as EnemyMechAI if m != null and is_instance_valid(m) and not m.destroyed else null
		if ai != null and ai.telegraphing and ai.telegraph_left < 0.2:
			_boost(c, _flat(m.global_position - mech.global_position).cross(Vector3.UP) * _side, -1)
			break
	# Heat.
	var h: float = mech.heat.fraction()
	if _venting:
		_venting = h > 0.2
	elif h > 0.75:
		_venting = true
	c.vent = _venting
	c.shield = not _venting and dist < 140.0 and h < 0.75
	# Weapons.
	if _rotary_hot:
		_rotary_hot = h > 0.45
	elif h > 0.78:
		_rotary_hot = true
	var on_target: bool = mech.aim_direction().angle_to(_aim_point - mech.aim_origin()) < deg_to_rad(5.0)
	c.fire_right = on_target and not _rotary_hot and not _venting and dist < 600.0
	var pl: ArmWeapon = mech.weapons.left
	c.fire_left = on_target and not _venting and h < 0.7 and pl != null and pl.cooldown <= 0.0 and pl.charge < 1.0


## Alternates melee and bunker presses during a grapple.
func _struggle(c: MechInput) -> void:
	if _t < _next_press:
		return
	_next_press = _t + 0.18
	_press_melee = not _press_melee
	if _press_melee:
		c.melee_pressed = true
	else:
		c.alt_left_pressed = true


# --- targeting -----------------------------------------------------------------

## Phase 4: the core. Down and close: a grapple part in reach. Off the
## monster's axis: the nearest back plate. Otherwise the head, then the
## weaker leg (to knock it down for grapples and plates), the core once
## half exposed, the remaining limbs, the core, the legs.
func _choose_target(mon: Monster, dist: float) -> void:
	var m: MonsterDamageModel = mon.model
	var want: StringName = &""
	if m.phase >= m.stats.final_phase():
		want = &"core"
	elif m.is_down() and dist < close_in + 20.0:
		for id: StringName in Mech.GRAPPLE_PARTS:
			if m.alive(id) and mech.part_in_reach(id):
				want = id
				break
	if want == &"" and _plates_left(m) and _off_axis(mon) >= (40.0 if m.is_collapsed() else 60.0):
		want = _nearest(mon, PLATES)
	if want == &"" and m.alive(&"head") and _ok(&"head"):
		want = &"head"
	if want == &"" and not m.is_down() and (_plates_left(m) or _grapple_worth(mon)) and _ok(_weaker_leg(m)):
		want = _weaker_leg(m)
	if want == &"" and float(m.hp[&"core"]) > 1.0 and m.core_mult() >= 0.6:
		want = &"core"
	if want == &"":
		want = _nearest(mon, FRONT)
	if want == &"" and float(m.hp[&"core"]) > 1.0:
		want = &"core"
	if want == &"":
		want = _weaker_leg(m)
	if want != aim_part or float(m.hp[want]) < _aim_hp - 0.1 * float(m.max_hp[want]):
		_aim_hp = float(m.hp[want])
		_aim_since = _t
	elif _t - _aim_since > STALE_TIME and want != &"core":
		_skip[want] = _t + SKIP_TIME
	aim_part = want


func _ok(id: StringName) -> bool:
	return _t >= float(_skip.get(id, 0.0))


func _plates_left(m: MonsterDamageModel) -> bool:
	return m.broken_plates() < PLATES.size()


func _weaker_leg(m: MonsterDamageModel) -> StringName:
	return &"left_leg" if m.fraction(&"left_leg") <= m.fraction(&"right_leg") else &"right_leg"


func _nearest(mon: Monster, ids: Array[StringName]) -> StringName:
	var best: StringName = &""
	var best_d: float = INF
	for id: StringName in ids:
		if not mon.model.alive(id) or not mon.model.has_part(id):
			continue
		var d: float = mon.part_node(id).global_position.distance_to(mech.aim_origin())
		if d < best_d:
			best_d = d
			best = id
	return best


## Degrees between the monster's facing and the direction to the mech.
func _off_axis(mon: Monster) -> float:
	var fwd: Vector3 = _flat(-mon.global_basis.z).normalized()
	return rad_to_deg(fwd.angle_to(_flat(mech.global_position - mon.global_position).normalized()))


func _aim(c: MechInput, mon: Monster) -> void:
	var node: Node3D = mon.part_node(aim_part)
	if node == null:
		return
	# Lead the shot's intercept plus the torso's lag (torso_response seconds
	# behind a target moving across the view).
	_aim_point = MechWeapons.intercept(mech.aim_origin(), mech.velocity, node.global_position, mon.velocity,
		mech.weapons.lead_speed()) + mon.velocity * mech.stats.torso_response
	c.aim_target = _aim_point
	# Steer the mech's own target selection (missile lock, grapple prompt).
	if mech.target_id != aim_part and not mech.integrity.menu_open and int(_t * 10.0) % 2 == 0:
		c.cycle_target = 1


# --- movement ------------------------------------------------------------------

## Away from intact hazards (fuel tanks, pumps, transformers) whose blast
## would reach the mech: stepping on one sets off the chain.
func _hazard_push(p: Vector3) -> Vector3:
	var city := GameState.city as City
	if city == null or not is_instance_valid(city):
		return Vector3.ZERO
	var push := Vector3.ZERO
	for h: Prop in city.prop_field.hazards:
		if h.broken:
			continue
		var away: Vector3 = _flat(p - h.global_position)
		var reach: float = h.stats.blast_radius + 12.0
		if away.length() < reach:
			push += away.normalized() * (1.0 - away.length() / reach) * 2.0
	return push


func _move(c: MechInput, mon: Monster, brain: MonsterBrain, threat: AttackStats, to: Vector3, dist: float, delta: float) -> void:
	var m: MonsterDamageModel = mon.model
	var dir: Vector3 = to / maxf(dist, 0.01)
	var tangent: Vector3 = dir.cross(Vector3.UP) * _side
	var want := Vector3.ZERO
	var range_want: float = standoff
	var rush: bool = m.finishable() or (m.is_down() and _grapple_worth(mon))
	if rush:
		range_want = close_in
	elif m.is_collapsed() and _plates_left(m):
		range_want = flank_range
	if threat and _is_contact(threat) and dist < threat.reach + 14.0:
		want = -dir
	else:
		# Ease into the range: full speed 25 m out, slowing to a stop on it.
		want = dir * clampf((dist - range_want) / 25.0, -1.0, 1.0)
	# Flank while it cannot turn: down, mid-attack or recovering.
	var busy: bool = m.is_down() or brain.state == MonsterBrain.State.ATTACK or brain.state == MonsterBrain.State.RECOVER
	if busy and not rush and _plates_left(m) and _off_axis(mon) < 110.0:
		want += tangent * 1.5
	# Keep off the arena walls.
	var p: Vector3 = mech.global_position
	if absf(p.x) > GameState.map_half - 50.0 or absf(p.z) > GameState.map_half - 50.0:
		want += _flat(-p).normalized() * 1.2
	want += _hazard_push(p)
	if _detour > 0.0:
		_detour -= delta
		want = tangent + want * 0.3
	if want.length_squared() < 0.01:
		c.move = 0.0
		c.turn = _turn_to(dir)
		return
	var pace: float = minf(want.length(), 1.0)
	want = want.normalized()
	var fwd := Vector3(-sin(mech.legs_heading), 0.0, -cos(mech.legs_heading))
	var back: bool = fwd.dot(want) < -0.2
	c.turn = _turn_to(-want if back else want)
	c.move = (-1.0 if back else 1.0) * clampf(absf(fwd.dot(want)) * 1.6 - 0.4, 0.0, 1.0) * pace
	# Rush a downed monster on dashes while nothing is coming.
	if rush and dist > range_want + 40.0 and threat == null and mech.boost.charges >= 2:
		_boost(c, want, -1)
	# Stuck on a building: swing round it for a while.
	if absf(c.move) > 0.5 and absf(mech.speed) < 1.0 and not mech.boost.is_active():
		_stuck += delta
		if _stuck > 1.2:
			_stuck = 0.0
			_side = -_side
			_detour = 3.0
	else:
		_stuck = 0.0


func _grapple_worth(mon: Monster) -> bool:
	for id: StringName in Mech.GRAPPLE_PARTS:
		if mon.model.alive(id) and mon.model.has_part(id) and not MonsterDamageModel.LEGS.has(id):
			return true
	return false


## Leg turn input toward a world direction.
func _turn_to(want: Vector3) -> float:
	var h: float = atan2(-want.x, -want.z)
	return clampf(-wrapf(h - mech.legs_heading, -PI, PI) * 3.0, -1.0, 1.0)


# --- defence ------------------------------------------------------------------

## Shield against what it covers; boost so the hit lands on the boost
## (ground hits) or its i-frames: rings as their front arrives, charges
## just before contact, contact attacks by backing out of reach.
func _defend(c: MechInput, mon: Monster, brain: MonsterBrain, threat: AttackStats, dist: float) -> void:
	var away: Vector3 = -_flat(mon.global_position - mech.global_position)
	for ring: Dictionary in mon.ai._rings:
		var a: AttackStats = ring["attack"]
		var d: float = _flat(mech.global_position - (ring["center"] as Vector3)).length() - MonsterAI.MECH_RADIUS
		var eta: float = (d - float(ring["r"])) / a.speed
		if not bool(ring["hit"]) and d < a.reach and eta >= 0.0 and eta < 0.1:
			_boost(c, away.cross(Vector3.UP) * _side, -1)
	if threat == null:
		return
	var attacking: bool = brain.state == MonsterBrain.State.ATTACK
	match threat.shape:
		AttackStats.Shape.PROJECTILE, AttackStats.Shape.BEAM:
			c.shield = true
		AttackStats.Shape.RING:
			c.shield = dist < threat.reach + 12.0
		AttackStats.Shape.CHARGE:
			c.shield = dist < 80.0
			if attacking:
				var closing: float = maxf(_flat(mon.velocity).dot(away.normalized()), 1.0)
				var eta: float = (dist - (mon.stats.body_radius + MonsterAI.MECH_RADIUS + 6.0)) / closing
				if eta < 0.1 and eta > -0.05 and _dodged != brain.transitions:
					_boost(c, away.cross(Vector3.UP) * _side, brain.transitions)
		_:
			if dist < threat.reach + 12.0:
				c.shield = true
				if attacking and dist < threat.reach + 4.0 and _dodged != brain.transitions:
					_boost(c, away, brain.transitions)


## Boosts along a world direction (the mech boosts relative to its torso).
## `attack` marks the attack dodged (brain.transitions), -1 for none.
func _boost(c: MechInput, world_dir: Vector3, attack: int) -> void:
	if not mech.boost.can_boost() or not mech.boost_enabled():
		return
	if attack >= 0:
		_dodged = attack
	var yaw: float = mech.torso_world_yaw()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var d: Vector3 = world_dir.normalized()
	c.move = fwd.dot(d)
	c.turn = right.dot(d)
	c.boost_pressed = true


# --- heat, repair, weapons -------------------------------------------------------

func _heat_and_repair(c: MechInput, threat: AttackStats, dist: float) -> void:
	var h: float = mech.heat.fraction()
	var calm: bool = threat == null or dist > threat.reach + 40.0
	if _venting:
		_venting = h > 0.2 and calm
	elif h > 0.72 and calm:
		_venting = true
	c.vent = _venting
	if c.vent:
		c.shield = false
	var integrity: MechIntegrity = mech.integrity
	if integrity.repairing != &"" or integrity.charges <= 0 or not calm:
		_repair_step = 0
		return
	if _repair_step == 1:
		c.repair_pressed = true
		_repair_step = 0
		return
	for comp: StringName in integrity.ids:
		var limit: float = 0.45 if REPAIR_FIRST.has(comp) else 0.25
		if integrity.fraction(comp) < limit and integrity.can_repair(comp):  # a destroyed one repairs too
			c.repair_pressed = true
			_repair_step = 1
			return


func _weapons(c: MechInput, mon: Monster, dist: float) -> void:
	var w: MechWeapons = mech.weapons
	var h: float = mech.heat.fraction()
	var node: Node3D = mon.part_node(aim_part)
	var on_target: bool = node != null and mech.aim_direction().angle_to(_aim_point - mech.aim_origin()) < deg_to_rad(4.0)
	if _rotary_hot:
		_rotary_hot = h > 0.45
	elif h > 0.78:
		_rotary_hot = true
	c.fire_right = on_target and not _rotary_hot and not _venting and dist < 700.0
	# Plasma: charge to full, release.
	var pl: ArmWeapon = w.left
	c.fire_left = on_target and not _venting and h < 0.7 and pl.cooldown <= 0.0 and pl.charge < 1.0
	# Missiles: a full salvo once locked onto the chosen part.
	c.shoulder_pressed = w.lock.is_locked() and w.salvo >= w.missiles.salvo_max and w.ammo >= float(w.missiles.salvo_max) \
		and mech.target_id == aim_part and not _venting and h < 0.85
	# Fists on a downed monster in reach.
	if mon.model.is_down() and dist < 32.0 and _t >= _next_press:
		_next_press = _t + 0.35
		c.melee_pressed = true


## A monster under the guns' lowest pitch (a small one up close): fists in
## reach and an air slam (jets up, then the slide button dives) near it.
func _close(c: MechInput, mon: Monster, dist: float, delta: float) -> void:
	c.jets = false
	if _jet_t > 0.0:
		_jet_t -= delta
		c.jets = _jet_t > 0.0
		c.slide_pressed = _jet_t <= 0.0
		return
	var node: Node3D = mon.part_node(aim_part)
	if node == null or mon.model.is_down():
		return
	var to: Vector3 = node.global_position - mech.aim_origin()
	if atan2(to.y, Vector2(to.x, to.z).length()) > mech.torso.pitch_min + deg_to_rad(3.0):
		return
	if dist < mech.stats.slam_radius * 0.7 and _t >= _next_slam and mech.is_on_floor() and mech.boost_enabled():
		_next_slam = _t + mech.stats.slam_cooldown + 1.0
		_jet_t = 0.5
		c.jets = true
	elif dist < 20.0 and _t >= _next_press:
		_next_press = _t + 0.35
		c.melee_pressed = true


static func _is_contact(a: AttackStats) -> bool:
	return a.shape == AttackStats.Shape.ARC or a.shape == AttackStats.Shape.SWEEP or a.shape == AttackStats.Shape.GRAB


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
