class_name MechWeapons
extends RefCounted
## The mech's weapons (spec v2 7.7). Each arm carries an ArmWeapon from the
## loadout, fired by that arm's button with its alt-fire on the arm's alt
## button. The shoulder pods lock onto the targeted part by themselves while
## it stays in the lock cone (the salvo grows while locked) and launch on
## the shoulder button, homing if locked. The fists punch on melee
## (MechMelee) and a plasma bunker's alt drives its pile bunker; a punching
## arm's weapon holds fire. Weapons power and overdrive scale fire rate,
## charging and reloads.

## Arm weapons the debug keys cycle through (F1 left arm, F2 right arm).
const ARM_WEAPONS: Array[String] = [
	"res://data/mech/weapon_stats_rotary.tres",
	"res://data/mech/weapon_stats_plasma.tres",
	"res://data/mech/weapon_stats_burst_rifle.tres",
	"res://data/mech/weapon_stats_marksman.tres",
	"res://data/mech/weapon_stats_autocannon.tres",
	"res://data/mech/weapon_stats_shotgun.tres",
]
## From this much recoil (deg) on a shot is a blast of flame and smoke; below
## it a flash, and the barrels smoke for SMOULDER seconds after the last one.
const BIG_GUN: float = 1.0
const COOLING: float = 0.12  ## how fast a hot muzzle cools (a share a second)
const SMOULDER: float = 0.35
const LEFT: int = MechMelee.LEFT
const RIGHT: int = MechMelee.RIGHT

var mech: Mech = null
var left: ArmWeapon = null
var right: ArmWeapon = null
var missiles: WeaponStats
var punch: WeaponStats
var arms: MechMelee
var lock := LockOn.new()
var aim_point: Vector3 = Vector3.ZERO
var aim_hit: bool = false  ## the aim ray found something within 1500 m
## Monster part under the crosshair (from the aim ray), or &"".
var aim_part: StringName = &""
## The aim ray is on a monster or enemy mech hitbox (aim stickiness).
var aim_on_target: bool = false
var ammo: float = 0.0
var salvo: int = 0

var _barrels := PackedFloat32Array([0.0, 0.0])
var _hot := PackedFloat32Array([0.0, 0.0])  ## how hot each arm's muzzle is from firing (0..1)
## What pours from each arm's muzzle while it fires (a small gun's smoke, a
## flamethrower's jet; null for the others) and for how much longer (s).
var _pours: Array[GPUParticles3D] = [null, null]
var _pour_left := PackedFloat32Array([0.0, 0.0])
var _salvo_hold: float = 0.0
var _launch_queue: int = 0
var _launch_timer: float = 0.0
var _launch_target: Node3D = null
var _launch_port: int = 0
var _casing_timer: float = 0.0
var _ray := PhysicsRayQueryParameters3D.new()


func setup(m: Mech) -> void:
	mech = m
	punch = load("res://data/mech/weapon_stats_punch.tres") as WeaponStats
	missiles = StatResolver.shoulders(m.loadout)
	missiles.ammo_max = roundi(missiles.ammo_max * (1.0 + m.stats.missile_ammo_bonus))
	arms = MechMelee.new(punch, null)
	equip(LEFT, StatResolver.arm(m.loadout, &"left_arm"))
	equip(RIGHT, StatResolver.arm(m.loadout, &"right_arm"))
	ammo = float(missiles.ammo_max)
	salvo = missiles.salvo_min
	_ray.collision_mask = shot_mask()
	_ray.collide_with_areas = true


func shot_mask() -> int:
	if mech and mech.shot_mask_override != 0:
		return mech.shot_mask_override
	return Layers.MONSTER_SHOTS if (mech and mech.is_enemy) else Layers.PLAYER_SHOTS


func melee_mask() -> int:
	return Layers.MECH_HITBOX if (mech and mech.is_enemy) else (Layers.MONSTER_HITBOX | Layers.ENEMY_MECH_HITBOX)


