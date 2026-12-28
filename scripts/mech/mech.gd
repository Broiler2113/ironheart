class_name Mech
extends CharacterBody3D
## The player's mech. Legs heading drives travel; the torso twists and
## pitches independently (spring-damped) to aim; the cockpit camera rides on
## the torso. Commands come from a MechInput filled by a controller
## (PlayerInput for the player, BotPilot in automated playthroughs). The
## mech runs on `stats` resolved from the chassis (`base_stats`) and its
## `loadout` (StatResolver: weight class, power draw).

## The wreck's slump (_pose): how far the body sinks (m) and the hull's pitch.
const WRECK_DROP: float = 9.0
const WRECK_PITCH: float = -0.55
const STATS_PATH: String = "res://data/mech/mech_stats.tres"
## Monster parts a grapple can tear (spec 8.5).
const GRAPPLE_PARTS: Array[StringName] = [&"left_arm", &"right_arm", &"tail", &"jaw", &"left_leg", &"right_leg"]
## Seconds a Tab pick holds wherever the part is, so Tab can step through parts out of view.
const TAB_GRACE: float = 1.5
const SHIELD_MODEL: String = "res://assets/models/mech/shield.glb"  ## tools/derive_shield.py
const SHIELD_HITS: int = 6  ## as many waves as shield.gdshader shows at once
const SHIELD_TIME: float = 0.35  ## s its plates take to come up or go
## Phoenix Protocol brings the breached parts back to this share.
const PHOENIX_SHARE: float = 0.15
## Shock aura damage ticks (s); below this speed (m/s) the mech stands still.
const AURA_TICK: float = 0.5
const STILL_SPEED: float = 1.0
const JET: float = 11.0  ## m of white-hot plasma out of a thruster
const JET_DIR := Vector3(0.0, -0.8, 0.6)
const WADE_TIME: float = 0.3  ## s that breaking through something slows it

var base_stats: MechStats = null
var stats: MechStats = null
## Installed modules; set before the mech enters the tree to start with
## another loadout (else the run's, else the starter).
var loadout: Loadout = null
var _phoenix_left: int = 0
var _aura_clock: float = 0.0
var _thermal_shown: bool = false
var input := MechInput.new()
var controller: Node = null
var torso := TorsoAim.new()
var boost := BoostSystem.new()
var jets := JumpJets.new()
var power := PowerSystem.new()
var heat := HeatSystem.new()
var shield := ShieldSystem.new()
var weapons := MechWeapons.new()
var overdrive := Overdrive.new()
var sync := SyncSystem.new()
var scan := AnalysisScan.new()
var sync_ratio: float = 80.0
var _proxy_local: Array = []  ## HitProxy.local_capsule, measured on first use
var _aim_smooth: Vector2 = Vector2.ZERO
var integrity: MechIntegrity = null
var grapple: MechGrapple = null
var support: SupportManager = null
## Grapple / finisher prompt for the HUD: {action, text}, or empty.
var prompt: Dictionary = {}
var body: MechBody = null
var cockpit: Cockpit = null
var rig: CameraRig = null

var legs_heading: float = 0.0
var speed: float = 0.0
## Sideways speed (m/s, right positive) in player controls.
var strafe_speed: float = 0.0
var controls_enabled: bool = true
var terrain_mult: float = 1.0
var venting: bool = false
## Targeted monster part (id from the monster's target_candidates()).
var target_id: StringName = &""
var target_node: Node3D = null
## Seconds of lost control after a heavy hit.
var stun_left: float = 0.0
## Seconds of EMP blackout (screens and weapons off).
var emp_left: float = 0.0
## Monster hand holding the mech during a grab (null otherwise).
var held_by: Node3D = null
## Boost presses while held (the monster's struggle reads them) and the
## struggle meter the HUD shows (0..1, set by the monster).
var struggle_presses: int = 0
var struggle: float = 0.0
## Reactor or cockpit gone, or no structure left: the fight is lost.
var destroyed: bool = false
## Enemy mech reuse flags (spec v2.1 3.1, 3.5, 3.7, 3.9).
var is_enemy: bool = false
var ejected: bool = false
var enemy_def: EnemyMechDef = null
var pilot_tier: int = 0
var callsign: String = ""
var faction_paint: Color = MechBody.HULL_COLOR
var faction_accent: Color = Color(0.85, 0.42, 0.12)
var chassis_scale: Vector3 = Vector3.ONE
var shot_mask_override: int = 0
## Records weapon-bearing component destructions while alive for X7 clean-disarm drops.
var clean_disarms: Array[Dictionary] = []
## Bounded damage-type resistances (DamageInfo.Type -> float 0..0.5), used by Rival adaptation.
var damage_resistances: Dictionary = {}
## Diving into an air slam (the shockwave goes off on landing).
var slamming: bool = false

var _stride: float = 0.0
var _stride_phase: float = 0.0
var _foot_side: int = 1
var _was_on_floor: bool = true
var _fall_speed: float = 0.0
var _air_time: float = 0.0
var _takeoff_y: float = 0.0
var _slide_left: float = 0.0
var _slide_wait: float = 0.0
var _slam_wait: float = 0.0
var _crouch: float = 0.0  ## slide crouch, then the wreck's slump once destroyed
var _thrusters: Array[GPUParticles3D] = []
var _jets: Array[MeshInstance3D] = []
var _thrust: float = 0.0
var _was_overheated: bool = false
var _coolant: Array[GPUParticles3D] = []  ## back vents, spraying while venting or overheated
var _tabbed: bool = false  ## the target was picked with Tab (cycle_target)
var _tab_grace: float = 0.0  ## seconds a fresh Tab pick holds outside the cone
var _shield_mesh: MeshInstance3D = null
var _shield_mat: ShaderMaterial = null
var _shield_up: float = 0.0  ## 0 away, 1 every plate in place
var _shield_hits: Array[Vector4] = []  ## where it was hit, seen from its centre, and how many seconds ago
var _push: Vector3 = Vector3.ZERO
var _down: Dictionary = {}  ## component -> destroyed last check
var _spark_wait: float = 1.0
var _bump_wait: float = 0.0
var _wading: float = 0.0  ## s that what it broke still slows it
var contact: Contact = null  ## what its limbs run into; null: to be built
var _reach_query := PhysicsShapeQueryParameters3D.new()
var _reach_capsule := CapsuleShape3D.new()


func _ready() -> void:
	base_stats = load(STATS_PATH) as MechStats
	if is_enemy:
		if loadout == null:
			loadout = Loadout.starter()
		stats = StatResolver.resolve(base_stats, loadout)
		integrity = MechIntegrity.new(stats, 0)
	else:
		if loadout == null:
			loadout = RunState.loadout if RunState.active and RunState.loadout else Loadout.starter()
		stats = StatResolver.resolve(base_stats, loadout, RunState.relics if RunState.active else ([] as Array[StringName]),
			RunState.consumables if RunState.active else ([] as Array[StringName]), RunState.extras() if RunState.active else ([] as Array[RelicDef]))
		integrity = MechIntegrity.new(stats, GameState.difficulty.repair_charges + int(stats.extra_repair_charges))
		_phoenix_left = int(stats.phoenix)
		if stats.boost_on_break > 0.0:
			Events.monster_part_broken.connect(func(_id: StringName) -> void: boost.charges = boost.max_charges)
		if RunState.active and not RunState.mech.is_empty():
			integrity.load_dict(RunState.mech)
			for c: StringName in integrity.ids:
				_down[c] = integrity.destroyed(c)  # carried damage is not announced again
		Events.fight_won.connect(func() -> void:
			if RunState.active:
				RunState.mech = integrity.to_dict()
				RunState.mech.erase("charges"))  # charges come anew each mission
	grapple = MechGrapple.new(stats)
	torso.configure(stats)
	boost.configure(stats)
	jets.configure(stats)
	power.configure(stats)
	heat.configure(stats)
	shield.configure(stats)
	overdrive.configure(stats)
	sync.configure()
	scan.reset()
	sync_ratio = sync.ratio
	if not is_enemy:
		Events.hit_confirmed.connect(func(kind: StringName, _p: Vector3, _d: float) -> void:
			if kind == &"weak" or kind == &"weakpoint":
				sync.on_weak_point_hit())
		Events.monster_part_severed.connect(func(_id: StringName, _p: Vector3) -> void: sync.on_sever())
		Events.mech_shield_blocked.connect(func(perfect: bool) -> void:
			if perfect:
				sync.on_perfect_block())
		Events.fight_won.connect(func() -> void: sync.on_kill())
	power.supply = stats.power_supply
	collision_layer = Layers.ENEMY_MECH_BODY if is_enemy else Layers.MECH_BODY
	collision_mask = Layers.WORLD | Layers.BUILDINGS | Layers.RUBBLE | Layers.SHALLOWS | (Layers.MECH_BODY | Layers.MONSTER_BODY if is_enemy else Layers.MONSTER_BODY)
	floor_snap_length = 2.5
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 5.5
	cap.height = 28.0
	cs.shape = cap
	cs.position = Vector3(0.0, 14.5, 0.0)
	add_child(cs)
	if not is_enemy:  # walls stay outside the pilot's window, however the hull turns and tips
		var room := CollisionShape3D.new()
		var ball := SphereShape3D.new()
		ball.radius = 7.2
		room.shape = ball
		room.position = Vector3(0.0, 23.2, 0.0)
		add_child(room)

	body = MechBody.new()
	body.name = "Body"
	if is_enemy:
		body.paint = faction_paint
		body.accent_color = faction_accent
		body.chassis_scale = chassis_scale
		body.hitbox_layer = Layers.ENEMY_MECH_HITBOX
	elif RunState.active:
		body.paint = RunState.paint_color()
	add_child(body)
	body.build()
	VfxManager.wake(self, Vector3(0.0, 16.0, 0.0), Vector3(32.0, 38.0, 32.0))
	body.show_modules(loadout)
	for area: Area3D in body.hitboxes.values():
		area.set_meta(&"damage_target", self)
	for c: StringName in body.plates:
		body.show_marks(c, integrity.marks[c])
	_sync_plates(false)
	for side: float in [-1.0, 1.0]:
		var vent: GPUParticles3D = VfxManager.attach(&"coolant_spray", body.upper_pivot, Vector3(3.2 * side, 2.0, 5.2), Vector3(0.3 * side, 0.6, 1.0).normalized())
		vent.emitting = false
		_coolant.append(vent)
	for t: Node3D in body.thrusters:
		var flame: GPUParticles3D = VfxManager.attach(&"thruster", t, Vector3.ZERO, JET_DIR)
		flame.emitting = false
		_thrusters.append(flame)
		var jet := MeshInstance3D.new()
		jet.mesh = EffectLibrary.plasma_jet(1.15, JET)
		jet.basis = Basis.looking_at(-JET_DIR, Vector3.BACK)
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.visible = false
		t.add_child(jet)
		_jets.append(jet)

	if not is_enemy:
		for mi: MeshInstance3D in body.hull_meshes:
			mi.layers = Layers.RENDER_OWN_HULL
		cockpit = Cockpit.new()
		cockpit.name = "Cockpit"
		cockpit.mech = self
		body.cockpit_anchor.add_child(cockpit)
		var cid: StringName = RunState.cockpit_id if RunState.active else CockpitBank.DEFAULT_ID
		var cdef: CockpitDef = CockpitBank.get_bank().get_def(cid) if CockpitBank.get_bank() else null
		cockpit.build(cdef)
		rig = CameraRig.new()
		rig.name = "Head"
		cockpit.add_child(rig)
		rig.setup(stats, cockpit.eye_position)
	weapons.setup(self)
	if not is_enemy:
		support = SupportManager.new()
		support.name = "Support"
		add_child(support)
		support.setup(self)
	_build_shield()
	if not is_enemy:
		var audio := MechAudio.new()
		audio.name = "Audio"
		audio.mech = self
		add_child(audio)
		if controller == null:
			var p := PlayerInput.new()
			p.name = "PlayerInput"
			set_controller(p)
	_pose(0.0)


