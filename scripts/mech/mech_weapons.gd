class_name MechWeapons
extends RefCounted
## The mech's weapons. Rotary cannon (right arm): spin-up, growing spread,
## heat. Missile pods (shoulders): hold to lock the targeted part, salvo
## grows from salvo_min to salvo_max while held locked, release to fire
## arcing homing missiles. Plasma cannon (left arm): hold to charge, release
## to fire. Pile bunker (left arm): windup then a heavy short-range strike.
## Weapons power scales fire rate, charge speed and heat generation.

enum MeleeState { IDLE, WINDUP, RECOVER }

var mech: Mech = null
var rotary: WeaponStats
var missiles: WeaponStats
var plasma: WeaponStats
var melee: WeaponStats
var lock := LockOn.new()
var aim_point: Vector3 = Vector3.ZERO
## Monster part under the crosshair (from the aim ray), or &"".
var aim_part: StringName = &""

var spin: float = 0.0
var spread_deg: float = 0.0
var firing_rotary: bool = false
var ammo: float = 0.0
var salvo: int = 0
var charge: float = 0.0
var plasma_cooldown: float = 0.0
var melee_state: int = MeleeState.IDLE
var melee_cooldown: float = 0.0
## Optional callback(melee_pressed) -> bool; returning true consumes the
## press (grapple / finisher prompts).
var melee_override: Callable = Callable()

var _shot_accum: float = 0.0
var _barrel_angle: float = 0.0
var _salvo_hold: float = 0.0
var _was_holding_missiles: bool = false
var _launch_queue: int = 0
var _launch_timer: float = 0.0
var _launch_target: Node3D = null
var _launch_port: int = 0
var _charging: bool = false
var _melee_timer: float = 0.0
var _casing_timer: float = 0.0
var _ray := PhysicsRayQueryParameters3D.new()


func setup(m: Mech) -> void:
	mech = m
	rotary = load("res://data/mech/weapon_stats_rotary.tres") as WeaponStats
	missiles = load("res://data/mech/weapon_stats_missiles.tres") as WeaponStats
	plasma = load("res://data/mech/weapon_stats_plasma.tres") as WeaponStats
	melee = load("res://data/mech/weapon_stats_melee.tres") as WeaponStats
	ammo = float(missiles.ammo_max)
	salvo = missiles.salvo_min
	spread_deg = rotary.spread_min_deg
	_ray.collision_mask = Layers.PLAYER_SHOTS
	_ray.collide_with_areas = true


func projectiles() -> ProjectileManager:
	return GameState.projectiles


func update(delta: float, can_fire: bool) -> void:
	var inp: MechInput = mech.input
	_update_aim_point()
	var wmult: float = mech.power.mult(PowerSystem.System.WEAPONS)
	_update_rotary(delta, inp.fire_primary and can_fire and mech.arm_usable(&"right_arm"), wmult)
	_update_missiles(delta, inp.fire_missiles and can_fire, wmult)
	_update_plasma(delta, inp.fire_heavy and can_fire and mech.arm_usable(&"left_arm"), wmult)
	var pressed: bool = inp.melee_pressed
	if pressed and melee_override.is_valid() and bool(melee_override.call()):
		pressed = false
	_update_melee(delta, pressed and can_fire and mech.arm_usable(&"left_arm"))


func _update_aim_point() -> void:
	var origin: Vector3 = mech.aim_origin()
	var dir: Vector3 = mech.aim_direction()
	_ray.from = origin + dir * 6.0
	_ray.to = origin + dir * 1500.0
	var hit: Dictionary = mech.get_world_3d().direct_space_state.intersect_ray(_ray)
	aim_point = hit["position"] as Vector3 if not hit.is_empty() else _ray.to
	var col: Object = hit.get("collider", null) as Object
	aim_part = col.get_meta(&"part_id", &"") as StringName if col else &""


# --- rotary ------------------------------------------------------------------