## Puts `stats` on one arm (LEFT / RIGHT): a fresh ArmWeapon and its mesh.
func equip(side: int, stats: WeaponStats) -> void:
	var w := ArmWeapon.new(stats)
	if side == LEFT:
		left = w
	else:
		right = w
	var mount: MechBody.Mount = mech.body.mount_weapon(side, stats)
	mech.contact = null  # another barrel to run into things
	var fuel: bool = stats.projectile_kind == ProjectileManager.Kind.PLASMA and stats.damage_type == DamageInfo.Type.FIRE
	var pour: GPUParticles3D = null
	if fuel or (stats.projectile_kind == ProjectileManager.Kind.BULLET and stats.projectile_speed > 0.0 and stats.recoil_deg < BIG_GUN):
		pour = VfxManager.attach(&"flame_jet" if fuel else &"gun_smoke", mount.muzzle, Vector3.ZERO, Vector3.FORWARD)
		pour.emitting = false
		if fuel:
			VfxManager.attach(&"flame_roll", pour).emitting = false
	_pours[0 if side < 0 else 1] = pour
	if arms.move != MechMelee.Move.BUNKER:
		arms.bunker = null
	for s: int in [LEFT, RIGHT]:
		var a: ArmWeapon = arm(s)
		if a and a.stats.alt == WeaponStats.Alt.BUNKER:
			arms.bunker = a.stats.alt_stats
			arms.bunker_arm = s
			return


func arm(side: int) -> ArmWeapon:
	return left if side < 0 else right


static func arm_id(side: int) -> StringName:
	return &"left_arm" if side < 0 else &"right_arm"


func projectiles() -> ProjectileManager:
	return GameState.projectiles


func update(delta: float, can_fire: bool) -> void:
	var inp: MechInput = mech.input
	_update_aim_point()
	var wmult: float = mech.power.mult(PowerSystem.System.WEAPONS)
	var rate: float = wmult * mech.overdrive.fire_rate_mult() * mech.sync.cooldown_mult()
	var left_ok: bool = can_fire and mech.arm_usable(&"left_arm")
	var right_ok: bool = can_fire and mech.arm_usable(&"right_arm")
	_casing_timer -= delta
	var bunker: bool = _update_arm(LEFT, delta, inp.fire_left, inp.alt_left, inp.alt_left_pressed, left_ok, rate, wmult)
	bunker = _update_arm(RIGHT, delta, inp.fire_right, inp.alt_right, inp.alt_right_pressed, right_ok, rate, wmult) or bunker
	_update_missiles(delta, inp.shoulder_pressed, can_fire, wmult)
	# A disabled mech's arms stop where they are, a punch halfway too.
	match MechMelee.Move.NONE if mech.disabled() else arms.update(delta, inp.melee_pressed, bunker, left_ok, right_ok):
		MechMelee.Move.PUNCH:
			strike(punch, mech.body.fist(arms.side).global_position, arms.damage_mult())
		MechMelee.Move.BUNKER:
			strike(arms.bunker, mech.body.fist(arms.side).global_position, 1.0)
	mech.body.tick_arm_recoil(delta)
	mech.body.pose_arms(arms.arm_ext(LEFT), arms.arm_ext(RIGHT), arms.spike_out(), arms.bunker_arm)


## Steps one arm's weapon and fires what it lets out. Returns true when its
## alt-fire asks for the pile bunker.
func _update_arm(side: int, delta: float, fire: bool, alt_held: bool, alt_pressed: bool, ok: bool, rate: float, wmult: float) -> bool:
	var w: ArmWeapon = arm(side)
	_pour(0 if side < 0 else 1, delta)
	if arms.busy(side):
		return ok and alt_pressed and w.stats.alt == WeaponStats.Alt.BUNKER
	var n: int = w.update(delta, fire, alt_held, alt_pressed, ok, rate)
	if n > 0:
		_fire(side, w, n)
	if w.heat_out > 0.0:
		mech.heat.add(w.heat_out * sqrt(wmult))
	var i: int = 0 if side < 0 else 1
	_barrels[i] = fmod(_barrels[i] + w.spin * 45.0 * delta, TAU)
	_hot[i] = maxf(_hot[i] - delta * COOLING, 0.0)
	mech.body.set_weapon_state(side, _barrels[i], maxf(w.charge, _hot[i]))
	return w.bunker


## Keeps an arm's muzzle pouring, at the aim, until its time is up.
func _pour(i: int, delta: float) -> void:
	_pour_left[i] -= delta
	var p: GPUParticles3D = _pours[i]
	if p == null:
		return
	var on: bool = _pour_left[i] > 0.0
	if on:
		var muzzle: Node3D = mech.body.mounts[i].muzzle
		var way: Vector3 = aim_point - muzzle.global_position
		if way.length_squared() > 1.0:
			muzzle.global_basis = ProjectileManager.facing(way.normalized())
		if mech.cockpit and p.get_child_count() > 0:  # burning fuel
			mech.cockpit.fire_outside(-1.0 if i == 0 else 1.0)
	if p.emitting != on:
		for e: Node in [p] + p.get_children():
			if e is GPUParticles3D:  # its light is a child too
				EffectLibrary.blow(e as GPUParticles3D, WeatherManager.wind)
				(e as GPUParticles3D).emitting = on