## Replaces the input source (PlayerInput, BotPilot, or EnemyMechAI). The node needs
## `target`, `stats` properties and a `poll(delta)` method.
func set_controller(node: Node) -> void:
	if controller and controller.get_parent() == self:
		controller.queue_free()
	controller = node
	controller.set(&"target", input)
	controller.set(&"stats", stats)
	if controller.get_parent() == null:
		add_child(controller)


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"mech.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	if controller and controls_enabled:
		controller.call(&"poll", delta)
	elif not controls_enabled:
		input.clear_all()
	if disabled():
		if held_by and input.boost_pressed:
			struggle_presses += 1
		input.clear_all()
	elif cockpit and rig:
		cockpit.update_panel(input, rig.camera)
		rig.panel_on = input.panel
	if input.wipe_pressed and not destroyed and cockpit:
		cockpit.wipe()
	if input.mark.is_finite() and support:
		support.mark = input.mark
	if input.support_pressed >= 0 and not destroyed and GameState.in_fight() and support:
		support.call_in(input.support_pressed)
	stun_left = maxf(stun_left - delta, 0.0)
	emp_left = maxf(emp_left - delta, 0.0)
	if not is_enemy:
		_update_grapple(delta)
	if not destroyed:
		_update_integrity(delta)
		_update_modules(delta)
	_update_systems(delta)
	_update_aim(delta)
	if not is_enemy:
		_update_targeting()
	if held_by:
		_follow_holder()
	else:
		_update_movement(delta)
	weapons.update(delta, not weapons_locked())
	if grapple.active():
		var arms: Vector3 = grapple.arm_pose()
		body.pose_arms(arms.x, arms.y, arms.z)
	_pose(delta)
	_break_through(delta)
	_update_shield_visual(delta)
	if rig:
		rig.zoom = weapons.zoom()
		rig.frozen = disabled()
		rig.update_rig(delta, input.look_delta, input.free_look, absf(speed) + absf(strafe_speed) < 0.2)


# --- hit proxy (spec v2.2 2.2; enemy mechs only) ----------------------------

## [end, end, radius, min angular size] in world space (HitProxy).
func proxy_capsule() -> Array:
	if _proxy_local.is_empty():
		_proxy_local = HitProxy.local_capsule(self, body.hitboxes.values())
	return [global_transform * (_proxy_local[0] as Vector3), global_transform * (_proxy_local[1] as Vector3),
		float(_proxy_local[2]), HitProxy.config().min_angular_deg_mech]


## The non-weak hitbox nearest `at` (not the cockpit or reactor).
func proxy_hitbox(at: Vector3) -> Area3D:
	var best: Area3D = null
	var best_d: float = INF
	for comp: StringName in body.hitboxes:
		if comp == &"cockpit" or comp == &"reactor":
			continue
		var a: Area3D = body.hitboxes[comp] as Area3D
		var d: float = a.global_position.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = a
	return best


# --- aim ---------------------------------------------------------------------

func aim_origin() -> Vector3:
	return body.cockpit_anchor.global_position


## World-space direction the torso and weapons point at (ignores free-look).
func aim_direction() -> Vector3:
	return -body.upper_pivot.global_basis.z


func torso_world_yaw() -> float:
	return legs_heading + torso.yaw


func _update_aim(delta: float) -> void:
	if disabled():
		torso.halt()
		_aim_smooth = Vector2.ZERO
		return
	if input.aim_target.is_finite():
		var to: Vector3 = input.aim_target - aim_origin()
		var world_yaw: float = atan2(-to.x, -to.z)
		var pitch: float = atan2(to.y, Vector2(to.x, to.z).length())
		torso.set_target(wrapf(world_yaw - legs_heading, -PI, PI), pitch)
	else:
		# Aim stickiness (spec v2.2 2.3): input slows on a target.
		var look: Vector2 = input.aim_delta * (1.0 - AimAssist.sticky() if not is_enemy and weapons.aim_on_target else 1.0)
		var lag: float = sync.aim_latency_sec()
		if lag > 0.001 and delta > 0.0:
			var alpha: float = clampf(delta / maxf(lag, delta), 0.1, 1.0)
			_aim_smooth = _aim_smooth.lerp(look, alpha)
			torso.add_input(_aim_smooth.x, _aim_smooth.y)
		else:
			_aim_smooth = look
			torso.add_input(look.x, look.y)
	torso.update(delta)


# --- movement ----------------------------------------------------------------

## Combined multiplier for travel speed and turn rate.
func mobility_mult() -> float:
	if disabled():
		return 0.0
	return terrain_mult * power.mult(PowerSystem.System.MOBILITY) * (stats.vent_move_mult if venting else 1.0) \
		* integrity.move_mult() * overdrive.speed_mult() * WeatherManager.move_mult(stats.weight_class)


## Dashes, jump jets and the air slam: not while venting or legless.
func boost_enabled() -> bool:
	return not venting and integrity.boost_allowed()


func boost_regen_mult() -> float:
	return power.mult(PowerSystem.System.MOBILITY) * integrity.boost_regen_mult() * sync.boost_recharge_mult()


func boost_strength() -> float:
	return sqrt(power.mult(PowerSystem.System.MOBILITY))


func sliding() -> bool:
	return _slide_left > 0.0


## Ground speed as the HUD readout shows it (m/s): the real horizontal
## velocity, dashes included, zero against a wall.
func ground_speed() -> float:
	var v: Vector3 = get_real_velocity()
	return Vector2(v.x, v.z).length()