func _update_rotary(delta: float, want: bool, wmult: float) -> void:
	firing_rotary = false
	if want:
		spin = minf(spin + delta / rotary.spin_up, 1.0)
	else:
		spin = maxf(spin - delta / (rotary.spin_up * 2.0), 0.0)
	_barrel_angle = fmod(_barrel_angle + spin * 45.0 * delta, TAU)
	mech.body.rotary_barrels.rotation.z = _barrel_angle
	if want and spin >= 1.0:
		firing_rotary = true
		spread_deg = minf(spread_deg + rotary.spread_growth_deg * delta, rotary.spread_max_deg)
		_shot_accum += rotary.fire_rate * wmult * delta
		while _shot_accum >= 1.0:
			_shot_accum -= 1.0
			_fire_round(wmult)
		_casing_timer -= delta
		if _casing_timer <= 0.0:
			_casing_timer = 0.5
			VfxManager.spawn(&"shell_casings", mech.body.rotary_muzzle.global_position + mech.aim_direction() * 6.0, mech.body.torso_pivot.global_basis.x)
	else:
		spread_deg = maxf(spread_deg - rotary.spread_recovery_deg * delta, rotary.spread_min_deg)
		_shot_accum = 0.0


func _fire_round(wmult: float) -> void:
	var pm: ProjectileManager = projectiles()
	if pm == null:
		return
	var muzzle: Vector3 = mech.body.rotary_muzzle.global_position
	var dir: Vector3 = spread_dir((aim_point - muzzle).normalized(), deg_to_rad(spread_deg * mech.weapon_spread_mult(&"right_arm")))
	var info := DamageInfo.make(rotary.damage, rotary.damage_type, muzzle, dir, mech)
	info.poise = rotary.poise
	info.radius = 1.5
	info.building_mult = rotary.building_mult
	info.weapon = &"rotary"
	pm.fire(ProjectileManager.Kind.BULLET, muzzle, dir * rotary.projectile_speed + mech.velocity, info,
		Layers.PLAYER_SHOTS, rotary.max_range / rotary.projectile_speed)
	mech.heat.add(rotary.heat_per_shot * sqrt(wmult))
	mech.rig.add_trauma(0.01)
	GameState.stats["shots_fired"] = int(GameState.stats["shots_fired"]) + 1
	if randf() < 0.5:
		VfxManager.spawn(&"muzzle_flash", muzzle, dir, 0.8)
	Events.weapon_fired.emit(&"rotary")


static func spread_dir(dir: Vector3, cone: float) -> Vector3:
	if cone <= 0.0:
		return dir
	var perp: Vector3 = dir.cross(Vector3.UP)
	if perp.length_squared() < 0.001:
		perp = dir.cross(Vector3.RIGHT)
	perp = perp.normalized().rotated(dir, randf() * TAU)
	return dir.rotated(perp, sqrt(randf()) * cone)


# --- missiles ------------------------------------------------------------

func lock_time() -> float:
	return missiles.lock_time * mech.lock_time_mult()


func _update_missiles(delta: float, holding: bool, wmult: float) -> void:
	ammo = minf(ammo + delta / missiles.ammo_regen_time, float(missiles.ammo_max))
	var tgt: Node3D = mech.target_node
	if not holding and _was_holding_missiles:
		var locked: bool = lock.is_locked() and tgt != null
		var n: int = mini(salvo if locked else missiles.salvo_min, int(ammo))
		if n > 0:
			_launch_queue += n
			_launch_target = tgt if locked else null
			ammo -= float(n)
			Events.weapon_fired.emit(&"missile_salvo")
	var in_cone: bool = tgt != null and mech.aim_direction().angle_to(tgt.global_position - mech.aim_origin()) <= deg_to_rad(missiles.lock_cone_deg)
	lock.update(delta, holding, mech.target_id, in_cone, lock_time(), mech.lock_enabled())
	if holding and lock.is_locked():
		_salvo_hold += delta
	else:
		_salvo_hold = 0.0
	salvo = missiles.salvo_min + int(float(missiles.salvo_max - missiles.salvo_min) * clampf(_salvo_hold / missiles.salvo_grow_time, 0.0, 1.0))
	_was_holding_missiles = holding
	if _launch_queue > 0:
		_launch_timer -= delta
		while _launch_queue > 0 and _launch_timer <= 0.0:
			_launch_one(wmult)
			_launch_queue -= 1
			_launch_timer += missiles.launch_interval


