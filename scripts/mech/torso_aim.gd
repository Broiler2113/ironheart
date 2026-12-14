class_name TorsoAim
extends RefCounted
## Torso twist (yaw relative to the legs) and pitch, driven toward a target by
## a spring-damper so quick flicks feel heavy. Targets and values are clamped
## to the twist and pitch limits. All angles in radians.

var yaw: float = 0.0
var pitch: float = 0.0
var target_yaw: float = 0.0
var target_pitch: float = 0.0
var yaw_vel: float = 0.0
var pitch_vel: float = 0.0

var yaw_limit: float = 0.0
var pitch_min: float = 0.0
var pitch_max: float = 0.0
var stiffness: float = 0.0
var damping: float = 0.0


## A yaw limit of 180 degrees or more lets the torso turn all the way round.
func configure(stats: MechStats) -> void:
	yaw_limit = deg_to_rad(stats.torso_yaw_limit_deg) if stats.torso_yaw_limit_deg < 180.0 else INF
	pitch_min = deg_to_rad(stats.torso_pitch_min_deg)
	pitch_max = deg_to_rad(stats.torso_pitch_max_deg)
	stiffness = stats.torso_stiffness
	damping = stats.torso_damping


func add_input(d_yaw: float, d_pitch: float) -> void:
	set_target(target_yaw + d_yaw, target_pitch + d_pitch)


func set_target(new_yaw: float, new_pitch: float) -> void:
	target_yaw = clampf(new_yaw, -yaw_limit, yaw_limit)
	target_pitch = clampf(new_pitch, pitch_min, pitch_max)


## Legs turned by d_heading: keep the aim stable in world space where the
## twist limit allows it.
func on_legs_turned(d_heading: float) -> void:
	target_yaw = clampf(target_yaw - d_heading, -yaw_limit, yaw_limit)
	yaw = clampf(yaw - d_heading, -yaw_limit, yaw_limit)


func update(delta: float) -> void:
	yaw_vel += (stiffness * (target_yaw - yaw) - damping * yaw_vel) * delta
	pitch_vel += (stiffness * (target_pitch - pitch) - damping * pitch_vel) * delta
	yaw += yaw_vel * delta
	pitch += pitch_vel * delta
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