## Spec v2 7.1: legs speed along the legs heading (cruise, sprint, slide),
## dash bursts, jump jets, the air slam, gravity; then city contacts and
## footsteps.
func _update_movement(delta: float) -> void:
	var grounded: bool = _was_on_floor
	var stop_time: float = stats.decel_time
	if disabled():  # seized up: no dash or slide carries it on
		boost.stop()
		_slide_left = 0.0
		stop_time = stats.seize_time
	var mob: float = mobility_mult()
	var d_heading: float = -input.turn * deg_to_rad(stats.leg_turn_rate_deg) * mob * delta
	if input.strafe_mode:
		# The legs swing round under the cockpit at their turn rate.
		var step: float = deg_to_rad(stats.leg_turn_rate_deg) * mob * delta
		d_heading = clampf(wrapf(torso.yaw, -PI, PI), -step, step)
	legs_heading = wrapf(legs_heading + d_heading, -PI, PI)
	torso.on_legs_turned(d_heading)

	_slide_wait -= delta
	_slam_wait -= delta
	if input.slide_pressed:
		if grounded and _slide_wait <= 0.0:
			_slide_left = stats.slide_time
			_slide_wait = stats.slide_time + stats.slide_cooldown
			if rig:
				rig.kick(deg_to_rad(1.5), 0.0)
				rig.add_trauma(0.12)
			if not is_enemy:
				AudioManager.play(&"mech_slide")
		elif not grounded and _air_time > 0.2 and not slamming and _slam_wait <= 0.0 and boost_enabled():
			slamming = true
			if rig:
				rig.kick(deg_to_rad(-2.5), 0.0)

	var top: float = stats.sprint_speed if input.sprint and input.move > 0.0 else stats.cruise_speed
	var local := Vector2(input.strafe, input.move).limit_length(1.0)
	var target_speed: float = local.y * top * mob
	var strafe_rate: float = stats.cruise_speed / (stats.accel_time if absf(local.x) > 0.05 else stop_time)
	if sliding():
		speed = move_toward(speed, 0.0, stats.slide_friction * delta)
		strafe_speed = move_toward(strafe_speed, 0.0, stats.slide_friction * delta)
		_slide_left = maxf(_slide_left - delta, 0.0)
	else:
		var accelerating: bool = absf(target_speed) > absf(speed) and (signf(target_speed) == signf(speed) or absf(speed) < 0.05)
		var rate: float = stats.cruise_speed / stop_time
		if accelerating:
			rate = stats.cruise_speed / stats.accel_time
			if absf(speed) >= stats.cruise_speed * mob:
				rate = (stats.sprint_speed - stats.cruise_speed) / stats.sprint_accel_time
		if not grounded:
			rate *= stats.air_control
			strafe_rate *= stats.air_control
		speed = move_toward(speed, target_speed, rate * delta)
		strafe_speed = move_toward(strafe_speed, local.x * stats.cruise_speed * mob, strafe_rate * delta)
	var frame: float = torso_world_yaw() if input.strafe_mode else legs_heading
	var fwd := Vector3(-sin(frame), 0.0, -cos(frame))
	var side := Vector3(cos(frame), 0.0, -sin(frame))
	var hv: Vector3 = fwd * speed + side * strafe_speed

	if input.boost_pressed and boost_enabled() and boost.try_start(_boost_direction()):
		if not is_enemy:
			Events.mech_boosted.emit()
		if rig:
			rig.fov_kick()
			rig.kick(deg_to_rad(-1.5), 0.0)
			rig.add_trauma(0.15)
	boost.update(delta, boost_regen_mult())
	if boost.is_active():
		var t: float = boost.elapsed / boost.duration
		hv = boost.direction * stats.boost_speed * boost_strength() * lerpf(1.0, 0.55, t)
		speed = fwd.dot(hv) * 0.3
		strafe_speed = side.dot(hv) * 0.3
	var drive: Vector3 = hv  ## own movement: a shove never plows
	hv += _push
	_push = _push.move_toward(Vector3.ZERO, 40.0 * delta)

	velocity.x = hv.x
	velocity.z = hv.z
	if grounded:
		_takeoff_y = global_position.y
	if jets.update(delta, input.jets and boost_enabled() and not slamming, grounded):
		_slide_left = 0.0
		velocity.y = jets.climb(velocity.y, global_position.y - _takeoff_y, delta)
	elif slamming:
		velocity.y = minf(velocity.y - stats.gravity * delta, -stats.slam_dive_speed)
	elif grounded:
		velocity.y = -1.0
	else:
		velocity.y -= stats.gravity * delta
	_fall_speed = -velocity.y
	var pushed: Vector3 = velocity
	move_and_slide()

	var on_floor: bool = is_on_floor()
	_air_time = 0.0 if on_floor else _air_time + delta
	terrain_mult = 1.0
	_bump_wait -= delta
	var plowed: bool = false
	for k: int in get_slide_collision_count():
		var hit: KinematicCollision3D = get_slide_collision(k)
		var col: Object = hit.get_collider()
		if col == null:
			continue
		if hit.get_normal().y > 0.5 and col.has_meta(&"rubble"):
			# A building's rubble pile slows in full; loose rubble by how
			# deep the mech stands in it (spec v2.3 5.3; the ground is y = 0).
			var deep: float = clampf(global_position.y / (col as DebrisPool).cfg.full_slow_depth, 0.0, 1.0) if col is DebrisPool else 1.0
			terrain_mult = minf(terrain_mult, lerpf(1.0, stats.rubble_move_mult, deep))
		elif absf(hit.get_normal().y) < 0.5 and col.has_meta(&"is_building"):
			if not plowed and col is Building and _plow(col as Building, drive):
				plowed = true
			elif -pushed.dot(hit.get_normal()) > stats.bump_speed:
				_bump(hit)
	if _wading > 0.0:
		terrain_mult = minf(terrain_mult, stats.low_building_move_mult)
	if GameState.biome and on_floor:
		terrain_mult = minf(terrain_mult, GameState.biome.move_mult(global_position))
	if on_floor and slamming:
		_air_slam()
	elif on_floor and not _was_on_floor and _fall_speed > 6.0 and rig:
		rig.kick(deg_to_rad(clampf(_fall_speed * 0.15, 0.5, 3.0)), 0.0)
		rig.add_trauma(clampf(_fall_speed * 0.02, 0.0, 0.4))
	_was_on_floor = on_floor
	var flames: bool = (jets.active or boost.is_active()) and not destroyed
	for f: GPUParticles3D in _thrusters:
		if f.emitting != flames:
			f.emitting = flames
	_thrust = move_toward(_thrust, float(flames), delta * (12.0 if flames else 5.0))
	for j: MeshInstance3D in _jets:
		j.visible = _thrust > 0.0
		j.scale = Vector3(0.6 + 0.4 * _thrust, 0.6 + 0.4 * _thrust, maxf(_thrust * (1.0 + 0.25 * float(boost.is_active())), 0.01))

	var moved: float = Vector2(get_real_velocity().x, get_real_velocity().z).length() * delta
	if on_floor and not boost.is_active() and not sliding() and moved > 0.0:
		_stride += moved
		_stride_phase += moved / stats.stride_length * PI
		if _stride >= stats.stride_length:
			_stride -= stats.stride_length
			_footstep()


## Landing from an air slam (spec v2 7.1): a shockwave through the monster,
## buildings and props around the impact.
func _air_slam() -> void:
	slamming = false
	_slam_wait = stats.slam_cooldown
	var at: Vector3 = global_position
	var info := DamageInfo.make(stats.slam_damage, DamageInfo.Type.KINETIC, at, Vector3.DOWN, self)
	info.radius = stats.slam_radius
	var slam_mask: int = (Layers.MECH_HITBOX if is_enemy else (Layers.MONSTER_HITBOX | Layers.ENEMY_MECH_HITBOX)) | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS
	Combat.explode(get_world_3d().direct_space_state, at, stats.slam_radius, info, slam_mask, false)
	VfxManager.spawn(&"dust_cloud", at, Vector3.UP, 2.5)
	VfxManager.spawn(&"rubble_puff", at, Vector3.UP, 2.0)
	if GameState.city and at.y < 1.0:
		GameState.city.debris.crater(at, 5.5, 0.0)
	ImpactDirector.trigger(&"slam", &"air_slam", at, Vector3.DOWN, -1.0, &"ground", self)
	AudioManager.play_3d(&"air_slam", at)


## Walking into a tall building at speed: the mech takes a knock (spec 7.1)
## and is held up until the wall has given way (_break_through).
func _bump(hit: KinematicCollision3D) -> void:
	if _bump_wait > 0.0:
		return
	_bump_wait = stats.bump_cooldown
	var p: Vector3 = hit.get_position()
	take_hit(DamageInfo.make(stats.building_bump_damage, DamageInfo.Type.KINETIC, p, hit.get_normal(), null), body.nearest_hitbox(p))
	VfxManager.spawn(&"rubble_puff", p, hit.get_normal(), 1.5)
	if rig:
		rig.add_trauma(0.3)
		rig.kick(deg_to_rad(1.2), 0.0)


## Running into a building fast enough to plow through it (PlowRule):
## smash the path, lose some speed, take a knock. False when it blocks.
func _plow(b: Building, drive: Vector3) -> bool:
	var flat: Vector3 = _flat(drive)
	var spd: float = flat.length()
	if spd < 0.1 or not PlowRule.can_plow(stats, spd, b.grid.height(), b.intact_fraction()):
		return false
	var dir: Vector3 = flat / spd
	var n: int = b.plow(global_position, dir, stats.crush_radius * 1.4, stats.plow_top)
	if n == 0:
		return false
	speed *= PlowRule.speed_kept(stats, n)
	strafe_speed *= PlowRule.speed_kept(stats, n)
	var p: Vector3 = global_position + dir * 6.0 + Vector3(0.0, 15.0, 0.0)
	take_hit(DamageInfo.make(PlowRule.structure_damage(stats, n), DamageInfo.Type.KINETIC, p, -dir, null), body.nearest_hitbox(p))
	VfxManager.spawn(&"dust_cloud", global_position + dir * 8.0, Vector3.UP, 2.0)
	AudioManager.play_3d(&"debris_impact", p, float(n))
	if rig:
		rig.add_trauma(clampf(float(n) * 0.005, 0.25, 0.7))
		rig.kick(deg_to_rad(2.0), 0.0)
	if not is_enemy:
		Events.mech_plowed.emit(b, n)
	return true


## Whatever its hull, arms and guns run into breaks (Contact), and slows it.
func _break_through(delta: float) -> void:
	if contact == null:
		contact = Contact.new(self, 30.0)
		contact.add_shapes(self)  # or it would be stuck on what its hull does not reach
		for c: StringName in body.hitboxes:
			if c != &"left_arm" and c != &"right_arm":
				contact.add_shapes(body.hitboxes[c])
		for i: int in 2:
			contact.add(body.forearm(i), Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, -10.5), 2.2)
			if body.mounts[i]:
				contact.add(body.mounts[i].root, Vector3.ZERO, body.mounts[i].muzzle.position, 0.8)
	_wading -= delta
	contact.rams = velocity.length() >= stats.plow_min_speed
	if contact.touch(delta, velocity) == 0:
		return
	if _wading <= 0.0:
		AudioManager.play_3d(&"debris_impact", contact.at, 6.0)
		if rig:
			rig.add_trauma(0.15)
	_wading = WADE_TIME


func _boost_direction() -> Vector3:
	var yaw: float = torso_world_yaw()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var d: Vector3 = fwd * input.move + right * (input.turn + input.strafe)
	if d.length_squared() < 0.01:
		d = -fwd
	return d.normalized()