func _launch_one(wmult: float) -> void:
	var pm: ProjectileManager = projectiles()
	if pm == null:
		return
	var ports: Array[Marker3D] = mech.body.missile_ports
	var port: Marker3D = ports[_launch_port % ports.size()]
	_launch_port += 1
	var from: Vector3 = port.global_position
	var aim: Vector3 = mech.aim_direction()
	var up: Vector3 = mech.body.upper_pivot.global_basis.y
	var side: Vector3 = mech.body.upper_pivot.global_basis.x * (randf_range(-0.6, 0.6))
	var info := DamageInfo.make(missiles.damage, missiles.damage_type, from, aim, mech)
	info.poise = missiles.poise
	info.radius = missiles.blast_radius
	info.building_mult = missiles.building_mult
	info.weapon = &"missile"
	var tgt: Node3D = _launch_target if is_instance_valid(_launch_target) else null
	var vel: Vector3
	if tgt:
		vel = (up * 0.9 + aim * 0.6 + side).normalized() * 45.0
	else:
		vel = (aim_point - from).normalized() * missiles.projectile_speed
	pm.fire(ProjectileManager.Kind.MISSILE, from, vel + mech.velocity, info, Layers.PLAYER_SHOTS,
		missiles.max_range / missiles.projectile_speed + 1.5, 0.0, tgt, missiles.homing_turn_rate, missiles.projectile_speed)
	mech.heat.add(missiles.heat_per_shot * sqrt(wmult))
	VfxManager.spawn(&"muzzle_flash", from, up, 0.6)
	GameState.stats["shots_fired"] = int(GameState.stats["shots_fired"]) + 1
	Events.weapon_fired.emit(&"missile")


# --- plasma --------------------------------------------------------------

func _update_plasma(delta: float, holding: bool, wmult: float) -> void:
	plasma_cooldown = maxf(plasma_cooldown - delta, 0.0)
	if holding and plasma_cooldown <= 0.0:
		if not _charging:
			Events.weapon_fired.emit(&"plasma_charge")
		_charging = true
		charge = minf(charge + delta * wmult / plasma.charge_time, 1.0)
	elif _charging:
		_charging = false
		if charge >= plasma.min_charge and mech.arm_usable(&"left_arm") and not mech.weapons_locked():
			_fire_plasma(charge, wmult)
		charge = 0.0
	mech.body.set_plasma_charge(charge)


func _fire_plasma(c: float, wmult: float) -> void:
	var pm: ProjectileManager = projectiles()
	if pm == null:
		return
	var muzzle: Vector3 = mech.body.plasma_muzzle.global_position
	var dir: Vector3 = spread_dir((aim_point - muzzle).normalized(), deg_to_rad(0.3 * mech.weapon_spread_mult(&"left_arm")))
	var info := DamageInfo.make(plasma.damage * c, plasma.damage_type, muzzle, dir, mech)
	info.poise = plasma.poise * c
	info.radius = plasma.blast_radius * (0.5 + 0.5 * c)
	info.sever_mult = plasma.sever_mult
	info.building_mult = plasma.building_mult
	info.weapon = &"plasma"
	pm.fire(ProjectileManager.Kind.PLASMA, muzzle, dir * plasma.projectile_speed, info, Layers.PLAYER_SHOTS,
		plasma.max_range / plasma.projectile_speed)
	mech.heat.add(plasma.heat_per_shot * c * sqrt(wmult))
	plasma_cooldown = plasma.cooldown
	mech.rig.kick(deg_to_rad(2.5 * c), deg_to_rad(-1.0))
	mech.rig.add_trauma(0.35 * c)
	VfxManager.spawn(&"plasma_burst", muzzle, dir, 0.5)
	GameState.stats["shots_fired"] = int(GameState.stats["shots_fired"]) + 1
	Events.weapon_fired.emit(&"plasma")


