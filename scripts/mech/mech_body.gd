class_name MechBody
extends Node3D
## Visual rig of the mech on its real model (assets/models/mech/chassis.glb,
## tools/derive_mech.py): legs (rotated to the legs heading), the hull turning
## on its waist ring (torso pivot), a pitch pivot carrying the cockpit, two arms
## that pitch at their shoulders (pad, elbow, forearm carrying the loadout's
## weapon from mount_weapon(), fist, punch rod), one Area3D hitbox per damage
## component, the mesh that wears each component's damage marks (`plates`) and
## the armor that flies off when the component loses its armor (`armor`)
## (spec v2 14). -Z is forward.

const COMPONENT_HITBOXES: Dictionary = {
	# component: [parent ("torso", "legs" or "arm": that side's shoulder), position, box size]
	&"cockpit": ["torso", Vector3(0.0, 7.0, -6.5), Vector3(6.0, 4.0, 5.0)],
	&"sensors": ["torso", Vector3(-4.0, 9.1, 0.5), Vector3(3.0, 2.4, 3.0)],
	&"torso": ["torso", Vector3(0.0, 4.0, 0.0), Vector3(12.0, 7.0, 10.0)],
	&"reactor": ["torso", Vector3(0.0, 4.5, 7.0), Vector3(6.0, 5.0, 3.0)],
	&"right_arm": ["arm", Vector3(0.0, -1.5, -3.5), Vector3(5.0, 8.0, 13.0)],
	&"left_arm": ["arm", Vector3(0.0, -1.5, -3.5), Vector3(5.0, 8.0, 13.0)],
	&"legs": ["legs", Vector3(0.0, 7.2, 0.0), Vector3(18.0, 14.0, 7.0)],
}
const CHASSIS: PackedScene = preload("res://assets/models/mech/chassis.glb")
const PLATE_SHADER: Shader = preload("res://shaders/armor_plate.gdshader")
## Model pieces that wear each component's marks (several components may
## share one), and those that fly off when its armor is gone.
const MARKS_ON: Dictionary[StringName, String] = {&"cockpit": "Hull", &"torso": "Hull", &"reactor": "Hull",
	&"sensors": "Sensors", &"legs": "Pelvis", &"left_arm": "Forearm_L", &"right_arm": "Forearm_R"}
const ARMOR: Dictionary = {&"torso": ["TorsoArmor"], &"sensors": ["Sensors"],
	&"legs": ["Shell_L", "Shell_R"], &"left_arm": ["Pad_L"], &"right_arm": ["Pad_R"]}
## Elbow position under the shoulder in the guard pose, the forearm's length,
## and how far the forearm pistons forward on a punch.
const ELBOW: Vector3 = Vector3(0.0, -2.6, -1.8)
const FOREARM: float = 9.2
const PUNCH_REACH: float = 5.5
## Forearms tilt up a little at guard so the fists show in the side windows.
const GUARD_TILT: float = 0.08
## How far a punch swings the arm inward and up (rad) to meet the aim line
## (and cross the windshield).
const PUNCH_INWARD: float = 0.5
const PUNCH_RISE: float = 0.5
const SPIKE_REST_Z: float = -6.0
const TORSO_Y: float = 15.5
const HULL_COLOR: Color = Color(0.32, 0.34, 0.36)

## Hull colour (the run's paint or faction paint), set before build().
var paint: Color = HULL_COLOR
var accent_color: Color = Color(0.85, 0.42, 0.12)
var chassis_scale: Vector3 = Vector3.ONE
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
## component -> the model piece wearing its damage marks (armor_plate.gdshader).
var plates: Dictionary = {}
## component -> Array of model pieces that fly off when its armor is gone.
var armor: Dictionary = {}
## The hull pieces around the cockpit (Mech hides them from the pilot's camera).
var hull_meshes: Array[MeshInstance3D] = []
## Module visual attachments (show_modules), by slot.
var module_looks: Dictionary[StringName, Node3D] = {}

static var _tri: Dictionary = {}  ## Mesh -> TriangleMesh (plate_point)
var _hips: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _shoulders: Array[Node3D] = []  ## left, right
var _elbows: Array[Node3D] = []
var _fists: Array[Node3D] = []
var _rods: Array[MeshInstance3D] = []
var _arm_recoil: PackedFloat32Array = PackedFloat32Array([0.0, 0.0])
var _pitch: float = 0.0
var _marks: Dictionary = {}  ## component -> DamageMarks last shown
var _hull: StandardMaterial3D
var _dark: StandardMaterial3D
var _accent: StandardMaterial3D