func _footstep() -> void:
	_foot_side = -_foot_side
	var right := Vector3(cos(legs_heading), 0.0, -sin(legs_heading))
	var foot: Vector3 = global_position + right * 3.8 * float(_foot_side)
	var strength: float = clampf(absf(speed) / stats.cruise_speed, 0.3, 1.0)
	if rig:
		rig.footstep(_foot_side, strength)
	ImpactDirector.trigger(&"footfall", &"footstep_mech", foot, Vector3.DOWN,
		ImpactDirector.get_profile(&"footstep_mech").base_energy * strength * integrity.shake_mult(), &"ground", self)
	if not is_enemy:
		Events.mech_footstep.emit(foot, _foot_side)
	var info := DamageInfo.make(stats.building_bump_cell_damage, DamageInfo.Type.KINETIC, foot, Vector3.DOWN, self)
	info.radius = stats.crush_radius * 0.6
	Combat.explode(get_world_3d().direct_space_state, foot, info.radius, info, Layers.PROPS, false)
	if stats.stomp_damage > 0.0:  # seismic stompers
		var stomp := DamageInfo.make(stats.stomp_damage * strength, DamageInfo.Type.KINETIC, foot, Vector3.DOWN, self)
		stomp.radius = stats.crush_radius
		Combat.explode(get_world_3d().direct_space_state, foot, stomp.radius, stomp, Layers.BUILDINGS | Layers.LOW_BUILDINGS, false)


func _pose(delta: float) -> void:
	if destroyed:  # the wreck slumps to its knees, the hull pitched down (spec v2.4 R6)
		_crouch = move_toward(_crouch, 1.0, delta * 0.7)
		var k: float = ease(_crouch, 2.4)
		body.pose(legs_heading, torso_world_yaw(), lerpf(torso.pitch, WRECK_PITCH, k), 0.0, 0.0, k * WRECK_DROP)
		body.pose_arms(-k, -k, 0.0)
		return
	_crouch = move_toward(_crouch, 1.0 if sliding() else 0.0, delta * 5.0)
	var moving: float = clampf(Vector2(speed, strafe_speed).length() / maxf(stats.cruise_speed, 0.01), 0.0, 1.0)
	body.pose(legs_heading, torso_world_yaw(), torso.pitch, _stride_phase, moving, smoothstep(0.0, 1.0, _crouch) * stats.slide_drop)


# --- power, heat, weapons, targeting --------------------------------------

func _update_systems(delta: float) -> void:
	if input.preset_pressed >= 0:
		power.select(input.preset_pressed)
	if input.fine_pressed >= 0:
		power.nudge(input.fine_pressed)
	if input.overdrive_pressed and not destroyed and overdrive.try_start():
		if rig:
			rig.fov_kick()
			rig.add_trauma(0.3)
		if not is_enemy:
			AudioManager.play(&"overdrive")
	if overdrive.update(delta):
		heat.add(heat.max_heat * stats.meltdown_heat)
		if rig:
			rig.add_trauma(0.4)
		if not is_enemy:
			AudioManager.play(&"meltdown")
	power.pool_mult = integrity.power_pool_mult()
	power.update(delta)
	heat.dissipation_mult = (1.0 if is_enemy else GameState.difficulty.heat_dissipation_mult) * integrity.heat_dissipation_mult() * overdrive.dissipation_mult() \
		* WeatherManager.heat_dissipation_mult()
	venting = input.vent and not heat.is_overheated()
	heat.update(delta, venting)
	if heat.is_overheated() and not _was_overheated:
		if not is_enemy:
			Events.mech_overheated.emit()
		sync.on_overheat()
		if rig:
			rig.add_trauma(0.3)
	_was_overheated = heat.is_overheated()
	var spray: bool = (venting or heat.is_overheated()) and not destroyed
	for vent: GPUParticles3D in _coolant:
		if vent.emitting != spray:
			vent.emitting = spray
	var was_broken: bool = shield.is_broken()
	shield.update(delta, input.shield and not venting, not heat.is_overheated(), power.mult(PowerSystem.System.SHIELD))
	if shield.is_broken() and not was_broken and not is_enemy:
		Events.mech_shield_broken.emit()
	if not is_enemy:
		# Sync ratio update (per-mission only, zero time effects).
		var t_dist: float = global_position.distance_to(GameState.monster.global_position) if GameState.monster and is_instance_valid(GameState.monster) else 999.0
		var firing: bool = input.fire_left or input.fire_right or input.melee_pressed or input.shoulder_pressed
		sync.update(delta, GameState.in_fight() and not destroyed, t_dist, firing)
		sync_ratio = sync.ratio
		if cockpit and sync.hud_glitch_strength() > 0.01:
			cockpit.hud_glitch_pulse = maxf(cockpit.hud_glitch_pulse, sync.hud_glitch_strength())
		# Analysis scan update (never slows time or blocks firing).
		var tier: SensorTierDef = cockpit.glass_hud.sensor_tier_def() if cockpit and cockpit.glass_hud else SensorTierDef.new()
		var disrupted: bool = cockpit != null and cockpit.glass_hud != null and bool(cockpit.glass_hud.vision_state().get("lock_broken", false))
		var on_target: bool = weapons.aim_part != &"" and t_dist <= tier.scan_range + stats.lock_range_bonus
		var scan_id: StringName = &"monster" if GameState.monster and is_instance_valid(GameState.monster) else &""
		if scan.update(delta, scan_id, on_target, tier, disrupted):
			if cockpit and cockpit.glass_hud:
				cockpit.glass_hud.push_banner(&"scan_done", tr("ANALYSIS COMPLETE"), tr("S3 UPDATED"), 4, 2.2)


## No firing while disabled, venting, repairing or destroyed.
func weapons_locked() -> bool:
	return disabled() or venting or integrity.repairing != &"" or destroyed


func arm_usable(arm: StringName) -> bool:
	return integrity.arm_usable(arm)


func weapon_spread_mult(arm: StringName) -> float:
	return integrity.spread_mult(arm)


## Damaged sensors and smoke between the mech and the monster (spec v2
## 13.7) slow the lock; thick enough smoke stops it.
## Thermal vision sees through smoke.
func lock_time_mult() -> float:
	if _city_layout() == null or stats.thermal > 0.0:
		return integrity.lock_time_mult()
	return integrity.lock_time_mult() * (1.0 + _smoke_to_monster() * _city_layout().smoke_lock_mult)


## Also false beyond the lock range: the weather's (fog, sandstorms) plus
## a radar's; thermal vision ignores the weather.
func lock_enabled() -> bool:
	var see_smoke: bool = _city_layout() == null or stats.thermal > 0.0 or _smoke_to_monster() < _city_layout().smoke_lock_block
	return integrity.lock_enabled() and see_smoke and (GameState.monster == null
		or global_position.distance_to(GameState.monster.global_position) <= lock_range())


func lock_range() -> float:
	return (WeatherManager.def(&"clear").lock_range if stats.thermal > 0.0 else WeatherManager.lock_range()) + stats.lock_range_bonus


func _city_layout() -> CityLayout:
	var c := GameState.city as City
	return c.layout if c and c.smoke else null


func _smoke_to_monster() -> float:
	var c := GameState.city as City
	return c.smoke_between(global_position, GameState.monster.global_position) if c and c.smoke and GameState.monster else 0.0


## Picks the targeted part (the shoulder pods lock onto it): Tab cycles;
## otherwise the part under the crosshair becomes the target, except that a
## part picked with Tab stays the target while it is inside the lock cone
## (so a back plate hidden behind the body can be locked), for TAB_GRACE s
## after the press wherever it is (so Tab can step past parts out of view),
## or while the crosshair is on no part. Any other target that leaves the cone gives way
## to the part nearest the crosshair inside it; a dead or missing one falls
## back the same way, then to the first living part.
func _update_targeting() -> void:
	var monster: Node3D = GameState.monster
	if monster == null or not monster.has_method(&"target_candidates"):
		target_id = &""
		target_node = null
		return
	var cands: Array[Dictionary] = monster.call(&"target_candidates")
	if input.cycle_target != 0:
		target_id = TargetSelector.cycle(cands, target_id, input.cycle_target)
		_tabbed = true
		_tab_grace = TAB_GRACE
	_tab_grace = maxf(_tab_grace - get_physics_process_delta_time(), 0.0)
	var current: Dictionary = TargetSelector.find(cands, target_id)
	var gone: bool = current.is_empty() or not bool(current["alive"])
	var in_cone: bool = not gone and _in_lock_cone(current["node"] as Node3D)
	var under: Dictionary = TargetSelector.find(cands, weapons.aim_part)
	var held: bool = _tabbed and not gone and (in_cone or _tab_grace > 0.0)
	if not held and not under.is_empty() and bool(under["alive"]):
		if weapons.aim_part != target_id:
			target_id = weapons.aim_part
			_tabbed = false
	elif gone or (not in_cone and not _tabbed):
		var pick: StringName = _part_near_crosshair(cands)
		if pick != &"":
			target_id = pick
			_tabbed = false
		elif gone:
			target_id = TargetSelector.cycle(cands, &"", 1)
	var entry: Dictionary = TargetSelector.find(cands, target_id)
	target_node = entry.get("node", null) as Node3D


func _in_lock_cone(node: Node3D) -> bool:
	return node != null and aim_direction().angle_to(node.global_position - aim_origin()) <= deg_to_rad(weapons.missiles.lock_cone_deg)


func _part_near_crosshair(cands: Array[Dictionary]) -> StringName:
	var under: Dictionary = TargetSelector.find(cands, weapons.aim_part)
	if not under.is_empty() and bool(under["alive"]):
		return weapons.aim_part
	var i: int = TargetSelector.best_in_cone(cands, aim_origin(), aim_direction(), deg_to_rad(weapons.missiles.lock_cone_deg))
	return cands[i]["id"] as StringName if i >= 0 else &""


# --- grapple and finisher ----------------------------------------------------

