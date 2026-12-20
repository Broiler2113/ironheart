class_name EnemyMechAI
extends Node
## Utility-based AI controller for enemy mechs (spec v2.1 3.4, 3.5, 3.8, 3.9).
## Plugs directly into Mech.set_controller() via `target: MechInput`, `stats`,
## and `poll(delta)` so enemy mechs obey the exact same movement, heat, power,
## weight, ammo, and hitbox rules as the player.
##
## Fairness constraints enforced:
## - Minimum reaction_time floor (>= 0.25 s) before dodging or reacting to player fire.
## - Bounded aim error scaled by PilotProfile tier and distance.
## - LOS raycast blocked by terrain/buildings; fog/smoke/ECM reduce perception range.
## - All dangerous actions (missiles, sniper, charge, Veteran+ support) are telegraphed.

enum State {
	APPROACH,
	STRAFE,
	TAKE_COVER,
	FLANK,
	RETREAT,
	REPOSITION,
	FOCUS_SUPPORT,
	EVADE,
	USE_ABILITY,
	RELOAD_VENT,
	DISABLED,
	EJECT,
}

const EVAL_INTERVAL_NEAR: float = 0.14
const EVAL_INTERVAL_FAR: float = 0.45
const FAR_SIM_DIST: float = 350.0
const JAMMER_RANGE: float = 260.0
const REPAIR_RANGE: float = 95.0

var target: MechInput = null
var stats: MechStats = null
var mech: Mech = null
var def: EnemyMechDef = null
var profile: PilotProfile = null
var opponent: Node3D = null  ## Defaults to GameState.mech (player); overridable for bot-vs-bot tests!
var squad: Array[Mech] = []
var state: int = State.APPROACH
var has_los: bool = false
var telegraphing: bool = false
var telegraph_left: float = 0.0
var telegraph_kind: StringName = &""
var support_used: bool = false
var is_rival: bool = false
## Optional mission site objective (Raid Defence): advance toward goal when player is beyond goal_engage.
var goal: Vector3 = Vector3.INF
var goal_engage: float = 0.0
var last_aim_error_deg: float = 0.0
var _fire_clock: float = 0.0
var reaction_timer: float = 0.0

var _eval_wait: float = 0.0
var _strafe_dir: float = 1.0
var _strafe_flip_t: float = 2.0
var _aim_offset := Vector2.ZERO
var _aim_jitter_t: float = 0.0
var _prev_opp_pos: Vector3 = Vector3.INF
var _opp_vel: Vector3 = Vector3.ZERO
var _evade_left: float = 0.0
var _pending_evade: bool = false
var _repair_tick: float = 0.0
var _laser_mesh: MeshInstance3D = null
var _rng := RandomNumberGenerator.new()
var _ray := PhysicsRayQueryParameters3D.new()


func setup(p_mech: Mech, p_def: EnemyMechDef, p_profile: PilotProfile, p_seed: int,
		p_opponent: Node3D = null, p_rival: bool = false) -> void:
	mech = p_mech
	def = p_def
	profile = p_profile if p_profile != null else PilotProfile.new()
	opponent = p_opponent
	is_rival = p_rival
	_rng.seed = p_seed
	_strafe_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_fire_clock = _rng.randf() * PilotProfile.FIRE_CYCLE  # lance mates out of step
	reaction_timer = profile.effective_reaction_time()
	_ray.collide_with_bodies = true
	_ray.collide_with_areas = false
	_ray.collision_mask = Layers.WORLD | Layers.BUILDINGS
	if def and def.is_sniper and mech and mech.is_inside_tree():
		_build_sniper_laser()