## Where a module's look sits (on upper_pivot; legs on legs_pivot). Arm and
## shoulder modules show as their weapons and pods.
const MODULE_SPOTS: Dictionary[StringName, Vector3] = {&"head": Vector3(0.0, 4.6, -1.0), &"torso": Vector3(0.0, -4.5, -10.0),
	&"back": Vector3(0.0, 0.5, 8.0), &"utility": Vector3(7.5, -6.0, 5.5), &"legs": Vector3(0.0, 12.0, 8.5)}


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
	var top: float = maxf(paint.r, maxf(paint.g, paint.b))
	var tint: Color = Color.WHITE.lerp(paint / top if top > 0.0 else Color.WHITE, 0.5)
	var kit: Node3D = CHASSIS.instantiate()
	var parts: Dictionary[String, MeshInstance3D] = {}
	var sets: Dictionary[String, ShaderMaterial] = {}
	for mi: MeshInstance3D in kit.find_children("*", "MeshInstance3D", true, false):
		parts[String(mi.name)] = mi
		for i: int in mi.mesh.get_surface_count():
			var tex: String = mi.mesh.surface_get_material(i).resource_name
			if not sets.has(tex):
				sets[tex] = _material(tex, tint)
			mi.set_surface_override_material(i, sets[tex])

	legs_pivot = MeshUtil.pivot("Legs", self)
	_put(parts["Pelvis"], legs_pivot)
	for s: String in ["L", "R"]:
		var hip := MeshUtil.pivot("Hip", legs_pivot, parts["Shell_" + s].position)
		_put(parts["Shell_" + s], hip)
		_put(parts["Strut_" + s], hip)
		var knee := MeshUtil.pivot("Knee", hip, parts["Shin_" + s].position - hip.position)
		_put(parts["Shin_" + s], knee)
		_hips.append(hip)
		_knees.append(knee)

	torso_pivot = MeshUtil.pivot("Torso", self, Vector3(0.0, TORSO_Y, 0.0))
	for n: String in ["Hull", "TorsoArmor", "Sensors"]:
		hull_meshes.append(_put(parts[n], torso_pivot))
	upper_pivot = MeshUtil.pivot("Upper", torso_pivot, Vector3(0.0, 7.0, 0.0))
	cockpit_anchor = MeshUtil.pivot("CockpitAnchor", upper_pivot, Vector3(0.0, 3.0, -3.6))

	# Arms: shoulder (pad), elbow and forearm carrying a weapon, fist, and the
	# punch rod bridging shoulder and forearm (hidden inside it at guard).
	for s: String in ["L", "R"]:
		var shoulder := MeshUtil.pivot("LeftShoulder" if s == "L" else "RightShoulder", torso_pivot, parts["Pad_" + s].position - torso_pivot.position)
		_put(parts["Pad_" + s], shoulder)
		var elbow := MeshUtil.pivot("Elbow", shoulder, ELBOW)
		_put(parts["Forearm_" + s], elbow)
		_rods.append(_put(parts["Rod_" + s], shoulder, ELBOW))
		var hand := MeshUtil.pivot("Fist", elbow, Vector3(0.0, 0.0, -FOREARM))
		_put(parts["Fist_" + s], hand)
		_shoulders.append(shoulder)
		_elbows.append(elbow)
		_fists.append(hand)
	kit.free()

	for comp: StringName in MARKS_ON:
		plates[comp] = parts[MARKS_ON[comp]]
	for mi: MeshInstance3D in plates.values():  # each marked piece its own copy
		if mi.get_surface_override_material(0) == sets.get(mi.mesh.surface_get_material(0).resource_name):
			for i: int in mi.mesh.get_surface_count():
				mi.set_surface_override_material(i, mi.get_surface_override_material(i).duplicate())
	for comp: StringName in ARMOR:
		var list: Array[MeshInstance3D] = []
		for n: String in ARMOR[comp]:
			list.append(parts[n])
		armor[comp] = list

	# Missile ports on the shoulder pads' tops, jets low on the hull's back.
	for side: int in [-1, 1]:
		var pad: Vector3 = _shoulders[0 if side < 0 else 1].position - upper_pivot.position
		for i: int in 6:
			var port := Marker3D.new()
			port.position = Vector3(pad.x + (float(i % 3) - 1.0) * 0.8, pad.y + 4.2 + floorf(float(i) / 3.0) * 0.8, -1.0)
			upper_pivot.add_child(port)
			missile_ports.append(port)
		thrusters.append(MeshUtil.pivot("Thruster", torso_pivot, Vector3(3.5 * side, 1.5, 7.6)))

	pose_arms(0.0, 0.0, 0.0)

	for comp: StringName in COMPONENT_HITBOXES:
		var spec: Array = COMPONENT_HITBOXES[comp]
		var parent: Node3D = torso_pivot if spec[0] == "torso" else legs_pivot
		if spec[0] == "arm":
			parent = _shoulders[0 if comp == &"left_arm" else 1]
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