## Spec 8.5: offers the prompt when the downed monster's targeted limb, jaw
## or leg (or, in phase 4, its core) is within grapple_range of the cockpit
## and starts on the button press; then the struggle or the finisher
## sequence takes over the controls.
func _update_grapple(delta: float) -> void:
	prompt = {}
	var mon: Monster = GameState.monster as Monster
	if not grapple.active():
		var offer: StringName = _grapple_offer(mon)
		if offer == &"":
			return
		var finisher: bool = offer == &"core"
		prompt = {"action": &"alt_fire_left" if finisher else &"melee",
			"text": "FINISHER" if finisher else "GRAPPLE " + String(offer).to_upper().replace("_", " ")}
		if input.alt_left_pressed if finisher else input.melee_pressed:
			input.clear_all()
			_grapple_begin(offer)
		return
	var melee: bool = input.melee_pressed
	var bunker: bool = input.alt_left_pressed
	input.clear_all()
	var part: StringName = grapple.part
	var thrust_due: bool = grapple.state == MechGrapple.State.FINISHER and grapple.time < grapple.thrust_time()
	if destroyed or held_by or (grapple.state == MechGrapple.State.GRAPPLE and disabled()) \
			or ((grapple.state == MechGrapple.State.GRAPPLE or thrust_due) and (mon == null or mon.dead or not mon.model.alive(part))):
		grapple.cancel()
		Events.grapple_finished.emit(part, false)
		return
	var node: Node3D = mon.part_node(part) if mon and not mon.dead else null
	if node:
		input.aim_target = node.global_position
		mon.model.hold_down(1.0)
	match grapple.update(delta, melee, bunker):
		MechGrapple.Result.PULL:
			rig.add_trauma(0.18)
			rig.kick(deg_to_rad(-0.8), deg_to_rad(0.6 if bunker else -0.6))
			AudioManager.play(&"grapple_strain")
		MechGrapple.Result.RIPPED:
			mon.kill_part(part, _flat(global_position - node.global_position))
			rig.fov_kick()
			rig.kick(deg_to_rad(-4.0), deg_to_rad(1.5))
			rig.add_trauma(0.8)
			AudioManager.play(&"grapple_rip")
			Events.grapple_finished.emit(part, true)
		MechGrapple.Result.SLIPPED:
			rig.add_trauma(0.25)
			Events.grapple_finished.emit(part, false)
		MechGrapple.Result.THRUST:
			mon.finish(aim_origin())
			apply_push(_flat(global_position - mon.global_position).normalized() * stats.finisher_push)
			rig.fov_kick()
			rig.kick(deg_to_rad(-6.0), deg_to_rad(2.0))
			rig.add_trauma(1.0)
			AudioManager.play(&"finisher_thrust")
			Events.grapple_finished.emit(&"core", true)


## The part on offer: &"core" for the finisher, the targeted grapple part,
## or &"".
func _grapple_offer(mon: Monster) -> StringName:
	if mon == null or mon.dead or destroyed or disabled() or not GameState.in_fight() \
			or integrity.repairing != &"" or integrity.menu_open:
		return &""
	if mon.model.finishable() and part_in_reach(&"core"):
		return &"core"
	if GRAPPLE_PARTS.has(target_id) and mon.model.is_down() and mon.model.alive(target_id) \
			and (arm_usable(&"left_arm") or arm_usable(&"right_arm")) and part_in_reach(target_id):
		return target_id
	return &""


func _grapple_begin(part: StringName) -> void:
	speed = 0.0
	strafe_speed = 0.0
	rig.add_trauma(0.3)
	Events.grapple_started.emit(part)
	if part == &"core":
		grapple.start_finisher()
		GameState.set_flow(GameState.Flow.FINISHER)
		AudioManager.play(&"finisher_charge")
	else:
		grapple.start_grapple(part)
		AudioManager.play(&"grapple_strain")


## True if a hitbox of monster part `id` is within grapple_range of the
## mech's upright line from the cockpit down to its feet: the arms reach
## down to a monster smaller than the mech (or one lying down).
func part_in_reach(id: StringName) -> bool:
	var top: Vector3 = aim_origin()
	var h: float = maxf(top.y - global_position.y, 0.0)
	_reach_capsule.radius = stats.grapple_range
	_reach_capsule.height = h + 2.0 * stats.grapple_range
	_reach_query.shape = _reach_capsule
	_reach_query.transform = Transform3D(Basis.IDENTITY, Vector3(top.x, top.y - h * 0.5, top.z))
	_reach_query.collision_mask = Layers.MONSTER_HITBOX
	_reach_query.collide_with_areas = true
	_reach_query.collide_with_bodies = false
	for r: Dictionary in get_world_3d().direct_space_state.intersect_shape(_reach_query, 32):
		var col: Object = r["collider"] as Object
		if col and col.get_meta(&"part_id", &"") == id:
			return true
	return false


# --- taking hits, repair, death ----------------------------------------------

## Damage entry point for the mech hitboxes. The first hit of a boost can be
## dodged (i-frames); covered hits drain the shield (melee only partly); the
## rest damages the hit component (MechIntegrity) unless god mode is on.
func take_hit(info: DamageInfo, collider: Object) -> int:
	if destroyed:
		return DamageInfo.Hit.NONE
	if boost.is_invulnerable():
		boost.consume_invulnerability()
		sync.on_perfect_dodge()
		return DamageInfo.Hit.NONE
	if is_enemy and controller and controller.has_method(&"notify_incoming_threat"):
		controller.call(&"notify_incoming_threat")
	var amount: float = info.amount
	var src: Node3D = info.source as Node3D
	if src and shield.raised and shield.covers(_flat(aim_direction()), _flat(src.global_position - global_position)):
		amount = shield.absorb(amount, info.is_melee)
		if not is_enemy:
			if shield.is_broken():
				Events.mech_shield_broken.emit()
			Events.mech_shield_blocked.emit(false)
		var way: PackedVector3Array = Geometry3D.segment_intersects_sphere(info.position - info.direction * 60.0, info.position,
			shield_center(), stats.shield_radius)
		_hit_shield(src.global_position if way.is_empty() else way[0])
	if amount <= 0.0:
		if is_enemy:
			Events.hit_confirmed.emit(&"shield", info.position, 0.0)
			ImpactDirector.trigger(&"hit", &"hit_shield", info.position, info.direction, info.amount, &"shield", info.source)
		return DamageInfo.Hit.SHIELD
	if info.type == DamageInfo.Type.FIRE:
		amount *= 1.0 - clampf(stats.fire_resist, 0.0, 1.0)
	if damage_resistances.has(info.type):
		amount *= 1.0 - clampf(float(damage_resistances[info.type]), 0.0, 0.5)
	var comp: StringName = collider.get_meta(&"component", &"torso") as StringName if collider else &"torso"
	if comp == &"cockpit" and cockpit:
		amount *= cockpit.exposure_multiplier
	var raw: float = amount
	var hp_before: float = float(integrity.hp.get(comp, 0.0))
	var was_destroyed_comp: bool = integrity.destroyed(comp)
	if is_enemy or not GameState.god_mode:
		amount = integrity.apply(comp, amount, info.type, info.pierce)
		comp = integrity.last_hit
	sync.on_damage(amount)
	_mark_plate(comp, info, raw)
	if stats.oil_spray_damage > 0.0 and raw >= stats.oil_spray_damage and comp in [&"left_arm", &"right_arm", &"legs", &"torso"]:
		var k: float = clampf(raw / stats.oil_spray_damage, 1.0, 3.0)
		VfxManager.spawn(&"oil_spray", info.position, -info.direction if info.direction != Vector3.ZERO else Vector3.UP, k)
		VfxManager.oil_splat(info.position, 3.0 * k)
	if is_enemy:
		if info.source == GameState.mech and RunState.active:
			RunState.record_player_damage(info.type, amount)
		var hkind: StringName = &"weak" if (comp == &"cockpit" or comp == &"reactor" or integrity.last_crit) else &"armor"
		Events.hit_confirmed.emit(hkind, info.position, amount)
		ImpactDirector.trigger(&"hit", &"hit_weakpoint" if hkind == &"weak" else &"hit_armor", info.position, info.direction, amount, hkind, info.source,
			{"target": self, "weapon": info.weapon})
		# Clean disarm tracking (spec v2.1 3.7): weapon-bearing component destroyed while alive.
		if not was_destroyed_comp and integrity.destroyed(comp) and integrity.loss_reason() == &"":
			_record_disarm(comp, amount, hp_before)
	else:
		Events.mech_damaged.emit(comp, amount, info.type, info.position)
		var hit_profile: StringName = &"player_hit_light"
		if amount >= 350.0:
			hit_profile = &"player_hit_massive"
		elif amount >= 180.0:
			hit_profile = &"player_hit_heavy"
		elif amount >= 75.0:
			hit_profile = &"player_hit_medium"
		ImpactDirector.trigger(&"player_hit", hit_profile, info.position, info.direction, amount, &"armor", info.source)
		if comp == &"cockpit" or (comp == &"torso" and integrity.damaged(&"torso")):
			_crack_glass(info.position, amount)
			if cockpit and comp == &"cockpit":
				cockpit.damage_glass_region(info.position, amount * 0.4)
		if comp == &"cockpit" and amount >= stats.panel_break_damage and cockpit:
			cockpit.break_random()
	if integrity.last_crit:
		VfxManager.spawn(&"electric_arcs", (body.hitboxes[&"reactor"] as Node3D).global_position, Vector3.UP, 1.5, velocity)
		if rig:
			rig.add_trauma(0.5)
	_check_integrity()
	return DamageInfo.Hit.STRUCTURE


func _record_disarm(comp: StringName, raw_damage: float, hp_before: float) -> void:
	var slot_map: Dictionary = {
		&"left_arm": [&"left_arm"],
		&"right_arm": [&"right_arm"],
		&"torso": [&"shoulder_l", &"shoulder_r", &"back"],
	}
	if not slot_map.has(comp) or loadout == null:
		return
	var overkill: float = raw_damage / maxf(hp_before, 1.0)
	for s: StringName in slot_map[comp] as Array:
		var m: ModuleInstance = loadout.get_module(s)
		if m != null:
			var entry := {"component": comp, "slot": s, "module": m, "overkill": overkill}
			clean_disarms.append(entry)
			Events.enemy_component_disarmed.emit(self, comp, m, overkill <= 1.5)
			break


