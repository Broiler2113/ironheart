class_name CameraRig
extends Node3D
## The pilot's head inside the cockpit. Layers, each scaled by accessibility
## settings: free-look, footstep bob and sway, trauma shake (trauma squared
## into noise), boost and landing kicks, idle breathing, FOV kick, and the
## zoom of a weapon's alt-fire (`zoom`, a field of view multiplier).

var stats: MechStats = null
var camera: Camera3D = null
var blur := MotionBlur.new()
var look: Vector2 = Vector2.ZERO  ## free-look offset, x = yaw, y = pitch (radians)
var trauma: float = 0.0
var zoom: float = 1.0
## Panel mode held: the head eases down to the console (panel 0..1).
var panel_on: bool = false
var panel: float = 0.0
## The mech is disabled: the pilot's head stays where it is (shakes still show).
var frozen: bool = false

var _base_pos: Vector3 = Vector3.ZERO
var _bob: Vector3 = Vector3.ZERO
var _bob_vel: Vector3 = Vector3.ZERO
var _kick: Vector3 = Vector3.ZERO
var _kick_vel: Vector3 = Vector3.ZERO
var _fov_kick: float = 0.0
var _zoom: float = 1.0
var _t: float = 0.0
var _noise := FastNoiseLite.new()


func setup(mech_stats: MechStats, eye_pos: Vector3) -> void:
	stats = mech_stats
	_base_pos = eye_pos
	position = eye_pos
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = 0.05
	camera.far = 12000.0  # the mountains past a Large map's far edge
	camera.cull_mask &= ~Layers.RENDER_OWN_HULL
	camera.fov = Settings.vertical_fov(Settings.fov)
	camera.compositor = Compositor.new()
	camera.compositor.compositor_effects = [blur]
	add_child(camera)
	camera.make_current()
	_noise.seed = 1337
	_noise.frequency = 0.9
	Events.camera_trauma.connect(_on_camera_trauma)


func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


## side: -1 left foot, 1 right foot. strength 0..1.
func footstep(side: int, strength: float) -> void:
	_bob_vel.y -= stats.step_bob * 14.0 * strength
	_kick_vel.z += float(side) * deg_to_rad(stats.step_roll_deg) * 9.0 * strength


## Rotational kick (radians) for boosts, landings and recoil.
func kick(pitch_rad: float, roll_rad: float) -> void:
	_kick_vel += Vector3(pitch_rad, 0.0, roll_rad) * 10.0


## A gun's recoil shoves the pilot back into the seat (m/s).
func shove_back(speed: float) -> void:
	_bob_vel.z += speed


func fov_kick() -> void:
	_fov_kick = stats.boost_fov_kick


## Called by ImpactDirector's CameraImpact subscriber (trauma already scaled/budgeted).
func apply_camera_impact(trauma_add: float, kick_deg: Vector3, fov_punch_deg: float) -> void:
	if trauma_add > 0.0:
		add_trauma(trauma_add)
	if kick_deg.length_squared() > 0.00001:
		_kick_vel += Vector3(deg_to_rad(kick_deg.x), deg_to_rad(kick_deg.y), deg_to_rad(kick_deg.z)) * 10.0
	if absf(fov_punch_deg) > 0.001:
		_fov_kick = clampf(_fov_kick + fov_punch_deg, -12.0, 14.0)


func update_rig(delta: float, look_input: Vector2, free_look_active: bool, idle: bool) -> void:
	blur.step = get_process_delta_time()
	blur.enabled = Settings.motion_blur
	if frozen:
		pass
	elif free_look_active:
		var yl: float = deg_to_rad(stats.head_yaw_limit_deg)
		var pl: float = deg_to_rad(stats.head_pitch_limit_deg)
		look = Vector2(clampf(look.x + look_input.x, -yl, yl), clampf(look.y + look_input.y, -pl, pl))
	else:
		look = look.lerp(Vector2.ZERO, 1.0 - exp(-stats.head_return_speed * delta))
	const K: float = 90.0
	const C: float = 14.0
	_bob_vel += (-K * _bob - C * _bob_vel) * delta
	_bob += _bob_vel * delta
	_kick_vel += (-K * _kick - C * _kick_vel) * delta
	_kick += _kick_vel * delta
	trauma = maxf(trauma - stats.trauma_decay * delta, 0.0)
	_t += delta
	var shake: float = trauma * trauma * Settings.camera_shake
	var f: float = _t * 28.0
	var shake_rot := Vector3(_noise.get_noise_2d(f, 0.0), _noise.get_noise_2d(f, 50.0), _noise.get_noise_2d(f, 100.0)) * deg_to_rad(stats.shake_max_deg) * shake
	var shake_off := Vector3(_noise.get_noise_2d(f, 150.0), _noise.get_noise_2d(f, 200.0), 0.0) * stats.shake_max_offset * shake
	var breath: float = sin(_t * 1.7) * stats.breathing_amp * (1.0 if idle else 0.35) * Settings.head_bob
	position = _base_pos + _bob * Settings.head_bob + shake_off + Vector3(0.0, breath, 0.0)
	var kick_scale: float = Settings.camera_shake
	if not frozen:
		panel = move_toward(panel, 1.0 if panel_on else 0.0, delta / maxf(stats.panel_ease_time, 0.01))
	var down: float = -deg_to_rad(stats.panel_pitch_deg) * smoothstep(0.0, 1.0, panel)
	rotation = Vector3(look.y + down + _kick.x * kick_scale + shake_rot.x, look.x + _kick.y * kick_scale + shake_rot.y, _kick.z * Settings.head_bob + shake_rot.z)
	_fov_kick = move_toward(_fov_kick, 0.0, delta * 22.0)
	_zoom = move_toward(_zoom, zoom, delta * 4.0)
	camera.fov = Settings.vertical_fov(Settings.fov * _zoom + _fov_kick)


func _on_camera_trauma(amount: float, world_pos: Vector3) -> void:
	var falloff: float = 1.0
	if world_pos.is_finite():
		falloff = clampf(1.0 - global_position.distance_to(world_pos) / 450.0, 0.0, 1.0)
		falloff *= falloff
	add_trauma(amount * falloff)
