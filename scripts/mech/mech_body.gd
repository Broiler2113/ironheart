class_name MechBody
extends Node3D
## Visual rig of the mech built from primitives: legs (rotated to the legs
## heading), torso twist pivot, pitch pivot carrying the cockpit, missile
## pods and two arms (shoulder, elbow, forearm, fist; mount_weapon() puts the
## loadout's weapon on each forearm), plus one Area3D hitbox per damage
## component, and one armor plate per component that wears its damage marks
## (spec v2 14). -Z is forward.

const COMPONENT_HITBOXES: Dictionary = {
	# component: [parent ("upper" or "legs"), position, box size]
	&"cockpit": ["upper", Vector3(0.0, 3.0, -3.6), Vector3(5.5, 3.6, 4.5)],
	&"sensors": ["upper", Vector3(0.0, 5.6, -1.2), Vector3(3.0, 1.6, 3.0)],
	&"torso": ["upper", Vector3(0.0, -0.2, 1.2), Vector3(10.0, 6.6, 7.6)],
	&"reactor": ["upper", Vector3(0.0, 0.2, 5.4), Vector3(5.0, 4.0, 2.6)],
	&"right_arm": ["upper", Vector3(7.8, -0.8, -5.4), Vector3(5.0, 6.0, 14.5)],
	&"left_arm": ["upper", Vector3(-7.8, -0.8, -5.4), Vector3(5.0, 6.0, 14.5)],
	&"legs": ["legs", Vector3(0.0, 7.5, 0.0), Vector3(9.0, 15.0, 6.5)],
}
const PLATE_SHADER: Shader = preload("res://shaders/armor_plate.gdshader")
## Plates are subdivided about this often (m) so dents bend them.
const PLATE_STEP: float = 0.5
## Elbow position under the shoulder in the guard pose, and how far the
## forearm pistons forward on a punch.
const ELBOW: Vector3 = Vector3(0.0, -2.6, -1.8)
const PUNCH_REACH: float = 5.5
## Forearms tilt up a little at guard so the fists show in the side windows.
const GUARD_TILT: float = 0.08
const SPIKE_REST_Z: float = -6.0
const TORSO_Y: float = 15.5
const HULL_COLOR: Color = Color(0.32, 0.34, 0.36)

## Hull colour (the run's paint or faction paint), set before build().
var paint: Color = HULL_COLOR
var accent_color: Color = Color(0.85, 0.42, 0.12)
var chassis_scale: Vector3 = Vector3.ONE
var chassis_id: StringName = &""
var hitbox_layer: int = Layers.MECH_HITBOX
var legs_pivot: Node3D
var torso_pivot: Node3D
var upper_pivot: Node3D
var cockpit_anchor: Node3D
## Forearm weapons, left and right (null until mounted).
var mounts: Array[Mount] = [null, null]
var missile_ports: Array[Marker3D] = []
var thrusters: Array[Node3D] = []
var hitboxes: Dictionary = {}  ## component -> Area3D
## component -> armor plate (MeshInstance3D wearing armor_plate.gdshader).
var plates: Dictionary = {}
## Module visual attachments (show_modules), by slot.
var module_looks: Dictionary[StringName, Node3D] = {}

var _hips: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _shoulders: Array[Node3D] = []  ## left, right
var _elbows: Array[Node3D] = []
var _fists: Array[Node3D] = []
var _rods: Array[MeshInstance3D] = []
var _arm_recoil: PackedFloat32Array = PackedFloat32Array([0.0, 0.0])
var _hull: StandardMaterial3D
var _dark: StandardMaterial3D
var _accent: StandardMaterial3D


## Where a module's look sits (on upper_pivot; legs on legs_pivot). Arm and
## shoulder modules show as their weapons and pods.
const MODULE_SPOTS: Dictionary[StringName, Vector3] = {&"head": Vector3(0.0, 6.2, -1.0), &"torso": Vector3(0.0, -1.0, -3.3),
	&"back": Vector3(0.0, 2.0, 5.8), &"utility": Vector3(5.5, -1.5, 2.0), &"legs": Vector3(0.0, 13.0, 3.6)}