## A damage mark where the hit lands on the part's armor plate (spec v2
## 14): bigger and deeper for bigger hits.
func _mark_plate(comp: StringName, info: DamageInfo, amount: float) -> void:
	if not body.plates.has(comp) or amount <= 0.0:
		return
	var m: DamageMarks = integrity.marks[comp]
	m.add(body.plate_point(comp, info.position, info.direction), clampf(0.3 + sqrt(amount) * 0.05, 0.3, 1.6),
			clampf(amount / 1500.0, 0.03, 0.3), DamageMarks.kind_for(info.type, amount, false))
	body.show_marks(comp, m)


## A parcel of blood lands on the mech (spec v2.9 5.3): a mark that runs down
## the nearest armor piece, its drops `size` m big and strewn over `spread` m.
func splash_blood(at: Vector3, spread: float, size: float) -> void:
	var best: StringName = &""
	var near: float = INF
	for c: StringName in body.plates:
		var d: float = (body.plates[c] as Node3D).global_position.distance_squared_to(at)
		if d < near:
			near = d
			best = c
	if best == &"" or not integrity.marks.has(best):
		return
	AudioManager.play_3d(&"hull_splat", at, size)
	var m: DamageMarks = integrity.marks[best]
	m.add(body.plate_point(best, at), clampf(spread, 0.5, 2.5), clampf(size, 0.02, 0.2), DamageMarks.Type.BLOOD)
	body.show_marks(best, m)


## Where torn flesh `wide` m to each side, flying from `a` to `b` as seen from
## here, comes up against the mech: [after what share of that way, the pane or
## -1 for the hull, the place in the cabin's space], or [].
func in_the_way(a: Vector3, b: Vector3, wide: float) -> Array:
	var cabin: Transform3D = cockpit.global_transform.affine_inverse()
	for k: int in cockpit.glass_regions.size():
		var t: float = cockpit.glass_regions[k].crossing(cabin * a, cabin * b, wide).z - wide / maxf(a.distance_to(b), 0.01)
		if t <= 1.0:
			return [maxf(t, 0.0), k, cabin * a.lerp(b, maxf(t, 0.0))]
	var hit: Dictionary = VfxManager.ray(a, b, Layers.MECH_HITBOX)
	if hit.is_empty() or (hit["collider"] as Node).get_meta(&"damage_target", null) != self:
		return []
	return [a.distance_to(hit["position"] as Vector3) / maxf(a.distance_to(b), 0.01), -1, cabin * (hit["position"] as Vector3)]


## It slaps on there at `way` m/s and leaves its blood; from where and how fast it drops off.
func slapped(pane: int, at: Vector3, way: Vector3, size: float) -> Array:
	var where: Vector3 = cockpit.global_transform * at
	var from: Vector3 = way - get_real_velocity()
	var out: Vector3 = -from.normalized()
	AudioManager.play_3d(&"flesh_slap", where, size * clampf(from.length() / 20.0, 0.2, 1.5))
	if pane < 0:
		splash_blood(where, size, 0.05)
	else:
		var g: GlassRegion = cockpit.glass_regions[pane]
		out = -(cockpit.global_basis * g.local_basis.z)
		if not g.shattered:
			var on: Vector3 = (at - g.local_center) * g.local_basis
			cockpit.splash(pane, Vector2(on.x, on.y), from * (cockpit.global_basis * g.local_basis), size * 0.06, size, RunRng.stream(&"fx").randi() % BloodGouts.SEEDS)
	return [where + out * 0.3, get_real_velocity() + out * 2.0]


## Armor flies off when its part loses its armor or is destroyed, and comes
## back with a repair (spec v2 14). `fly` throws it as debris.
func _sync_plates(fly: bool) -> void:
	for c: StringName in body.armor:
		var gone: bool = integrity.plate_gone(c)
		for mi: MeshInstance3D in body.armor[c]:
			if gone != mi.visible:
				continue
			mi.visible = not gone
			if not (gone and fly):
				continue
			var box: AABB = mi.global_transform * mi.mesh.get_aabb()
			var at: Vector3 = box.get_center()
			var out: Vector3 = _flat(at - global_position).normalized()
			VfxManager.spawn(&"electric_arcs", at, out, 1.0, velocity)
			var city := GameState.city as City
			if city and city.debris:
				city.debris.spawn(at + out, box.size, velocity + out * 10.0 + Vector3.UP * 8.0, body.paint, self)


## Glass cracks spread from where the hit lands, as seen from the seat
## (the windshield layer listens from M8).
func _crack_glass(at: Vector3, amount: float) -> void:
	if rig == null or rig.camera == null:
		return
	var cam: Camera3D = rig.camera
	var uv := Vector2(0.5, 0.5)
	if not cam.is_position_behind(at):
		uv = (cam.unproject_position(at) / get_viewport().get_visible_rect().size).clamp(Vector2.ZERO, Vector2.ONE)
	Events.glass_impact.emit(uv, clampf(amount / 200.0, 0.1, 1.0))


## Repair menu and the running repair, acid burns, sparks in a damaged
## cockpit. While the menu is open, target cycling / arrows / keys 1-7 pick a
## component (suppressing target & power-preset changes), and clicking any part
## on S1 SCHEMATIC in panel mode targets it directly.
func _update_integrity(delta: float) -> void:
	var menu_was_open: bool = integrity.menu_open
	var prev_idx: int = integrity.menu_index
	var started: StringName = &""
	if input.schematic_part != &"":
		started = integrity.direct_repair_pick(input.schematic_part)
	else:
		var confirm: bool = input.repair_pressed or (menu_was_open and input.repair_confirm)
		var step: int = input.cycle_target + (input.repair_cycle if menu_was_open else 0)
		var pick: int = input.repair_pick if menu_was_open else -1
		started = integrity.menu_input(confirm, step, pick, menu_was_open and input.repair_cancel)
	if menu_was_open:
		input.cycle_target = 0
		if input.repair_pick >= 0:
			input.preset_pressed = -1
	if not is_enemy and started == &"" and ((not menu_was_open and integrity.menu_open) or (menu_was_open and integrity.menu_open and integrity.menu_index != prev_idx)):
		if AudioManager.has_event(&"ui_click"):
			AudioManager.play(&"ui_click")
	if started != &"" and not is_enemy:
		Events.mech_repair_started.emit(started)
	var was_repairing: StringName = integrity.repairing
	var burned: Dictionary = integrity.tick(delta)
	if not is_enemy:
		for c: StringName in burned:
			Events.mech_damaged.emit(c, float(burned[c]), DamageInfo.Type.ACID, (body.hitboxes[c] as Node3D).global_position)
	if was_repairing != &"" and integrity.repairing == &"":
		if not is_enemy:
			Events.mech_repaired.emit(was_repairing)
		body.show_marks(was_repairing, integrity.marks[was_repairing])
		_sync_plates(false)
	var sev: float = integrity.severity(&"torso")
	if sev > 0.0 and cockpit:
		_spark_wait -= delta * sev
		if _spark_wait <= 0.0:
			var r: RandomNumberGenerator = RunRng.stream(&"fx")
			_spark_wait = r.randf_range(0.5, 1.6)
			var p: Vector3 = cockpit.global_transform * Vector3(r.randf_range(-1.6, 1.6), r.randf_range(0.3, 1.4), r.randf_range(-1.0, 0.3))
			VfxManager.spawn(&"cockpit_sparks", p, Vector3.UP, 0.6 + sev, velocity)
	if not burned.is_empty():
		_check_integrity()


## Announces newly destroyed components and ends the fight on a loss.
func _check_integrity() -> void:
	for c: StringName in integrity.ids:
		var down: bool = integrity.destroyed(c)
		if down and not bool(_down.get(c, false)):
			var at: Vector3 = (body.hitboxes[c] as Node3D).global_position
			if is_enemy:
				if c == &"left_arm" or c == &"right_arm":
					Events.condition_event.emit(&"WEAPON_DISABLED", callsign)
				elif c == &"legs":
					Events.condition_event.emit(&"LEG_DISABLED", callsign)
				elif c == &"torso":
					Events.condition_event.emit(&"ARMOR_BREACH", callsign)
			else:
				Events.mech_component_destroyed.emit(c)
				sync.on_system_failure()
			VfxManager.spawn(&"explosion", at, Vector3.UP, 0.8, velocity)
			VfxManager.attach(&"smoke_column", body.hitboxes[c] as Node3D, Vector3.ZERO, Vector3.UP, 30.0)
			if rig:
				rig.add_trauma(0.6)
		_down[c] = down
	_sync_plates(true)
	var reason: StringName = integrity.loss_reason()
	if reason != &"" and not destroyed and _phoenix_left > 0:
		_phoenix_left -= 1
		integrity.revive(PHOENIX_SHARE)
		VfxManager.spawn(&"electric_arcs", aim_origin(), Vector3.UP, 3.0)
		if not is_enemy:
			Events.comms.emit("IRONHEART: Phoenix Protocol engaged. Still standing.", 3.0)
		reason = &""
	if reason != &"" and not destroyed:
		_die(reason)


## Veteran+ non-Rival pilot ejection (spec v2.1 3.5): capsule launches, mech
## becomes a wreck, counts as defeated.
func eject() -> void:
	if destroyed or ejected:
		return
	ejected = true
	destroyed = true
	_crouch = 0.0
	controls_enabled = false
	input.clear_all()
	var at: Vector3 = aim_origin() + Vector3.UP * 4.0
	VfxManager.spawn(&"launch_blast", at, Vector3.UP, 2.2)
	VfxManager.attach(&"smoke_column", body.upper_pivot, Vector3.ZERO, Vector3.UP, 30.0)
	Events.comms.emit("CONTROL: Hostile pilot %s ejected! Mech neutralized." % (callsign if callsign != "" else "UNIT"), 2.5)
	Events.enemy_mech_defeated.emit(self, true)