func _update_aim_point() -> void:
	if mech and mech.is_enemy and mech.input.aim_target.is_finite():
		aim_point = mech.input.aim_target
		aim_hit = true
		aim_part = &""
		return
	var origin: Vector3 = mech.aim_origin()
	var dir: Vector3 = mech.aim_direction()
	_ray.collision_mask = shot_mask()
	_ray.from = origin + dir * 6.0
	_ray.to = origin + dir * 1500.0
	var hit: Dictionary = mech.get_world_3d().direct_space_state.intersect_ray(_ray)
	aim_hit = not hit.is_empty()
	aim_point = hit["position"] as Vector3 if aim_hit else _ray.to
	var col: Object = hit.get("collider", null) as Object
	aim_part = col.get_meta(&"part_id", &"") as StringName if col else &""
	var co := col as CollisionObject3D
	aim_on_target = co != null and (co.collision_layer & HitProxy.TARGET_MASK) != 0


# --- arm weapons ---------------------------------------------------------

func _fire(side: int, w: ArmWeapon, n: int) -> void:
	var pm: ProjectileManager = projectiles()
	if pm == null:
		return
	var s: WeaponStats = w.stats
	var muzzle: Vector3 = mech.body.mount(side).muzzle.global_position
	var aim: Vector3 = (aim_point - muzzle).normalized()
	if not mech.is_enemy and not aim_on_target:
		aim = AimAssist.bend(aim, muzzle, mech.aim_origin(), mech.aim_direction(), AimAssist.level())
	var cone: float = deg_to_rad(w.shot_spread_deg * mech.weapon_spread_mult(arm_id(side)))
	var airburst: bool = w.shot_alt and s.alt == WeaponStats.Alt.AIRBURST
	var life: float = s.max_range / s.projectile_speed
	var radius: float = s.blast_radius if s.blast_radius > 0.0 else 1.5
	if airburst:
		# Fused to burst just short of whatever is under the crosshair.
		life = clampf((muzzle.distance_to(aim_point) - s.alt_blast_radius * 0.5) / s.projectile_speed, 0.05, life)
		radius = s.alt_blast_radius
	elif s.behavior == WeaponStats.Behavior.CHARGE:
		radius *= 0.5 + 0.5 * w.shot_damage_mult
	var dmg: float = s.damage * w.shot_damage_mult * mech.damage_mult(s.damage_type)
	var mask: int = shot_mask()
	for k: int in n:
		w.fired += 1
		var nth: float = s.nth_mult if s.nth_shot > 0 and w.fired % s.nth_shot == 0 else 1.0
		for p: int in w.shot_pellets:
			var dir: Vector3 = spread_dir(aim, cone)
			var info := DamageInfo.make(dmg * nth, s.damage_type, muzzle, dir, mech)
			info.poise = s.poise * w.shot_damage_mult * nth
			info.radius = radius
			info.sever_mult = s.sever_mult
			info.building_mult = s.building_mult
			info.weapon = s.id
			mech.module_effects(info)
			info.pierce = s.pierce
			info.shot_radius = s.projectile_radius
			pm.fire(s.projectile_kind, muzzle, dir * s.projectile_speed + mech.velocity, info, mask, life, s.projectile_gravity)
			if not mech.is_enemy:
				GameState.stats["shots_fired"] = int(GameState.stats["shots_fired"]) + 1
		if not mech.is_enemy:
			Events.weapon_fired.emit(s.id)
	var recoil: float = s.recoil_deg * float(n) * (w.shot_damage_mult if s.behavior == WeaponStats.Behavior.CHARGE else 1.0)
	mech.body.kick_arm_recoil(side, clampf(recoil * 0.35, 0.15, 2.0))
	_hot[0 if side < 0 else 1] = minf(_hot[0 if side < 0 else 1] + 0.025 + recoil * 0.06, 1.0)
	ImpactDirector.trigger(&"shot", s.id, muzzle, aim, dmg * float(n), &"", mech, {"side": side})
	_pour_left[0 if side < 0 else 1] = SMOULDER
	var carry: Vector3 = _speed_at(muzzle)
	match s.projectile_kind:
		ProjectileManager.Kind.PLASMA:
			if s.damage_type == DamageInfo.Type.FIRE:
				_pour_left[0 if side < 0 else 1] = 1.5 / s.fire_rate  # the jet stops with the trigger
				VfxManager.spawn(&"flame_spit", muzzle, aim, 1.0, carry)
			else:
				VfxManager.spawn(&"plasma_flash", muzzle, aim, 0.6 + 0.5 * minf(w.shot_damage_mult, 1.0), carry)
		ProjectileManager.Kind.BULLET, ProjectileManager.Kind.SHELL:
			if s.recoil_deg >= BIG_GUN:
				VfxManager.spawn(&"muzzle_blast", muzzle, aim, clampf(0.35 + s.recoil_deg * 0.21, 0.6, 1.4), carry)
			else:
				VfxManager.spawn(&"muzzle_flash", muzzle, aim, RunRng.stream(&"fx").randf_range(0.8, 1.2), carry)
	if s.projectile_kind == ProjectileManager.Kind.BULLET and _casing_timer <= 0.0:
		_casing_timer = 0.5  # out of the breech
		VfxManager.spawn(&"shell_casings", muzzle - aim * 5.0, mech.body.torso_pivot.global_basis.x * float(side), 1.0, carry)