## A weapon mesh on one forearm.
class Mount:
	var root: Node3D
	var muzzle: Marker3D
	var spinner: Node3D = null  ## barrels that spin up
	var glow: StandardMaterial3D = null  ## charge glow
	var spike: Node3D = null  ## pile bunker stake


func build() -> void:
	scale = chassis_scale
	_hull = MeshUtil.pbr_mat("green_metal_rust", paint.lerp(Color.WHITE, 0.25), 0.56, 0.52, 0.22)
	_dark = MeshUtil.pbr_mat("metal_plate_02", Color(0.28, 0.30, 0.32), 0.48, 0.76, 0.28)
	_accent = MeshUtil.pbr_mat("trim_industrial", accent_color.lerp(Color.WHITE, 0.28), 0.50, 0.35, 0.45, true, false, "png")
	var hull: StandardMaterial3D = _hull
	var dark: StandardMaterial3D = _dark
	var accent: StandardMaterial3D = _accent
	var glow := MeshUtil.mat(Color(1.0, 0.5, 0.2), 0.4, 0.0, Color(1.0, 0.45, 0.15), 3.0)

	legs_pivot = MeshUtil.pivot("Legs", self)
	MeshUtil.box(Vector3(8.0, 3.0, 6.0), hull, legs_pivot, Vector3(0.0, 14.5, 0.0))
	_plate(&"legs", Vector3(7.0, 2.4, 0.4), hull, legs_pivot, Vector3(0.0, 14.5, -3.2))
	for side: int in [-1, 1]:
		var hip := MeshUtil.pivot("Hip", legs_pivot, Vector3(3.8 * side, 14.0, 0.0))
		MeshUtil.box(Vector3(2.8, 8.0, 3.2), hull, hip, Vector3(0.0, -4.0, 0.0))
		MeshUtil.box(Vector3(3.2, 1.2, 3.6), accent, hip, Vector3(0.0, -0.4, 0.0))
		var knee := MeshUtil.pivot("Knee", hip, Vector3(0.0, -7.8, 0.0))
		MeshUtil.box(Vector3(2.4, 6.4, 2.6), dark, knee, Vector3(0.0, -3.0, 0.0))
		MeshUtil.box(Vector3(4.4, 1.4, 7.0), hull, knee, Vector3(0.0, -5.6, -0.6))
		_hips.append(hip)
		_knees.append(knee)

	torso_pivot = MeshUtil.pivot("Torso", self, Vector3(0.0, TORSO_Y, 0.0))
	MeshUtil.cylinder(2.6, 3.0, 3.0, dark, torso_pivot, Vector3(0.0, 1.5, 0.0))
	upper_pivot = MeshUtil.pivot("Upper", torso_pivot, Vector3(0.0, 7.0, 0.0))
	MeshUtil.box(Vector3(10.0, 6.6, 7.6), hull, upper_pivot, Vector3(0.0, -0.2, 1.2))
	MeshUtil.box(Vector3(6.0, 2.0, 2.4), dark, upper_pivot, Vector3(0.0, -2.6, 5.4))
	_plate(&"torso", Vector3(8.0, 4.0, 0.5), hull, upper_pivot, Vector3(0.0, -1.3, -2.85))
	_plate(&"reactor", Vector3(5.0, 3.0, 0.4), dark, upper_pivot, Vector3(0.0, 1.0, 5.2))
	_plate(&"sensors", Vector3(3.0, 0.4, 3.0), hull, upper_pivot, Vector3(0.0, 3.3, 0.6))
	MeshUtil.sphere(1.3, accent, upper_pivot, Vector3(0.0, 5.4, -1.2), 12)
	cockpit_anchor = MeshUtil.pivot("CockpitAnchor", upper_pivot, Vector3(0.0, 3.0, -3.6))
	_plate(&"cockpit", Vector3(5.6, 0.5, 4.6), hull, upper_pivot, Vector3(0.0, 5.0, -3.5))

	# Arms: shoulder, upper arm, elbow, forearm carrying a weapon, fist.
	for side: int in [-1, 1]:
		var shoulder := MeshUtil.pivot("LeftShoulder" if side < 0 else "RightShoulder", upper_pivot, Vector3(7.4 * side, 0.8, 0.0))
		MeshUtil.box(Vector3(3.8, 3.8, 4.4), hull, shoulder)
		MeshUtil.box(Vector3(4.6, 1.0, 5.0), accent, shoulder, Vector3(0.5 * side, 2.3, 0.0))
		MeshUtil.box(Vector3(2.6, 3.8, 2.8), dark, shoulder, Vector3(0.0, -1.3, -0.9), Vector3(35.0, 0.0, 0.0))
		var elbow := MeshUtil.pivot("Elbow", shoulder, ELBOW)
		# Piston rod bridging the shoulder and the forearm thrown forward;
		# hidden inside the forearm in the guard pose.
		_rods.append(MeshUtil.cylinder(0.7, 0.7, PUNCH_REACH, dark, shoulder, ELBOW + Vector3(0.0, 0.0, -PUNCH_REACH * 0.5), Vector3(90.0, 0.0, 0.0), 8))
		MeshUtil.sphere(1.6, dark, elbow, Vector3.ZERO, 10)
		MeshUtil.box(Vector3(3.0, 2.8, 8.0), hull, elbow, Vector3(0.0, 0.0, -4.4))
		_plate(&"left_arm" if side < 0 else &"right_arm", Vector3(3.2, 0.4, 7.0), hull, elbow, Vector3(0.0, 1.6, -4.4))
		var hand := MeshUtil.pivot("Fist", elbow, Vector3(0.0, 0.0, -9.2))
		MeshUtil.box(Vector3(3.2, 3.2, 2.6), dark, hand, Vector3(0.0, -0.1, -0.6))
		MeshUtil.box(Vector3(3.4, 0.9, 0.7), accent, hand, Vector3(0.0, 0.8, -1.8))
		MeshUtil.box(Vector3(1.0, 1.6, 1.6), dark, hand, Vector3(-1.9 * side, -0.4, -0.2))
		_shoulders.append(shoulder)
		_elbows.append(elbow)
		_fists.append(hand)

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

	pose_arms(0.0, 0.0, 0.0)

	for comp: StringName in COMPONENT_HITBOXES:
		var spec: Array = COMPONENT_HITBOXES[comp]
		var parent: Node3D = upper_pivot if spec[0] == "upper" else legs_pivot
		var area := Area3D.new()
		area.name = "Hitbox_" + String(comp)
		area.collision_layer = hitbox_layer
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
	MeshUtil.batch_tree(self, _rods)
	if chassis_id != &"":
		mount_chassis_silhouette(chassis_id)