func _build_sniper_laser() -> void:
	if _laser_mesh != null:
		return
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.14
	cyl.bottom_radius = 0.14
	cyl.height = 1.0
	var mat := MeshUtil.mat(Color(1.0, 0.15, 0.1, 0.8), 0.3, 0.0, Color(1.0, 0.15, 0.1), 5.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_laser_mesh = MeshInstance3D.new()
	_laser_mesh.name = "SniperLaser"
	_laser_mesh.mesh = cyl
	_laser_mesh.material_override = mat
	_laser_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_laser_mesh.top_level = true
	_laser_mesh.visible = false
	add_child(_laser_mesh)


func poll(delta: float) -> void:
	if target == null:
		return
	target.clear_all()
	if mech == null or mech.destroyed or mech.ejected:
		_stop_telegraph()
		return
	var opp: Node3D = opponent if opponent and is_instance_valid(opponent) else GameState.mech
	if opp == null or not is_instance_valid(opp):
		_stop_telegraph()
		return
	if opp.get("destroyed"):
		_stop_telegraph()
		return

	# Track opponent velocity for lead calculation.
	var opp_pos: Vector3 = opp.global_position
	if _prev_opp_pos.is_finite() and delta > 0.0:
		_opp_vel = _opp_vel.lerp((opp_pos - _prev_opp_pos) / delta, 0.25)
	_prev_opp_pos = opp_pos

	var to_opp: Vector3 = opp_pos - mech.global_position
	var flat_dist: float = Vector2(to_opp.x, to_opp.z).length()

	# Time-sliced utility decision update (slower when distant > 350 m).
	_eval_wait -= delta
	if _eval_wait <= 0.0:
		_eval_wait = EVAL_INTERVAL_FAR if flat_dist > FAR_SIM_DIST else EVAL_INTERVAL_NEAR
		has_los = _check_perception(opp, flat_dist)
		_evaluate_state(opp, flat_dist)

	# Reaction timer enforces fairness floor (>= 0.25 s) before evading incoming danger.
	if _pending_evade:
		reaction_timer -= delta
		if reaction_timer <= 0.0:
			_pending_evade = false
			_evade_left = 0.65
			state = State.EVADE

	_update_archetype_roles(delta, opp, flat_dist)
	_execute_state(delta, opp, flat_dist)


## Notifies this AI that the player fired or locked onto it; schedules a fair
## delayed dodge reaction respecting profile.effective_reaction_time() >= 0.25 s.
func notify_incoming_threat() -> void:
	if profile == null or _pending_evade or _evade_left > 0.0:
		return
	if _rng.randf() < profile.evade_skill:
		_pending_evade = true
		reaction_timer = profile.effective_reaction_time()


func _check_perception(opp: Node3D, flat_dist: float) -> bool:
	var vis_range: float = WeatherManager.lock_range() if WeatherManager.table else 600.0
	if mech.stats and mech.stats.thermal > 0.0:
		vis_range = 750.0
	vis_range += mech.stats.lock_range_bonus if mech.stats else 0.0
	if flat_dist > vis_range:
		return false
	var city: City = GameState.city as City
	if city and city.smoke and (mech.stats == null or mech.stats.thermal <= 0.0):
		if city.smoke_between(mech.global_position, opp.global_position) > 0.75:
			return false
	if not mech.is_inside_tree():
		return true
	var from: Vector3 = mech.aim_origin()
	var to: Vector3 = opp.global_position + Vector3(0.0, 14.0, 0.0)
	_ray.from = from
	_ray.to = to
	var hit: Dictionary = mech.get_world_3d().direct_space_state.intersect_ray(_ray)
	return hit.is_empty()


func _evaluate_state(_opp: Node3D, flat_dist: float) -> void:
	var struct_frac: float = mech.integrity.structure / maxf(mech.stats.structure_max, 1.0)
	# Eject check (Veteran/Ace non-Rival at low structure).
	if profile.can_eject and not is_rival and struct_frac <= profile.eject_structure_frac:
		state = State.EJECT
		return
	# Legs destroyed -> Disabled crawl state (or eject if low courage).
	if mech.integrity.destroyed(&"legs"):
		if profile.can_eject and not is_rival and profile.courage < 0.55 and struct_frac < 0.45:
			state = State.EJECT
		else:
			state = State.DISABLED
		return
	# Heat management: obey same heat rules as player.
	if mech.heat.is_overheated() or mech.heat.fraction() > 0.85:
		state = State.RELOAD_VENT
		return
	if _evade_left > 0.0:
		state = State.EVADE
		return

	# Repair support focuses damaged squadmates first.
	if def and def.is_repair_support and _find_damaged_ally() != null:
		state = State.FOCUS_SUPPORT
		return

	# Utility scoring across tactical states.
	var r_min: float = def.preferred_range_min if def else 70.0
	var r_max: float = def.preferred_range_max if def else 170.0
	var scores: Dictionary = {
		State.APPROACH: (1.0 if flat_dist > r_max else 0.15) + profile.aggression * 0.35 + (0.45 if not has_los else 0.0),
		State.STRAFE: 0.75 if (flat_dist >= r_min and flat_dist <= r_max and has_los) else 0.2,
		State.FLANK: (0.4 + profile.coordination * 0.55) if has_los and flat_dist < r_max * 1.2 else 0.1,
		State.RETREAT: (1.1 - profile.courage * 0.5) if (flat_dist < r_min * 0.8 or struct_frac < 0.35) else 0.05,
		State.TAKE_COVER: (profile.cover_use * 0.9) if (struct_frac < 0.5 or mech.heat.fraction() > 0.65) else 0.05,
		State.REPOSITION: 0.65 if (def and def.is_sniper and flat_dist < r_min) else 0.15,
		State.USE_ABILITY: (profile.ability_use * 0.95) if (profile.can_use_support and not support_used and flat_dist < 300.0 and has_los) else 0.0,
	}
	var best_s: int = State.STRAFE
	var best_v: float = -1.0
	for k: int in scores:
		var v: float = float(scores[k])
		if v > best_v:
			best_v = v
			best_s = k
	state = best_s


func _execute_state(delta: float, opp: Node3D, flat_dist: float) -> void:
	if state == State.EJECT:
		_stop_telegraph()
		mech.eject()
		return

	_strafe_flip_t -= delta
	if _strafe_flip_t <= 0.0:
		_strafe_flip_t = _rng.randf_range(1.6, 3.4)
		_strafe_dir = -_strafe_dir

	# Update bounded aim scatter.
	_aim_jitter_t -= delta
	last_aim_error_deg = profile.effective_aim_error_deg(flat_dist)
	if _aim_jitter_t <= 0.0:
		_aim_jitter_t = _rng.randf_range(0.35, 0.75)
		var err_rad: float = deg_to_rad(last_aim_error_deg)
		var ang: float = _rng.randf() * TAU
		var mag: float = _rng.randf_range(0.45, 1.0) * err_rad
		_aim_offset = Vector2(cos(ang), sin(ang)) * mag

	var aim_pos: Vector3 = _compute_fair_aim_point(opp, flat_dist)
	target.aim_target = aim_pos
	target.strafe_mode = true

	# Movement by state (Raid Defence raiders advance on the site if player is outside goal_engage).
	var raiding_site: bool = goal.is_finite() and goal_engage > 0.0 and flat_dist > goal_engage and state != State.DISABLED
	var move_target: Vector3 = goal if raiding_site else opp.global_position
	var to_move := Vector3(move_target.x - mech.global_position.x, 0.0, move_target.z - mech.global_position.z)
	var desired_yaw: float = atan2(-to_move.x, -to_move.z) if to_move.length_squared() > 0.1 else mech.legs_heading
	var yaw_err: float = wrapf(desired_yaw - mech.legs_heading, -PI, PI)
	target.turn = clampf(-yaw_err * 2.0, -1.0, 1.0)
	if raiding_site:
		target.move = 1.0
		target.sprint = to_move.length() > 60.0
		target.strafe = _strafe_dir * 0.2
		if has_los and flat_dist < 240.0:
			_update_firing(delta, opp, flat_dist)
		return

	match state:
		State.APPROACH:
			target.move = 1.0
			target.sprint = flat_dist > (def.preferred_range_max if def else 160.0) * 1.15
			target.strafe = _strafe_dir * 0.25
		State.STRAFE:
			target.move = 0.2 if flat_dist > (def.preferred_range_min if def else 70.0) else -0.25
			target.strafe = _strafe_dir
		State.FLANK:
			target.move = 0.65
			target.strafe = _strafe_dir
			target.sprint = true
		State.RETREAT, State.REPOSITION:
			target.move = -0.85
			target.strafe = _strafe_dir * 0.7
			if profile.ability_use > 0.4 and mech.boost.charges > 0 and flat_dist < 85.0:
				target.boost_pressed = true
		State.TAKE_COVER:
			target.move = -0.45
			target.strafe = _strafe_dir * 0.9
			if def and def.uses_shield and not mech.shield.is_broken():
				target.shield = true
		State.EVADE:
			_evade_left = maxf(_evade_left - delta, 0.0)
			target.strafe = _strafe_dir
			target.move = -0.3
			if mech.boost.charges > 0:
				target.boost_pressed = true
			elif mech.jets.fuel > 0.35 and profile.ability_use > 0.35:
				target.jets = true
		State.RELOAD_VENT:
			target.vent = true
			target.move = -0.4
			target.strafe = _strafe_dir * 0.5
			_stop_telegraph()
			return
		State.DISABLED:
			target.move = 0.0
			target.strafe = 0.0
		State.FOCUS_SUPPORT:
			var ally: Mech = _find_damaged_ally()
			if ally:
				var ad: float = mech.global_position.distance_to(ally.global_position)
				if ad > REPAIR_RANGE * 0.75:
					target.move = 0.8
				else:
					target.strafe = _strafe_dir * 0.3
		State.USE_ABILITY:
			_trigger_telegraphed_support(opp)

	if def and def.uses_shield and flat_dist < 140.0 and not mech.shield.is_broken() and mech.heat.fraction() < 0.75:
		target.shield = true

	# Firing & mandatory telegraph for dangerous actions (sniper / charge / missiles).
	_update_firing(delta, opp, flat_dist)


func _compute_fair_aim_point(opp: Node3D, flat_dist: float) -> Vector3:
	var center: Vector3 = opp.global_position + Vector3(0.0, 14.0, 0.0)
	var proj_spd: float = mech.weapons.lead_speed() if mech.weapons else 240.0
	var lead_t: float = clampf(flat_dist / maxf(proj_spd, 60.0), 0.0, 2.0) * profile.lead_skill
	var pred: Vector3 = center + _opp_vel * lead_t
	var dist_v: Vector3 = pred - mech.aim_origin()
	var d: float = maxf(dist_v.length(), 10.0)
	var fwd: Vector3 = dist_v / d
	var right: Vector3 = fwd.cross(Vector3.UP)
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	right = right.normalized()
	var up: Vector3 = right.cross(fwd).normalized()
	return pred + (right * _aim_offset.x + up * _aim_offset.y) * d


func _update_firing(delta: float, opp: Node3D, flat_dist: float) -> void:
	if not has_los or mech.weapons_locked():
		_stop_telegraph()
		return
	var right_w: ArmWeapon = mech.weapons.right if mech.weapons else null
	var left_w: ArmWeapon = mech.weapons.left if mech.weapons else null
	var dangerous: bool = (def != null and (def.is_sniper or def.is_siege)) or \
		(right_w != null and right_w.stats.behavior == WeaponStats.Behavior.CHARGE)

	if dangerous:
		if not telegraphing:
			telegraphing = true
			telegraph_kind = &"sniper" if (def and def.is_sniper) else &"heavy"
			telegraph_left = maxf(profile.telegraph_duration, 0.8)
			Events.enemy_lock_warning.emit(true, mech.global_position)
		telegraph_left -= delta
		_update_sniper_laser(opp)
		if telegraph_left > 0.0:
			return
		# Telegraph complete -> fire the telegraphed shot and reset.
		target.fire_right = true
		if left_w and left_w.stats.behavior != WeaponStats.Behavior.CHARGE:
			target.fire_left = true
		if mech.weapons and mech.weapons.ammo >= 1.0 and flat_dist > 70.0:
			target.shoulder_pressed = true
		_stop_telegraph()
		return

	# Normal weapons fire while in range, heat allows and the pilot's trigger
	# discipline (fire_duty of every FIRE_CYCLE) has the trigger held.
	_fire_clock += delta
	var held: bool = fposmod(_fire_clock, PilotProfile.FIRE_CYCLE) < profile.fire_duty * PilotProfile.FIRE_CYCLE
	var max_r: float = (def.preferred_range_max if def else 180.0) * 1.45
	if flat_dist <= max_r and mech.heat.fraction() < 0.8 and held:
		target.fire_right = true
		target.fire_left = true
		# Missiles always telegraph via enemy_lock_warning before firing.
		if mech.weapons and mech.weapons.ammo >= 2.0 and flat_dist > 90.0:
			if not telegraphing:
				telegraphing = true
				telegraph_kind = &"missile"
				telegraph_left = maxf(profile.telegraph_duration, 0.8)
				Events.enemy_lock_warning.emit(true, mech.global_position)
			else:
				telegraph_left -= delta
				if telegraph_left <= 0.0:
					target.shoulder_pressed = true
					_stop_telegraph()
	else:
		_stop_telegraph()


func _update_sniper_laser(opp: Node3D) -> void:
	if _laser_mesh == null or not is_instance_valid(_laser_mesh):
		return
	var from: Vector3 = mech.aim_origin()
	var to: Vector3 = opp.global_position + Vector3(0.0, 14.0, 0.0)
	var mid: Vector3 = (from + to) * 0.5
	var span: float = maxf(from.distance_to(to), 1.0)
	_laser_mesh.visible = true
	_laser_mesh.global_position = mid
	_laser_mesh.look_at(to, Vector3.UP)
	_laser_mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	_laser_mesh.scale = Vector3(1.0, span, 1.0)


func _stop_telegraph() -> void:
	if telegraphing:
		telegraphing = false
		telegraph_left = 0.0
		telegraph_kind = &""
		Events.enemy_lock_warning.emit(false, Vector3.ZERO)
	if _laser_mesh and is_instance_valid(_laser_mesh):
		_laser_mesh.visible = false


func _update_archetype_roles(delta: float, opp: Node3D, flat_dist: float) -> void:
	if def == null:
		return
	# Jammer degrades player HUD frames & lock-on when within ECM radius (spec v2.1 3.3, 3.8).
	if def.is_jammer and flat_dist < JAMMER_RANGE and opp == GameState.mech:
		var player_mech: Mech = opp as Mech
		if player_mech and player_mech.cockpit and player_mech.cockpit.glass_hud:
			var strength: float = clampf(1.0 - flat_dist / JAMMER_RANGE, 0.25, 0.92)
			player_mech.cockpit.glass_hud.ecm_level = maxf(player_mech.cockpit.glass_hud.ecm_level, strength)
	# Repair support patches damaged squadmates within repair reach.
	if def.is_repair_support:
		_repair_tick -= delta
		if _repair_tick <= 0.0:
			_repair_tick = 0.5
			var ally: Mech = _find_damaged_ally()
			if ally and mech.global_position.distance_to(ally.global_position) <= REPAIR_RANGE:
				ally.integrity.regen(18.0)


func _find_damaged_ally() -> Mech:
	var worst: Mech = null
	var worst_frac: float = 0.92
	for ally: Mech in squad:
		if not is_instance_valid(ally) or ally == mech or ally.destroyed or ally.ejected:
			continue
		var frac: float = ally.integrity.structure / maxf(ally.stats.structure_max, 1.0)
		if frac < worst_frac:
			worst_frac = frac
			worst = ally
	return worst


func _trigger_telegraphed_support(opp: Node3D) -> void:
	if support_used or not profile.can_use_support:
		return
	support_used = true
	var tgt: Vector3 = opp.global_position
	Events.monster_telegraph.emit(&"enemy_barrage", tgt)
	Events.comms.emit("WARNING: Hostile lance calling tactical smoke / strike!", 2.5)
	if opp == GameState.mech:
		var pm: Mech = opp as Mech
		if pm and pm.cockpit and pm.cockpit.glass_hud:
			pm.cockpit.glass_hud.smoke_level = maxf(pm.cockpit.glass_hud.smoke_level, 0.75)