## How fast a point on the hull moves: the mech's own way and its turning.
func _speed_at(p: Vector3) -> Vector3:
	return mech.velocity + Vector3(0.0, mech.torso.yaw_vel, 0.0).cross(p - mech.global_position)


static func spread_dir(dir: Vector3, cone: float) -> Vector3:
	if cone <= 0.0:
		return dir
	var perp: Vector3 = dir.cross(Vector3.UP)
	if perp.length_squared() < 0.001:
		perp = dir.cross(Vector3.RIGHT)
	var rng: RandomNumberGenerator = RunRng.stream(&"combat")
	perp = perp.normalized().rotated(dir, rng.randf() * TAU)
	return dir.rotated(perp, sqrt(rng.randf()) * cone)


## Widest cone of the two arms (the reticle).
func spread_deg() -> float:
	return maxf(left.spread_deg, right.spread_deg)


## Highest charge of the two arms (0..1).
func charge() -> float:
	return maxf(left.charge, right.charge)


## Barrel spin of the spinning weapons, and whether one is streaming fire.
func spin() -> float:
	var s: float = 0.0
	for w: ArmWeapon in [left, right]:
		if w.stats.spin_up > 0.0:
			s = maxf(s, w.spin)
	return s


func streaming() -> bool:
	return (left.firing and left.stats.spin_up > 0.0) or (right.firing and right.stats.spin_up > 0.0)


## One of the arms is pouring out `id` right now (flames, acid).
func pouring(id: StringName) -> bool:
	return (left.firing and left.stats.id == id) or (right.firing and right.stats.id == id)


## Field of view multiplier: a zoomed arm narrows the view.
func zoom() -> float:
	var z: float = 1.0
	for w: ArmWeapon in [left, right]:
		if w.zoomed:
			z = minf(z, w.stats.zoom_fov_mult)
	return z


## Projectile speed for the HUD lead marker (the right arm, else the left).
func lead_speed() -> float:
	return right.stats.projectile_speed if right.stats.projectile_speed > 0.0 else left.stats.projectile_speed


## Where to aim from `origin` so a round of `speed` (which also carries the
## shooter's velocity) meets a target moving at constant velocity (spec
## v2.2 2.5). The target itself if no intercept exists.
static func intercept(origin: Vector3, shooter_vel: Vector3, target: Vector3, target_vel: Vector3, speed: float) -> Vector3:
	var d: Vector3 = target - origin
	var v: Vector3 = target_vel - shooter_vel
	var a: float = v.dot(v) - speed * speed
	var b: float = 2.0 * d.dot(v)
	var c: float = d.dot(d)
	var t: float = -1.0
	if absf(a) < 0.0001:
		t = -c / b if absf(b) > 0.0001 else -1.0
	else:
		var disc: float = b * b - 4.0 * a * c
		if disc >= 0.0:
			var r: float = sqrt(disc)
			var t1: float = (-b - r) / (2.0 * a)
			var t2: float = (-b + r) / (2.0 * a)
			t = minf(t1, t2) if minf(t1, t2) > 0.0 else maxf(t1, t2)
	return target + v * t if t > 0.0 else target


# --- missiles ------------------------------------------------------------

func lock_time() -> float:
	return missiles.lock_time * mech.lock_time_mult()


