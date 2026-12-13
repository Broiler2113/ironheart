class_name MechBody
extends Node3D
## Visual rig of the mech built from primitives: legs (rotated to the legs
## heading), torso twist pivot, pitch pivot carrying arms, weapons and the
## cockpit, plus one Area3D hitbox per damage component. -Z is forward.

const COMPONENT_HITBOXES: Dictionary = {
	# component: [parent ("upper" or "legs"), position, box size]
	&"cockpit": ["upper", Vector3(0.0, 3.0, -3.6), Vector3(5.5, 3.6, 4.5)],
	&"sensors": ["upper", Vector3(0.0, 5.6, -1.2), Vector3(3.0, 1.6, 3.0)],
	&"torso": ["upper", Vector3(0.0, -0.2, 1.2), Vector3(10.0, 6.6, 7.6)],
	&"reactor": ["upper", Vector3(0.0, 0.2, 5.4), Vector3(5.0, 4.0, 2.6)],
	&"right_arm": ["upper", Vector3(7.4, -0.6, -4.5), Vector3(3.6, 4.2, 13.0)],
	&"left_arm": ["upper", Vector3(-7.4, -0.6, -4.5), Vector3(3.6, 4.2, 13.0)],
	&"legs": ["legs", Vector3(0.0, 7.5, 0.0), Vector3(9.0, 15.0, 6.5)],
}

var legs_pivot: Node3D
var torso_pivot: Node3D
var upper_pivot: Node3D
var cockpit_anchor: Node3D
var rotary_barrels: Node3D
var rotary_muzzle: Marker3D
var plasma_muzzle: Marker3D
var plasma_glow: MeshInstance3D
var bunker_spike: MeshInstance3D
var missile_ports: Array[Marker3D] = []
var thrusters: Array[Node3D] = []
var hitboxes: Dictionary = {}  ## component -> Area3D

var _hips: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _plasma_mat: StandardMaterial3D


