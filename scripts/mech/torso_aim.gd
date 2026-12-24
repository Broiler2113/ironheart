class_name TorsoAim
extends RefCounted
## Torso twist (yaw relative to the legs) and pitch, following a target with
## a critically damped response: it trails a steady turn by `response`
## seconds and never overshoots (spec v2.2 2.4: aim lag at most about 80 ms;
## weight comes from sound, camera and recoil, not aim lag). Targets and
## values are clamped to the twist and pitch limits. All angles in radians.

var yaw: float = 0.0
var pitch: float = 0.0
var target_yaw: float = 0.0
var target_pitch: float = 0.0
var yaw_vel: float = 0.0
var pitch_vel: float = 0.0

var yaw_limit: float = 0.0
var pitch_min: float = 0.0
var pitch_max: float = 0.0
var response: float = 0.0


## A yaw limit of 180 degrees or more lets the torso turn all the way round.
func configure(stats: MechStats) -> void:
	yaw_limit = deg_to_rad(stats.torso_yaw_limit_deg) if stats.torso_yaw_limit_deg < 180.0 else INF
	pitch_min = deg_to_rad(stats.torso_pitch_min_deg)
	pitch_max = deg_to_rad(stats.torso_pitch_max_deg)
	response = maxf(stats.torso_response, 0.001)


func add_input(d_yaw: float, d_pitch: float) -> void:
	set_target(target_yaw + d_yaw, target_pitch + d_pitch)


func set_target(new_yaw: float, new_pitch: float) -> void:
	target_yaw = clampf(new_yaw, -yaw_limit, yaw_limit)
	target_pitch = clampf(new_pitch, pitch_min, pitch_max)


## Stops dead where it points.
func halt() -> void:
	target_yaw = yaw
	target_pitch = pitch
	yaw_vel = 0.0
	pitch_vel = 0.0


## Legs turned by d_heading: keep the aim stable in world space where the
## twist limit allows it.
func on_legs_turned(d_heading: float) -> void:
	target_yaw = clampf(target_yaw - d_heading, -yaw_limit, yaw_limit)
	yaw = clampf(yaw - d_heading, -yaw_limit, yaw_limit)


func update(delta: float) -> void:
	var y: Vector2 = damp(yaw, target_yaw, yaw_vel, response, delta)
	yaw = y.x
	yaw_vel = y.y
	var p: Vector2 = damp(pitch, target_pitch, pitch_vel, response, delta)
	pitch = p.x
	pitch_vel = p.y
	if yaw_limit == INF and absf(yaw) > TAU:  # whole turns: keep the numbers small
		var k: float = roundf(yaw / TAU) * TAU
		yaw -= k
		target_yaw -= k
	if absf(yaw) > yaw_limit:
		yaw = signf(yaw) * yaw_limit
		yaw_vel = 0.0
	if pitch < pitch_min or pitch > pitch_max:
		pitch = clampf(pitch, pitch_min, pitch_max)
		pitch_vel = 0.0


## One critically damped step toward `target` (stable for any delta):
## (value, velocity). A target moving at a constant rate is trailed by
## `lag` seconds.
static func damp(value: float, target: float, vel: float, lag: float, delta: float) -> Vector2:
	var omega: float = 2.0 / lag
	var x: float = omega * delta
	var e: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change: float = value - target
	var temp: float = (vel + omega * change) * delta
	return Vector2(target + (change + temp) * e, (vel - omega * temp) * e)