func _update_missiles(delta: float, fire_pressed: bool, can_fire: bool, wmult: float) -> void:
	ammo = minf(ammo + delta / missiles.ammo_regen_time, float(missiles.ammo_max))
	var tgt: Node3D = mech.target_node
	var in_cone: bool = tgt != null and mech.aim_direction().angle_to(tgt.global_position - mech.aim_origin()) <= deg_to_rad(missiles.lock_cone_deg)
	lock.update(delta, can_fire and ammo >= 1.0, mech.target_id, in_cone, lock_time(), mech.lock_enabled())
	_salvo_hold = _salvo_hold + delta if lock.is_locked() else 0.0
	salvo = missiles.salvo_min + int(float(missiles.salvo_max - missiles.salvo_min) * clampf(_salvo_hold / missiles.salvo_grow_time, 0.0, 1.0))
	if fire_pressed and can_fire:
		var locked: bool = lock.is_locked() and tgt != null
		var n: int = mini(salvo if locked else missiles.salvo_min, int(ammo))
		if n > 0:
			_launch_queue += n
			_launch_target = tgt if locked else null
			ammo -= float(n)
			_salvo_hold = 0.0
			if not mech.is_enemy:
				Events.weapon_fired.emit(&"missile_salvo")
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
	var side: Vector3 = mech.body.upper_pivot.global_basis.x * RunRng.stream(&"combat").randf_range(-0.6, 0.6)
	var info := DamageInfo.make(missiles.damage * mech.damage_mult(missiles.damage_type), missiles.damage_type, from, aim, mech)
	mech.module_effects(info)
	info.pierce = missiles.pierce
	info.poise = missiles.poise
	info.radius = missiles.blast_radius
	info.building_mult = missiles.building_mult
	info.weapon = missiles.id
	info.shot_radius = missiles.projectile_radius
	var tgt: Node3D = _launch_target if is_instance_valid(_launch_target) else null
	var vel: Vector3
	if tgt:
		vel = (up * 0.9 + aim * 0.6 + side).normalized() * 45.0
	else:
		vel = (aim_point - from).normalized() * missiles.projectile_speed
	pm.fire(ProjectileManager.Kind.MISSILE, from, vel + mech.velocity, info, shot_mask(),
		missiles.max_range / missiles.projectile_speed + 1.5, 0.0, tgt, missiles.homing_turn_rate, missiles.projectile_speed)
	mech.heat.add(missiles.heat_per_shot * sqrt(wmult))
	VfxManager.spawn(&"launch_blast", from, -vel.normalized(), clampf(missiles.blast_radius / 8.0, 0.7, 1.2), _speed_at(from))
	ImpactDirector.trigger(&"shot", missiles.id, from, aim, missiles.damage, &"", mech)
	if not mech.is_enemy:
		GameState.stats["shots_fired"] = int(GameState.stats["shots_fired"]) + 1
		Events.weapon_fired.emit(&"missile")


# --- melee ---------------------------------------------------------------

## A punch or the pile bunker from a fist: the monster part closest to it
## within reach takes the hit; nearby structure is punched through. Returns
## the hit kind.
func strike(stats: WeaponStats, origin: Vector3, damage_mult: float) -> int:
	var dir: Vector3 = mech.aim_direction()
	var center: Vector3 = origin + dir * stats.reach * 0.45
	var space: PhysicsDirectSpaceState3D = mech.get_world_3d().direct_space_state
	var params := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = stats.reach * 0.6
	params.shape = sphere
	params.transform = Transform3D(Basis.IDENTITY, center)
	params.collision_mask = melee_mask()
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
	var info := DamageInfo.make(stats.damage * damage_mult * mech.damage_mult(stats.damage_type), stats.damage_type, center, dir, mech)
	mech.module_effects(info)
	info.poise = stats.poise * damage_mult
	info.is_melee = true
	info.vs_staggered_mult = stats.staggered_mult
	info.sever_mult = stats.sever_mult
	info.building_mult = stats.building_mult
	info.weapon = stats.id
	var heavy: bool = stats != punch or damage_mult > 1.0
	var hit_kind: int = DamageInfo.Hit.NONE
	if best:
		info.position = (best as Node3D).global_position.lerp(origin, 0.3)
		hit_kind = Combat.hit(best, info)
		if hit_kind != DamageInfo.Hit.NONE:
			Events.hit_confirmed.emit(DamageInfo.hit_kind_name(hit_kind), info.position, info.amount)
			if hit_kind == DamageInfo.Hit.ARMOR:
				VfxManager.spawn(&"sparks", info.position, -dir, 1.5)
	var bld := info.copy()
	bld.amount *= 0.6
	Combat.explode(space, center, stats.blast_radius, bld, Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS)
	mech.heat.add(stats.heat_per_shot)
	var hit_name: StringName = DamageInfo.hit_kind_name(hit_kind) if hit_kind != DamageInfo.Hit.NONE else &"ground"
	ImpactDirector.trigger(&"melee", stats.id, info.position if best else center, dir, info.amount * (1.4 if heavy else 1.0), hit_name, mech)
	Events.weapon_fired.emit(stats.id)
	return hit_kind