func build() -> void:
	var hull := MeshUtil.mat(Color(0.32, 0.34, 0.36), 0.55, 0.6)
	var dark := MeshUtil.mat(Color(0.14, 0.15, 0.16), 0.6, 0.7)
	var accent := MeshUtil.mat(Color(0.85, 0.42, 0.12), 0.5, 0.3)
	var glow := MeshUtil.mat(Color(1.0, 0.5, 0.2), 0.4, 0.0, Color(1.0, 0.45, 0.15), 3.0)

	legs_pivot = MeshUtil.pivot("Legs", self)
	MeshUtil.box(Vector3(8.0, 3.0, 6.0), hull, legs_pivot, Vector3(0.0, 14.5, 0.0))
	for side: int in [-1, 1]:
		var hip := MeshUtil.pivot("Hip", legs_pivot, Vector3(3.8 * side, 14.0, 0.0))
		MeshUtil.box(Vector3(2.8, 8.0, 3.2), hull, hip, Vector3(0.0, -4.0, 0.0))
		MeshUtil.box(Vector3(3.2, 1.2, 3.6), accent, hip, Vector3(0.0, -0.4, 0.0))
		var knee := MeshUtil.pivot("Knee", hip, Vector3(0.0, -7.8, 0.0))
		MeshUtil.box(Vector3(2.4, 6.4, 2.6), dark, knee, Vector3(0.0, -3.0, 0.0))
		MeshUtil.box(Vector3(4.4, 1.4, 7.0), hull, knee, Vector3(0.0, -5.6, -0.6))
		_hips.append(hip)
		_knees.append(knee)

	torso_pivot = MeshUtil.pivot("Torso", self, Vector3(0.0, 15.5, 0.0))
	MeshUtil.cylinder(2.6, 3.0, 3.0, dark, torso_pivot, Vector3(0.0, 1.5, 0.0))
	upper_pivot = MeshUtil.pivot("Upper", torso_pivot, Vector3(0.0, 7.0, 0.0))
	MeshUtil.box(Vector3(10.0, 6.6, 7.6), hull, upper_pivot, Vector3(0.0, -0.2, 1.2))
	MeshUtil.box(Vector3(6.0, 2.0, 2.4), dark, upper_pivot, Vector3(0.0, -2.6, 5.4))
	MeshUtil.sphere(1.3, accent, upper_pivot, Vector3(0.0, 5.4, -1.2), 12)
	cockpit_anchor = MeshUtil.pivot("CockpitAnchor", upper_pivot, Vector3(0.0, 3.0, -3.6))
	MeshUtil.box(Vector3(5.6, 0.5, 4.6), hull, upper_pivot, Vector3(0.0, 5.0, -3.5))

	# Right arm: rotary cannon.
	var r_arm := MeshUtil.pivot("RightArm", upper_pivot, Vector3(7.4, 0.4, 0.0))
	MeshUtil.box(Vector3(3.8, 3.8, 4.4), hull, r_arm)
	MeshUtil.box(Vector3(2.8, 2.8, 8.0), dark, r_arm, Vector3(0.0, -1.0, -4.5))
	rotary_barrels = MeshUtil.pivot("Barrels", r_arm, Vector3(0.0, -1.0, -11.0))
	for i: int in 6:
		var a: float = TAU * float(i) / 6.0
		MeshUtil.cylinder(0.28, 0.28, 6.0, dark, rotary_barrels, Vector3(cos(a) * 0.7, sin(a) * 0.7, 0.0), Vector3(90.0, 0.0, 0.0), 6)
	MeshUtil.cylinder(1.1, 1.1, 1.2, accent, rotary_barrels, Vector3(0.0, 0.0, 2.6), Vector3(90.0, 0.0, 0.0))
	rotary_muzzle = Marker3D.new()
	rotary_muzzle.position = Vector3(0.0, -1.0, -14.2)
	r_arm.add_child(rotary_muzzle)

	# Left arm: plasma cannon with the pile bunker underneath.
	var l_arm := MeshUtil.pivot("LeftArm", upper_pivot, Vector3(-7.4, 0.4, 0.0))
	MeshUtil.box(Vector3(3.8, 3.8, 4.4), hull, l_arm)
	MeshUtil.cylinder(1.25, 1.4, 9.0, dark, l_arm, Vector3(0.0, -0.6, -7.0), Vector3(90.0, 0.0, 0.0))
	_plasma_mat = MeshUtil.mat(Color(0.3, 0.7, 1.0), 0.3, 0.0, Color(0.3, 0.7, 1.0), 0.2)
	plasma_glow = MeshUtil.cylinder(1.45, 1.45, 0.6, _plasma_mat, l_arm, Vector3(0.0, -0.6, -9.5), Vector3(90.0, 0.0, 0.0))
	MeshUtil.cylinder(1.45, 1.45, 0.6, _plasma_mat, l_arm, Vector3(0.0, -0.6, -6.0), Vector3(90.0, 0.0, 0.0))
	plasma_muzzle = Marker3D.new()
	plasma_muzzle.position = Vector3(0.0, -0.6, -12.0)
	l_arm.add_child(plasma_muzzle)
	bunker_spike = MeshUtil.cylinder(0.05, 0.55, 5.0, accent, l_arm, Vector3(0.0, -2.4, -6.0), Vector3(-90.0, 0.0, 0.0), 8)

	# Shoulder missile pods.
	for side: int in [-1, 1]:
		var pod := MeshUtil.box(Vector3(3.0, 2.4, 4.2), hull, upper_pivot, Vector3(4.4 * side, 4.4, 1.2))
		for i: int in 6:
			var port := Marker3D.new()
			port.position = Vector3(4.4 * side + (float(i % 3) - 1.0) * 0.8, 4.0 + floorf(float(i) / 3.0) * 0.8, -1.0)
			upper_pivot.add_child(port)
			missile_ports.append(port)
		MeshUtil.box(Vector3(2.6, 1.8, 0.2), glow, pod, Vector3(0.0, 0.0, -2.15))

	for side: int in [-1, 1]:
		var t := MeshUtil.pivot("Thruster", upper_pivot, Vector3(3.0 * side, -1.6, 5.4))
		MeshUtil.cylinder(1.0, 1.3, 2.2, dark, t, Vector3.ZERO, Vector3(90.0, 0.0, 0.0))
		thrusters.append(t)

	for comp: StringName in COMPONENT_HITBOXES:
		var spec: Array = COMPONENT_HITBOXES[comp]
		var parent: Node3D = upper_pivot if spec[0] == "upper" else legs_pivot
		var area := Area3D.new()
		area.name = "Hitbox_" + String(comp)
		area.collision_layer = Layers.MECH_HITBOX
		area.collision_mask = 0
		area.monitoring = false
		area.set_meta(&"component", comp)
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = spec[2]
		cs.shape = shape
		area.add_child(cs)
		area.position = spec[1]
		parent.add_child(area)
		hitboxes[comp] = area


## Pose the rig. stride_phase in radians (0..TAU per two steps), moving 0..1.
func pose(legs_heading: float, torso_world_yaw: float, pitch: float, stride_phase: float, moving: float) -> void:
	legs_pivot.rotation.y = legs_heading
	torso_pivot.rotation.y = torso_world_yaw
	upper_pivot.rotation.x = pitch
	for i: int in 2:
		var s: float = sin(stride_phase + PI * float(i))
		_hips[i].rotation.x = s * 0.32 * moving
		_knees[i].rotation.x = maxf(0.0, -cos(stride_phase + PI * float(i))) * 0.5 * moving


func set_plasma_charge(charge: float) -> void:
	_plasma_mat.emission_energy_multiplier = 0.2 + charge * 6.0


## Component hitbox nearest to a world point.
func nearest_hitbox(point: Vector3) -> Area3D:
	var best: Area3D = null
	var best_d: float = INF
	for area: Area3D in hitboxes.values():
		var d: float = area.global_position.distance_squared_to(point)
		if d < best_d:
			best_d = d
			best = area
	return best


## Local-space center of a component hitbox relative to the mech root.
func hitbox_position(comp: StringName) -> Vector3:
	var area: Area3D = hitboxes.get(comp) as Area3D
	return to_local(area.global_position) if area else Vector3.ZERO