## Qualitative visual damage flags for enemy mechs (spec v2.1 1.5, 3.5; zero HP shown).
func visual_damage_flags() -> Dictionary:
	var missing_plates: bool = false
	var dented: bool = false
	var dangling: bool = false
	for c: StringName in integrity.ids:
		if integrity.plate_gone(c):
			missing_plates = true
		if integrity.marks.has(c) and (integrity.marks[c] as DamageMarks).size() > 0:
			dented = true
	if integrity.destroyed(&"left_arm") or integrity.destroyed(&"right_arm"):
		dangling = true
	var struct_frac: float = integrity.structure / maxf(stats.structure_max, 1.0)
	return {
		"smoke": struct_frac < 0.7 or integrity.damaged(&"torso"),
		"sparks": struct_frac < 0.55 or integrity.damaged(&"reactor"),
		"missing_plates": missing_plates,
		"dented_armor": dented,
		"dangling_parts": dangling,
		"venting_coolant": venting or heat.is_overheated(),
		"disabled_legs": integrity.destroyed(&"legs"),
		"ejected": ejected,
	}


## Spawns a fully configured enemy Mech + EnemyMechAI using the exact same Mech
## controller, hitboxes, weight/power/heat/ammo systems as the player (spec v2.1 3.9).
static func spawn_enemy(parent: Node, p_def: EnemyMechDef, p_profile: PilotProfile, p_pos: Vector3,
		p_seed: int, p_depth: int = 0, p_opponent: Node3D = null, p_rival: bool = false,
		p_loadout: Loadout = null, p_callsign: String = "") -> Mech:
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var m := Mech.new()
	m.is_enemy = true
	m.enemy_def = p_def
	m.pilot_tier = p_profile.tier if p_profile else 0
	m.callsign = p_callsign if p_callsign != "" else (p_def.display_name.to_upper() if p_def else "HOSTILE")
	m.name = "EnemyMech_%s" % m.callsign.replace(" ", "_")
	if p_def:
		m.faction_paint = p_def.faction_color
		m.faction_accent = p_def.accent_color
		m.chassis_scale = bank.silhouette_scale(p_def.chassis_id) if bank else Vector3.ONE
		m.loadout = p_loadout if p_loadout != null else p_def.build_loadout(rng, p_depth, m.pilot_tier, true)
		m.set_meta(&"archetype", String(p_def.archetype))
		m.set_meta(&"threat_rating", p_def.threat_rating + int(p_rival))
		m.set_meta(&"weapon_class", p_def.weapon_class_tag)
	else:
		m.loadout = p_loadout if p_loadout != null else Loadout.starter()
		m.set_meta(&"archetype", "MECH")
		m.set_meta(&"threat_rating", 2)
		m.set_meta(&"weapon_class", "BALLISTIC")
	m.set_meta(&"callsign", m.callsign)
	parent.add_child(m)
	m.global_position = p_pos
	var ai := EnemyMechAI.new()
	ai.name = "EnemyMechAI"
	m.set_controller(ai)
	ai.setup(m, p_def, p_profile, hash([p_seed, &"ai"]), p_opponent, p_rival)
	if not GameState.enemy_mechs.has(m):
		GameState.enemy_mechs.append(m)
	return m


## Reactor breach, cockpit breach or the frame giving out: explosion,
## controls dead, the fight is lost (or enemy mech defeated).
func _die(reason: StringName) -> void:
	destroyed = true
	controls_enabled = false
	input.clear_all()
	integrity.repairing = &""
	integrity.menu_open = false
	var at: Vector3 = (body.hitboxes[&"cockpit" if reason == &"cockpit" else &"reactor"] as Node3D).global_position
	_crouch = 0.0
	body.burn_out()
	VfxManager.spawn(&"explosion_large", at, Vector3.UP, 1.5)
	VfxManager.attach(&"fire", body.upper_pivot, Vector3(0.0, 1.0, 3.0), Vector3.UP, 0.0)
	ImpactDirector.trigger(&"explosion", &"explosion_heavy", at, Vector3.UP, 420.0, &"armor", self)
	if is_enemy:
		Events.enemy_mech_defeated.emit(self, false)
	else:
		if rig:
			rig.add_trauma(1.0)
			rig.kick(deg_to_rad(6.0), deg_to_rad(4.0))
		Events.fight_lost.emit(reason)


## Shove (m/s, decays quickly) and seconds without control, both scaled by
## the weight class's stagger resistance.
func knockback(push: Vector3, stun: float) -> void:
	_push += Vector3(push.x, 0.0, push.z) * stats.stagger_mult
	stun_left = maxf(stun_left, stun * stats.stagger_mult)


func apply_push(push: Vector3) -> void:
	_push += Vector3(push.x, 0.0, push.z) * stats.stagger_mult


## Signal lost: screens black out and the pilot has no control at all
## (no movement, aim, weapons or shield) until it ends; a raised shield
## facing the source shortens it.
func emp(duration: float, from: Vector3) -> void:
	var d: float = duration
	if shield.covers(_flat(aim_direction()), _flat(from - global_position)):
		d *= stats.shield_emp_mult
	emp_left = maxf(emp_left, d)
	if rig:
		rig.add_trauma(0.6)
	if not is_enemy:
		Events.emp_hit.emit(d)


func stunned() -> bool:
	return stun_left > 0.0 or held_by != null


## No control at all (user request): overheated, or put out of action by an
## enemy (signal lost, stunned, held). The mech locks up as it stands: legs,
## hull, arms, hand cursor and the pilot's head.
func disabled() -> bool:
	return stunned() or emp_left > 0.0 or heat.is_overheated()


func grab(holder: Node3D) -> void:
	held_by = holder
	struggle = 0.0
	speed = 0.0
	strafe_speed = 0.0
	velocity = Vector3.ZERO
	if rig:
		rig.add_trauma(0.5)


## Lets go of the mech at `pos` (it falls from there).
func release(pos: Vector3, push: Vector3, stun: float) -> void:
	held_by = null
	struggle = 0.0
	global_position = pos
	velocity = Vector3.ZERO
	knockback(push, stun)


func _follow_holder() -> void:
	global_position = held_by.global_position + Vector3(0.0, -16.0, 0.0)
	velocity = Vector3.ZERO
	speed = 0.0
	strafe_speed = 0.0


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# --- shield ------------------------------------------------------------------

func shield_center() -> Vector3:
	return body.upper_pivot.global_position


## ProjectileManager hook: 0 pass, 1 blocked, 2 reflected (perfect block on
## acid). Only hits from inside the front arc count.
func intercept_projectile(from: Vector3, to: Vector3, info: DamageInfo) -> int:
	if not shield.raised:
		return 0
	var c: Vector3 = shield_center()
	if from.distance_to(c) <= stats.shield_radius:
		return 0
	var hit: PackedVector3Array = Geometry3D.segment_intersects_sphere(from, to, c, stats.shield_radius)
	if hit.is_empty():
		return 0
	var to_threat: Vector3 = from - c
	to_threat.y = 0.0
	var facing: Vector3 = aim_direction()
	facing.y = 0.0
	if not shield.covers(facing, to_threat):
		return 0
	var perfect: bool = shield.is_perfect()
	shield.absorb(info.amount, false)
	if not is_enemy:
		if shield.is_broken():
			Events.mech_shield_broken.emit()
		Events.mech_shield_blocked.emit(perfect)
	_hit_shield(hit[0])
	VfxManager.spawn(&"shield_hit", hit[0], (hit[0] - c).normalized(), 1.0)
	if rig:
		rig.add_trauma(0.08)
	if perfect and info.type == DamageInfo.Type.ACID:
		return 2
	return 1


## Where reflected projectiles home: the targeted part, if any.
func reflect_target() -> Node3D:
	return target_node


func _build_shield() -> void:
	_shield_mat = ShaderMaterial.new()
	_shield_mat.shader = load("res://shaders/shield.gdshader") as Shader
	_shield_mat.set_shader_parameter(&"arc_cos", cos(deg_to_rad(stats.shield_arc_deg * 0.5)))
	_shield_mesh = MeshUtil.add(MeshUtil.from_scene(SHIELD_MODEL), _shield_mat, body.upper_pivot)
	_shield_mesh.name = "Shield"
	_shield_mesh.scale = Vector3.ONE * stats.shield_radius
	_shield_mesh.extra_cull_margin = stats.shield_radius * 0.3  # plates on their way in
	_shield_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shield_mesh.visible = false
	_shield_hits.resize(SHIELD_HITS)
	_shield_hits.fill(Vector4(0.0, 0.0, 0.0, 99.0))


## The plates round `at` flare up and recoil, and the blow's wave runs over the others.
func _hit_shield(at: Vector3) -> void:
	if _shield_hits[0].w < 0.12:  # a stream of fire: one wave after the other
		return
	var d: Vector3 = (body.upper_pivot.global_transform.affine_inverse() * at).normalized()
	_shield_hits.pop_back()
	_shield_hits.push_front(Vector4(d.x, d.y, d.z, 0.0))


func _update_shield_visual(delta: float) -> void:
	_shield_up = move_toward(_shield_up, 1.0 if shield.raised else 0.0, delta / SHIELD_TIME)
	for i: int in SHIELD_HITS:
		_shield_hits[i].w += delta
	_shield_mesh.visible = _shield_up > 0.0
	if _shield_mesh.visible:
		_shield_mat.set_shader_parameter(&"up", _shield_up)
		_shield_mat.set_shader_parameter(&"hits", _shield_hits)
		_shield_mat.set_shader_parameter(&"strength", clampf(shield.capacity / maxf(shield.effective_max(), 1.0), 0.0, 1.0))