func mount_chassis_silhouette(cid: StringName) -> Node3D:
	var slot_id: String = "enemy_mech.silhouette.%s.mesh" % String(cid)
	var path: String = ContentRegistry.resolve_path(slot_id)
	if path == "" or not path.ends_with(".glb") or not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		return null
	var kit: Node3D = ps.instantiate() as Node3D
	if kit == null:
		return null
	kit.name = "ChassisSilhouette_%s" % String(cid)
	upper_pivot.add_child(kit)
	_rebind_mech_materials(kit, null)
	return kit


func _rebind_mech_materials(node: Node, glow_mat: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var sm: Material = mi.mesh.surface_get_material(0)
			var mname: String = sm.resource_name if sm != null else ""
			if mname.contains("hull"):
				mi.material_override = _hull
			elif mname.contains("dark"):
				mi.material_override = _dark
			elif mname.contains("accent"):
				mi.material_override = _accent
			elif glow_mat != null and (mname.contains("glow") or mi.name == "HeatGlow"):
				mi.material_override = glow_mat
	for c: Node in node.get_children():
		_rebind_mech_materials(c, glow_mat)


## An armor plate: its own material so it carries its own damage marks,
## subdivided so dents can push it in.
func _plate(comp: StringName, size: Vector3, like: StandardMaterial3D, parent: Node3D, pos: Vector3) -> void:
	var m := ShaderMaterial.new()
	m.shader = PLATE_SHADER
	m.set_shader_parameter(&"base_color", like.albedo_color)
	m.set_shader_parameter(&"base_roughness", like.roughness)
	m.set_shader_parameter(&"base_metallic", like.metallic)
	var mi := MeshUtil.box(size, m, parent, pos)
	var bm := mi.mesh as BoxMesh
	bm.subdivide_width = ceili(size.x / PLATE_STEP)
	bm.subdivide_height = ceili(size.y / PLATE_STEP)
	bm.subdivide_depth = ceili(size.z / PLATE_STEP)
	plates[comp] = mi


## Shows a plate's damage marks.
func show_marks(comp: StringName, marks: DamageMarks) -> void:
	var mi: MeshInstance3D = plates.get(comp)
	if mi == null:
		return
	var m := mi.material_override as ShaderMaterial
	var u: Array = marks.uniforms()
	m.set_shader_parameter(&"mark_count", marks.size())
	m.set_shader_parameter(&"marks", u[0])
	m.set_shader_parameter(&"mark_info", u[1])


## Where a hit at `world` marks a plate: on the plate face nearest to it,
## in the plate's own space.
func plate_point(comp: StringName, world: Vector3) -> Vector3:
	var mi: MeshInstance3D = plates[comp]
	var half: Vector3 = (mi.mesh as BoxMesh).size * 0.5
	var p: Vector3 = mi.to_local(world).clamp(-half, half)
	var axis: int = 0
	var gap: float = INF
	for a: int in 3:
		if half[a] - absf(p[a]) < gap:
			gap = half[a] - absf(p[a])
			axis = a
	p[axis] = signf(p[axis]) * half[axis] if p[axis] != 0.0 else half[axis]
	return p


## Pose the rig. stride_phase in radians (0..TAU per two steps), moving
## 0..1; drop (m) lowers the whole body, hitboxes and cockpit included, into
## the slide pose (left leg thrown forward, right leg trailing).
func pose(legs_heading: float, torso_world_yaw: float, pitch: float, stride_phase: float, moving: float, drop: float = 0.0) -> void:
	legs_pivot.rotation.y = legs_heading
	legs_pivot.position.y = -drop
	torso_pivot.rotation.y = torso_world_yaw
	torso_pivot.position.y = TORSO_Y - drop
	upper_pivot.rotation.x = pitch
	var k: float = clampf(drop / 6.0, 0.0, 1.0)
	for i: int in 2:
		var s: float = sin(stride_phase + PI * float(i))
		_hips[i].rotation.x = lerpf(s * 0.32 * moving, 1.0 if i == 0 else -0.5, k)
		_knees[i].rotation.x = lerpf(maxf(0.0, -cos(stride_phase + PI * float(i))) * 0.5 * moving, 0.1 if i == 0 else 0.9, k)


## Kicks the firing arm backward visually (spec v2.1 4.2).
func kick_arm_recoil(side: int, amount: float) -> void:
	var i: int = 0 if side < 0 else 1
	_arm_recoil[i] = minf(_arm_recoil[i] + clampf(amount, 0.0, 2.2), 2.5)


## Decays weapon arm recoil back to guard pose.
func tick_arm_recoil(delta: float) -> void:
	for i: int in 2:
		_arm_recoil[i] = move_toward(_arm_recoil[i], 0.0, delta * 9.0)


## Arm extension per arm (-1 drawn back, 0 guard, 1 punch thrown) and the
## bunker stake on `spike_side`'s arm (-0.5 loaded back, 0 rest, 1 driven
## out). The punch swings the arm forward and inward to meet the aim line
## ahead of the cockpit.
func pose_arms(ext_left: float, ext_right: float, spike: float, spike_side: int = -1) -> void:
	for i: int in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var e: float = ext_left if i == 0 else ext_right
		var out: float = maxf(e, 0.0)
		var back: float = maxf(-e, 0.0)
		var rec: float = _arm_recoil[i]
		_shoulders[i].rotation = Vector3(out * 0.26 - back * 0.3 + rec * 0.08, side * (out * 0.32 - back * 0.12), 0.0)
		_elbows[i].rotation.x = lerpf(GUARD_TILT, -0.12, out) + back * 0.6 + rec * 0.12
		_elbows[i].position = ELBOW + Vector3(0.0, 0.0, back * 1.4 + rec * 0.7 - out * PUNCH_REACH)
		_rods[i].visible = out > 0.0
		var m: Mount = mounts[i]
		if m and m.spike:
			var sp: float = spike if (i == 0) == (spike_side < 0) else 0.0
			m.spike.position.z = SPIKE_REST_Z - sp * (7.0 if sp > 0.0 else 5.0)


## Builds the forearm weapon for `stats` on one arm (-1 left, 1 right),
## replacing the one there. The weapon sits on the outboard side.
func mount_weapon(side: int, stats: WeaponStats) -> Mount:
	var i: int = 0 if side < 0 else 1
	if mounts[i]:
		mounts[i].root.queue_free()
	var m := Mount.new()
	m.root = MeshUtil.pivot("Weapon_" + String(stats.id), _elbows[i])
	var x: float = 2.2 * float(signi(side))
	var along := Vector3(90.0, 0.0, 0.0)
	var muzzle_z: float = -11.0
	var used_glb: bool = false
	if stats.id != &"none":
		var slot_id: String = "module.%s.mesh" % String(stats.id)
		var gpath: String = ContentRegistry.resolve_path(slot_id)
		if gpath != "" and gpath.ends_with(".glb") and ResourceLoader.exists(gpath):
			var ps: PackedScene = load(gpath) as PackedScene
			if ps != null:
				var wkit: Node3D = ps.instantiate() as Node3D
				if wkit != null:
					wkit.name = "WeaponMesh"
					wkit.position = Vector3(x, 0.6, 0.0)
					m.root.add_child(wkit)
					m.glow = MeshUtil.mat(Color(0.3, 0.7, 1.0) if stats.id == &"plasma" or stats.id == &"ion_lance" else Color(1.0, 0.55, 0.15),
						0.3, 0.0, Color(0.3, 0.7, 1.0) if stats.id == &"plasma" or stats.id == &"ion_lance" else Color(1.0, 0.5, 0.12), 0.2)
					_rebind_mech_materials(wkit, m.glow)
					m.spinner = wkit.find_child("Barrels", true, false) as Node3D
					m.spike = wkit.find_child("Spike", true, false) as Node3D
					var mp: Node3D = wkit.find_child("MuzzlePoint", true, false) as Node3D
					if mp != null:
						muzzle_z = mp.position.z
					used_glb = true
	if not used_glb:
		match stats.id:
			&"none":
				muzzle_z = -2.0
			&"rotary":
				MeshUtil.box(Vector3(2.2, 2.2, 4.6), _dark, m.root, Vector3(x, 0.6, -3.4))
				m.spinner = MeshUtil.pivot("Barrels", m.root, Vector3(x, 0.6, -8.4))
				for k: int in 6:
					var a: float = TAU * float(k) / 6.0
					MeshUtil.cylinder(0.26, 0.26, 5.0, _dark, m.spinner, Vector3(cos(a) * 0.65, sin(a) * 0.65, 0.0), along, 6)
				MeshUtil.cylinder(1.05, 1.05, 1.0, _accent, m.spinner, Vector3(0.0, 0.0, 2.2), along)
			&"plasma", &"ion_lance":
				MeshUtil.cylinder(1.2, 1.35, 7.0, _dark, m.root, Vector3(x, 0.6, -5.0), along)
				m.glow = MeshUtil.mat(Color(0.3, 0.7, 1.0), 0.3, 0.0, Color(0.3, 0.7, 1.0), 0.2)
				MeshUtil.cylinder(1.4, 1.4, 0.5, m.glow, m.root, Vector3(x, 0.6, -8.0), along)
				MeshUtil.cylinder(1.4, 1.4, 0.5, m.glow, m.root, Vector3(x, 0.6, -2.6), along)
				m.spike = MeshUtil.cylinder(0.05, 0.55, 5.0, _accent, m.root, Vector3(0.0, -1.9, SPIKE_REST_Z), Vector3(-90.0, 0.0, 0.0), 8)
				muzzle_z = -8.8
			&"burst_rifle", &"repeater", &"caustic_rifle":
				MeshUtil.box(Vector3(1.5, 1.7, 9.0), _dark, m.root, Vector3(x, 0.6, -5.5))
				MeshUtil.cylinder(0.35, 0.35, 4.0, _dark, m.root, Vector3(x, 0.6, -11.8), along, 8)
				MeshUtil.box(Vector3(1.0, 2.2, 1.4), _accent, m.root, Vector3(x, -0.8, -4.0))
				muzzle_z = -13.9
			&"marksman", &"longbow":
				MeshUtil.box(Vector3(1.7, 1.9, 7.0), _dark, m.root, Vector3(x, 0.6, -4.5))
				MeshUtil.cylinder(0.42, 0.42, 9.0, _dark, m.root, Vector3(x, 0.6, -12.5), along, 8)
				MeshUtil.box(Vector3(0.9, 0.9, 3.2), _accent, m.root, Vector3(x, 2.0, -5.0))
				muzzle_z = -17.1
			&"autocannon", &"heavy_autocannon":
				MeshUtil.box(Vector3(2.8, 2.8, 6.0), _hull, m.root, Vector3(x, 0.6, -4.0))
				MeshUtil.cylinder(0.75, 0.75, 6.5, _dark, m.root, Vector3(x, 0.6, -10.0), along)
				MeshUtil.box(Vector3(1.9, 1.9, 1.2), _accent, m.root, Vector3(x, 0.6, -13.2))
				MeshUtil.cylinder(1.3, 1.3, 1.6, _dark, m.root, Vector3(x, -1.4, -3.0), Vector3(0.0, 0.0, 90.0))
				muzzle_z = -13.9
			&"shotgun", &"scattergun":
				MeshUtil.box(Vector3(2.8, 2.0, 4.4), _hull, m.root, Vector3(x, 0.6, -3.2))
				for k: float in [-0.65, 0.65]:
					MeshUtil.cylinder(0.6, 0.6, 7.0, _dark, m.root, Vector3(x + k, 0.6, -8.6), along, 10)
				MeshUtil.box(Vector3(2.8, 0.5, 1.0), _accent, m.root, Vector3(x, 1.7, -5.0))
				muzzle_z = -12.2
			_:
				MeshUtil.box(Vector3(1.8, 1.8, 8.0), _dark, m.root, Vector3(x, 0.6, -5.0))
				muzzle_z = -9.2
		MeshUtil.batch_tree(m.root, [m.spike])
	m.muzzle = Marker3D.new()
	m.muzzle.position = Vector3(x, 0.6, muzzle_z)
	m.root.add_child(m.muzzle)
	mounts[i] = m
	return m


func mount(side: int) -> Mount:
	return mounts[0 if side < 0 else 1]


## MechMelee.LEFT (-1) or RIGHT (1).
func fist(side: int) -> Node3D:
	return _fists[0 if side < 0 else 1]


## Barrel spin (radians) and charge glow (0..1) of one arm's weapon.
func set_weapon_state(side: int, barrel_angle: float, charge: float) -> void:
	var m: Mount = mount(side)
	if m == null:
		return
	if m.spinner:
		m.spinner.rotation.z = barrel_angle
	if m.glow:
		m.glow.emission_energy_multiplier = 0.2 + charge * 6.0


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


## Shows each installed module (spec v2 9.2 + A5) using its real GLB mesh on its slot.
func show_modules(l: Loadout) -> void:
	for n: Node3D in module_looks.values():
		n.queue_free()
	module_looks.clear()
	for slot: StringName in MODULE_SPOTS:
		var m: ModuleInstance = l.get_module(slot)
		if m == null:
			continue
		var parent: Node3D = legs_pivot if slot == &"legs" else upper_pivot
		var gpath: String = ContentRegistry.resolve_path("module.%s.mesh" % String(m.def().id))
		if gpath != "" and gpath.ends_with(".glb") and ResourceLoader.exists(gpath):
			var ps: PackedScene = load(gpath) as PackedScene
			if ps != null:
				var inst: Node3D = ps.instantiate() as Node3D
				if inst != null:
					inst.name = "Module_%s" % String(slot)
					inst.position = MODULE_SPOTS[slot]
					parent.add_child(inst)
					_rebind_mech_materials(inst, null)
					module_looks[slot] = inst
					continue
		var mat := MeshUtil.pbr_mat("metal_plate_02", m.def().look_color.lerp(Color.WHITE, 0.2), 0.6, 0.45)
		module_looks[slot] = MeshUtil.box(m.def().look_size, mat, parent, MODULE_SPOTS[slot])