# --- melee ---------------------------------------------------------------

func _update_melee(delta: float, pressed: bool) -> void:
	melee_cooldown = maxf(melee_cooldown - delta, 0.0)
	var spike: MeshInstance3D = mech.body.bunker_spike
	match melee_state:
		MeleeState.IDLE:
			spike.position.z = move_toward(spike.position.z, -6.0, delta * 20.0)
			if pressed and melee_cooldown <= 0.0:
				melee_state = MeleeState.WINDUP
				_melee_timer = melee.windup
				Events.weapon_fired.emit(&"melee_windup")
		MeleeState.WINDUP:
			_melee_timer -= delta
			spike.position.z = move_toward(spike.position.z, -3.5, delta * 12.0)
			if _melee_timer <= 0.0:
				strike(1.0)
				melee_state = MeleeState.RECOVER
				_melee_timer = 0.45
		MeleeState.RECOVER:
			_melee_timer -= delta
			spike.position.z = -13.0 if _melee_timer > 0.3 else move_toward(spike.position.z, -6.0, delta * 20.0)
			if _melee_timer <= 0.0:
				melee_state = MeleeState.IDLE
				melee_cooldown = melee.cooldown


## The pile bunker strike: the closest monster part within reach takes the
## hit; nearby structure is punched through. Returns the hit kind.
func strike(damage_mult: float) -> int:
	var origin: Vector3 = mech.body.plasma_muzzle.global_position
	var dir: Vector3 = mech.aim_direction()
	var center: Vector3 = origin + dir * melee.reach * 0.45
	var space: PhysicsDirectSpaceState3D = mech.get_world_3d().direct_space_state
	var params := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = melee.reach * 0.6
	params.shape = sphere
	params.transform = Transform3D(Basis.IDENTITY, center)
	params.collision_mask = Layers.MONSTER_HITBOX
	params.collide_with_areas = true
	params.collide_with_bodies = false
	var best: Object = null
	var best_d: float = INF
	for r: Dictionary in space.intersect_shape(params, 32):
		var col: Node3D = r["collider"] as Node3D
		var d: float = col.global_position.distance_to(origin)
		if d < best_d:
			best_d = d
			best = col
	var info := DamageInfo.make(melee.damage * damage_mult, melee.damage_type, center, dir, mech)
	info.poise = melee.poise * damage_mult
	info.is_melee = true
	info.vs_staggered_mult = melee.staggered_mult
	info.sever_mult = melee.sever_mult
	info.building_mult = melee.building_mult
	info.weapon = &"melee"
	var hit_kind: int = DamageInfo.Hit.NONE
	if best:
		info.position = (best as Node3D).global_position.lerp(origin, 0.3)
		hit_kind = Combat.hit(best, info)
		if hit_kind != DamageInfo.Hit.NONE:
			Events.hit_confirmed.emit(DamageInfo.hit_kind_name(hit_kind), info.position, info.amount)
			if hit_kind == DamageInfo.Hit.ARMOR:
				VfxManager.spawn(&"sparks", info.position, -dir, 1.5)
			else:
				VfxManager.spawn(&"blood_spray", info.position, -dir, 1.2)
				if (info.position - mech.aim_origin()).length() < 45.0:
					Events.glass_splatter.emit(&"blood", 0.6)
	var bld := info.copy()
	bld.amount *= 0.6
	Combat.explode(space, center, melee.blast_radius, bld, Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS)
	mech.heat.add(melee.heat_per_shot)
	mech.rig.kick(deg_to_rad(-3.0), deg_to_rad(2.0))
	mech.rig.add_trauma(0.45)
	GameState.hit_stop(0.07)
	Events.weapon_fired.emit(&"melee")
	return hit_kind