# --- debug -------------------------------------------------------------------

## DebugOverlay --capture-setup hook (comma-separated names). "weapons":
## hold shield + rotary fire; "close": stand 110 m from the monster. Both
## drop the controller and aim at the monster's chest. "sensors": sensors
## at 10%; "glass": cracks, blood and dust on the windshield; "marks":
## a dozen damage marks of every type on each plate.
func debug_capture_setup(setup: String) -> void:
	var names: PackedStringArray = setup.split(",")
	if names.has("marks"):
		var r: RandomNumberGenerator = RunRng.stream(&"fx")
		for c: StringName in body.plates:
			var mi: MeshInstance3D = body.plates[c]
			var box: AABB = mi.mesh.get_aabb()
			for i: int in 12:
				var at: Vector3 = mi.global_transform * (box.position + box.size * Vector3(r.randf(), r.randf(), r.randf()))
				_mark_plate(c, DamageInfo.make(0.0, [0, 5, 2][i % 3], at, Vector3.ZERO, null), r.randf_range(40.0, 400.0))
	if names.has("sensors"):
		integrity.hp[&"sensors"] = integrity.max_hp(&"sensors") * 0.1
	if names.has("repair_menu"):
		integrity.hp[&"left_arm"] = integrity.max_hp(&"left_arm") * 0.28
		integrity.hp[&"torso"] = integrity.max_hp(&"torso") * 0.52
		integrity.hp[&"legs"] = integrity.max_hp(&"legs") * 0.0
		integrity.menu_open = true
		integrity.menu_index = integrity.ids.find(&"torso")
	if names.has("thermal"):
		stats.thermal = 1.0
	if names.has("support"):  # artillery on the monster half a second in
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			support.mark = GameState.monster.global_position if GameState.monster else global_position
			support.call_in(0))
	if names.has("glass"):
		Events.glass_impact.emit(Vector2(0.66, 0.32), 0.7)
		Events.glass_impact.emit(Vector2(0.18, 0.62), 0.35)
		Events.glass_splatter.emit(&"blood", 0.45)
		Events.glass_splatter.emit(&"dust", 0.35)
	if not (names.has("weapons") or names.has("close")):
		return
	if controller:
		controller.queue_free()
		controller = null
	var mon: Node3D = GameState.monster
	if mon == null:
		return
	if names.has("close"):
		var fwd: Vector3 = -mon.global_basis.z
		global_position = mon.global_position + fwd * 110.0 + mon.global_basis.x * 25.0
		legs_heading = atan2(fwd.x, fwd.z)
	var chest: Vector3 = mon.global_position + Vector3(0.0, 40.0, 0.0)
	input.aim_target = chest
	if names.has("weapons"):
		input.shield = true
		input.fire_right = true


## F5: back to full health, repair and dash charges, full jets, overdrive
## ready.
func debug_heal() -> void:
	integrity = MechIntegrity.new(stats, GameState.difficulty.repair_charges + int(stats.extra_repair_charges))
	_down.clear()
	boost.charges = boost.max_charges
	jets.fuel = 1.0
	overdrive.reset()


## Damage multiplier on everything the mech deals (spec v2 9 module
## effects): bonuses for fire, standing still, rain, missing structure
## (Last Stand) and reactor HP (Colossus Heart).
func damage_mult(type: int) -> float:
	var m: float = 1.0 + stats.damage_bonus + stats.rain_damage_bonus * WeatherManager.rain
	if type == DamageInfo.Type.FIRE:
		m += stats.fire_damage_bonus
	if absf(speed) + absf(strafe_speed) < STILL_SPEED:
		m += stats.still_damage_bonus
	if stats.last_stand > 0.0:
		m += stats.last_stand * (1.0 - integrity.structure / maxf(stats.structure_max, 1.0))
	if stats.reactor_rage > 0.0:
		m += stats.reactor_rage * (1.0 - integrity.fraction(&"reactor"))
	return m * sync.damage_mult()


## Module effects carried by a round: weak-point bonus and ignition.
func module_effects(info: DamageInfo) -> void:
	info.weak_mult = 1.0 + stats.weak_damage_bonus
	info.ignite = stats.ignite_chance


## Passive module effects: heat, nanite repair, the shock aura, and the
## thermal signature on the monster.
func _update_modules(delta: float) -> void:
	heat.add(stats.passive_heat * delta)
	if stats.repair_regen > 0.0:
		integrity.regen(stats.repair_regen * delta)
	if stats.aura_dps > 0.0:
		_aura_clock += delta
		if _aura_clock >= AURA_TICK:
			_aura_clock = 0.0
			var mon: Node3D = GameState.monster
			if mon and mon.global_position.distance_to(global_position) < stats.aura_radius + 20.0:
				var info := DamageInfo.make(stats.aura_dps * AURA_TICK * damage_mult(DamageInfo.Type.SHOCK), DamageInfo.Type.SHOCK, global_position, Vector3.UP, self)
				Combat.explode(get_world_3d().direct_space_state, global_position + Vector3.UP * 12.0, stats.aura_radius, info, Layers.MONSTER_HITBOX, false)
				VfxManager.spawn(&"electric_arcs", global_position + Vector3.UP * 18.0, Vector3.UP, 1.5, velocity)
	if stats.thermal > 0.0 and not _thermal_shown and GameState.monster and GameState.monster.has_method(&"set_thermal"):
		_thermal_shown = true
		GameState.monster.call(&"set_thermal", true)


## Swaps one arm's weapon (-1 left, 1 right; debug keys and tests, the
## hangar later) and resolves the stats again for the new weight and power
## draw. Dash charges and jets refill.
func equip(side: int, w: WeaponStats) -> void:
	var slot: StringName = &"left_arm" if side < 0 else &"right_arm"
	loadout = Loadout.from_dict(loadout.to_dict())  # never the run's own
	loadout.equip(slot, ModuleInstance.make(w.id))
	stats = StatResolver.resolve(base_stats, loadout, RunState.relics if RunState.active else ([] as Array[StringName]),
		RunState.consumables if RunState.active else ([] as Array[StringName]), RunState.extras() if RunState.active else ([] as Array[RelicDef]))
	boost.configure(stats)
	jets.configure(stats)
	power.supply = stats.power_supply
	weapons.equip(MechWeapons.LEFT, StatResolver.arm(loadout, &"left_arm"))
	weapons.equip(MechWeapons.RIGHT, StatResolver.arm(loadout, &"right_arm"))


## F1 / F2: the next one-handed arm weapon in the catalog on the left /
## right arm.
func debug_cycle_weapon(side: int) -> void:
	var arms: Array[WeaponStats] = []
	for d: ModuleDef in ItemCatalog.get_catalog().modules:
		if d.slot == ModuleDef.Slot.ARM and not d.two_handed:
			arms.append(d.weapon)
	var i: int = arms.map(func(w: WeaponStats) -> StringName: return w.id).find(weapons.arm(side).stats.id)
	equip(side, arms[(i + 1) % arms.size()])


## F4: jump to the ground under the crosshair (at most 400 m out, stopping
## 10 m short of what it hits).
func debug_teleport() -> void:
	var from: Vector3 = aim_origin()
	var to: Vector3 = weapons.aim_point
	if not to.is_finite() or from.distance_to(to) > 400.0:
		to = from + aim_direction() * 400.0
	to -= (to - from).normalized() * 10.0
	global_position = Vector3(to.x, maxf(to.y - 20.0, 0.0), to.z)
	velocity = Vector3.ZERO
	speed = 0.0
	strafe_speed = 0.0


func debug_lines() -> PackedStringArray:
	var parts: PackedStringArray = []
	for c: StringName in integrity.ids:
		parts.append("%s %d%%" % [c, int(integrity.fraction(c) * 100.0)])
	return PackedStringArray([
		"MECH ground %.1f m/s (legs %.1f)  heading %.0f°  torso yaw %.0f° pitch %.0f°" % [ground_speed(), speed, rad_to_deg(legs_heading),
			rad_to_deg(torso.yaw), rad_to_deg(torso.pitch)],
		"dash %d/%d (%.0f%%)%s  jets %.0f%%%s  %s%s" % [boost.charges, boost.max_charges, boost.recharge * 100.0,
			"  DASHING" if boost.is_active() else "", jets.fuel * 100.0, " FIRING" if jets.active else "",
			"SLIDE" if sliding() else "", "  SLAM" if slamming else ""],
		"power W %.2f S %.2f M %.2f  heat %.0f%%%s%s" % [power.allocation.x, power.allocation.y, power.allocation.z, heat.fraction() * 100.0,
			"  OVERHEAT" if heat.is_overheated() else "", "  VENT" if venting else ""],
		"shield %.0f/%.0f%s  ammo %d  charge %.2f  target %s %s" % [shield.capacity, shield.effective_max(), " UP" if shield.raised else "",
			int(weapons.ammo), weapons.charge(), target_id, LockOn.State.keys()[weapons.lock.state]],
		"arms L %s %s  R %s %s  weight %.0f/%.0f t %s  draw %.0f/%.0f  overdrive %s %.1fs" % [weapons.left.stats.id, weapons.left.status(),
			weapons.right.stats.id, weapons.right.status(), stats.loadout_weight, stats.weight_capacity,
			StatResolver.WeightClass.keys()[stats.weight_class], stats.power_draw, stats.reactor_output,
			Overdrive.State.keys()[overdrive.state], overdrive.left],
		"stun %.1f  emp %.1f%s" % [stun_left, emp_left, "  HELD (struggle %.0f%%)" % (struggle * 100.0) if held_by else ""],
		"structure %d/%d  repair x%d %s  %s" % [int(integrity.structure), int(stats.structure_max), integrity.charges, integrity.repairing, "  ".join(parts)],
	])