## Moves a model piece from the imported scene onto `parent` at `pos`.
func _put(mi: MeshInstance3D, parent: Node3D, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	mi.owner = null
	mi.get_parent().remove_child(mi)
	parent.add_child(mi)
	mi.transform = Transform3D(Basis.IDENTITY, pos)
	return mi


## One texture set (unit_body, unit_attach, mech_char) on the armor shader.
func _material(tex: String, tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PLATE_SHADER
	m.set_shader_parameter(&"tint", tint)
	for map: String in ["albedo", "normal", "orm", "emission"]:
		var path: String = "res://assets/textures/mech/%s_%s.png" % [tex, map]
		if ResourceLoader.exists(path):
			m.set_shader_parameter(StringName(map + "_tex"), load(path))
	return m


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


## Shows a component's damage marks on its piece, with those of the other
## components sharing that piece.
func show_marks(comp: StringName, marks: DamageMarks) -> void:
	var mi: MeshInstance3D = plates.get(comp)
	if mi == null:
		return
	_marks[comp] = marks
	var a := PackedVector4Array()
	var b := PackedVector2Array()
	for c: StringName in plates:
		if plates[c] == mi and _marks.has(c):
			var u: Array = (_marks[c] as DamageMarks).uniforms()
			var n: int = (_marks[c] as DamageMarks).size()
			a.append_array((u[0] as PackedVector4Array).slice(0, n))
			b.append_array((u[1] as PackedVector2Array).slice(0, n))
	# ponytail: a shared piece shows the first 32 of its components' marks; grow the shader's arrays if hulls fill up.
	var count: int = mini(a.size(), DamageMarks.MAX)
	a.resize(DamageMarks.MAX)
	b.resize(DamageMarks.MAX)
	for i: int in mi.mesh.get_surface_count():
		var m := mi.get_surface_override_material(i) as ShaderMaterial
		m.set_shader_parameter(&"mark_count", count)
		m.set_shader_parameter(&"marks", a)
		m.set_shader_parameter(&"mark_info", b)


## Where a hit at `world` heading along `dir` marks a component's piece: where
## that line (else the line to the piece's middle) meets its surface, in the
## piece's own space.
func plate_point(comp: StringName, world: Vector3, dir: Vector3 = Vector3.ZERO) -> Vector3:
	var mi: MeshInstance3D = plates[comp]
	if not _tri.has(mi.mesh):
		_tri[mi.mesh] = mi.mesh.generate_triangle_mesh()
	var tm: TriangleMesh = _tri[mi.mesh]
	var p: Vector3 = mi.to_local(world)
	var mid: Vector3 = mi.mesh.get_aabb().get_center()
	for d: Vector3 in [mi.global_basis.inverse() * dir, mid - p]:
		if d.length_squared() < 1e-6:
			continue
		d = d.normalized()
		var hit: Dictionary = tm.intersect_ray(p - d * 20.0, d)
		if not hit.is_empty():
			return hit.position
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
	_pitch = pitch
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
## out). The arms pitch with the cockpit at their shoulders; the punch swings
## the arm forward and inward to meet the aim line ahead of the cockpit.
func pose_arms(ext_left: float, ext_right: float, spike: float, spike_side: int = -1) -> void:
	for i: int in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var e: float = ext_left if i == 0 else ext_right
		var out: float = maxf(e, 0.0)
		var back: float = maxf(-e, 0.0)
		var rec: float = _arm_recoil[i]
		_shoulders[i].rotation = Vector3(_pitch + out * PUNCH_RISE - back * 0.3 + rec * 0.08, side * (out * PUNCH_INWARD - back * 0.12), 0.0)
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
