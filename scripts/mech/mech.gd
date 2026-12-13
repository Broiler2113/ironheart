class_name Mech
extends CharacterBody3D
## The player's mech. Legs heading drives travel; the torso twists and
## pitches independently (spring-damped) to aim; the cockpit camera rides on
## the torso. Commands come from a MechInput filled by a controller
## (PlayerInput for the player, BotPilot in automated playthroughs).

const STATS_PATH: String = "res://data/mech/mech_stats.tres"

var stats: MechStats = null
var input := MechInput.new()
var controller: Node = null
var torso := TorsoAim.new()
var boost := BoostSystem.new()
var body: MechBody = null
var cockpit: Cockpit = null
var rig: CameraRig = null

var legs_heading: float = 0.0
var speed: float = 0.0
var controls_enabled: bool = true
var terrain_mult: float = 1.0

var _stride: float = 0.0
var _stride_phase: float = 0.0
var _foot_side: int = 1
var _was_on_floor: bool = true
var _fall_speed: float = 0.0


func _ready() -> void:
	stats = load(STATS_PATH) as MechStats
	torso.configure(stats)
	boost.configure(stats)
	collision_layer = Layers.MECH_BODY
	collision_mask = Layers.WORLD | Layers.BUILDINGS | Layers.MONSTER_BODY
	floor_snap_length = 2.5
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 5.5
	cap.height = 28.0
	cs.shape = cap
	cs.position = Vector3(0.0, 14.5, 0.0)
	add_child(cs)

	body = MechBody.new()
	body.name = "Body"
	add_child(body)
	body.build()
	cockpit = Cockpit.new()
	cockpit.name = "Cockpit"
	body.cockpit_anchor.add_child(cockpit)
	cockpit.build()
	rig = CameraRig.new()
	rig.name = "Head"
	cockpit.add_child(rig)
	rig.setup(stats, cockpit.eye_position)

	if controller == null:
		var p := PlayerInput.new()
		p.name = "PlayerInput"
		set_controller(p)
	_pose(0.0)


## Replaces the input source (PlayerInput or BotPilot). The node needs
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
	if controller and controls_enabled:
		controller.call(&"poll", delta)
	elif not controls_enabled:
		input.clear_all()
	_update_aim(delta)
	_update_movement(delta)
	_pose(delta)
	rig.update_rig(delta, input.look_delta, input.free_look, absf(speed) < 0.2)


# --- aim ---------------------------------------------------------------------

func aim_origin() -> Vector3:
	return body.cockpit_anchor.global_position


## World-space direction the torso and weapons point at (ignores free-look).
func aim_direction() -> Vector3:
	return -body.upper_pivot.global_basis.z


func torso_world_yaw() -> float:
	return legs_heading + torso.yaw


func _update_aim(delta: float) -> void:
	if input.aim_target.is_finite():
		var to: Vector3 = input.aim_target - aim_origin()
		var world_yaw: float = atan2(-to.x, -to.z)
		var pitch: float = atan2(to.y, Vector2(to.x, to.z).length())
		torso.set_target(wrapf(world_yaw - legs_heading, -PI, PI), pitch)
	else:
		torso.add_input(input.aim_delta.x, input.aim_delta.y)
	torso.update(delta)


# --- movement ----------------------------------------------------------------

## Combined multiplier for walk speed and turn rate.
func mobility_mult() -> float:
	return terrain_mult


func boost_enabled() -> bool:
	return true


func boost_regen_mult() -> float:
	return 1.0


func boost_strength() -> float:
	return 1.0


func _update_movement(delta: float) -> void:
	var mob: float = mobility_mult()
	var d_heading: float = -input.turn * deg_to_rad(stats.leg_turn_rate_deg) * mob * delta
	legs_heading = wrapf(legs_heading + d_heading, -PI, PI)
	torso.on_legs_turned(d_heading)

	var target_speed: float = input.move * stats.walk_speed * mob
	var accelerating: bool = absf(target_speed) > absf(speed) and (signf(target_speed) == signf(speed) or absf(speed) < 0.05)
	var rate: float = stats.walk_speed / (stats.accel_time if accelerating else stats.decel_time)
	speed = move_toward(speed, target_speed, rate * delta)
	var fwd := Vector3(-sin(legs_heading), 0.0, -cos(legs_heading))
	var hv: Vector3 = fwd * speed

	if input.boost_pressed and boost_enabled() and boost.try_start(_boost_direction()):
		Events.mech_boosted.emit()
		rig.fov_kick()
		rig.kick(deg_to_rad(-1.5), 0.0)
		rig.add_trauma(0.15)
	boost.update(delta, boost_regen_mult())
	if boost.is_active():
		var t: float = boost.elapsed / boost.duration
		hv = boost.direction * stats.boost_speed * boost_strength() * lerpf(1.0, 0.55, t)
		speed = fwd.dot(hv) * 0.3

	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= stats.gravity * delta
	_fall_speed = -velocity.y
	move_and_slide()

	var on_floor: bool = is_on_floor()
	if on_floor and not _was_on_floor and _fall_speed > 6.0:
		rig.kick(deg_to_rad(clampf(_fall_speed * 0.15, 0.5, 3.0)), 0.0)
		rig.add_trauma(clampf(_fall_speed * 0.02, 0.0, 0.4))
	_was_on_floor = on_floor

	var moved: float = Vector2(get_real_velocity().x, get_real_velocity().z).length() * delta
	if on_floor and not boost.is_active() and moved > 0.0:
		_stride += moved
		_stride_phase += moved / stats.stride_length * PI
		if _stride >= stats.stride_length:
			_stride -= stats.stride_length
			_footstep()


func _boost_direction() -> Vector3:
	var yaw: float = torso_world_yaw()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var d: Vector3 = fwd * input.move + right * input.turn
	if d.length_squared() < 0.01:
		d = -fwd
	return d.normalized()


func _footstep() -> void:
	_foot_side = -_foot_side
	var right := Vector3(cos(legs_heading), 0.0, -sin(legs_heading))
	var foot: Vector3 = global_position + right * 3.8 * float(_foot_side)
	var strength: float = clampf(absf(speed) / stats.walk_speed, 0.3, 1.0)
	rig.footstep(_foot_side, strength)
	rig.add_trauma(stats.footstep_trauma * strength)
	Events.mech_footstep.emit(foot, _foot_side)


func _pose(_delta: float) -> void:
	var moving: float = clampf(absf(speed) / maxf(stats.walk_speed, 0.01), 0.0, 1.0)
	body.pose(legs_heading, torso_world_yaw(), torso.pitch, _stride_phase, moving)


# --- debug -------------------------------------------------------------------

func debug_lines() -> PackedStringArray:
	return PackedStringArray([
		"MECH speed %.1f m/s  heading %.0f°  torso yaw %.0f° pitch %.0f°" % [speed, rad_to_deg(legs_heading), rad_to_deg(torso.yaw), rad_to_deg(torso.pitch)],
		"boost fuel %.0f/%.0f%s" % [boost.fuel, boost.fuel_max, "  BOOSTING" if boost.is_active() else ""],
	])
