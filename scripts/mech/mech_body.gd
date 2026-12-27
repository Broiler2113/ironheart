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
	&"right_arm": ["arm", Vector3(0.0, 1.0, -4.5), Vector3(5.0, 8.0, 15.0)],
	&"left_arm": ["arm", Vector3(0.0, 1.0, -4.5), Vector3(5.0, 8.0, 15.0)],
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
## Elbow position at the shoulder in the guard pose, the forearm's length, and
## how far the forearm pistons forward on a punch. The forearms are up, the
## guns on top of them and turned in a little: so the barrels, their fire and
## their smoke stand in the lower corners of the windshield.
const ELBOW: Vector3 = Vector3(0.0, 0.6, -3.0)
const GUN: Vector3 = Vector3(-2.4, 3.6, -2.0)  ## on the forearm; x is outboard
const GUN_SLIDE: float = 1.0  ## m a gun slides back along its barrel per unit of recoil, and its forearm with it
const ARM_GIVE: float = 0.4
const TOE_IN: float = 0.06
const FOREARM: float = 9.2
const PUNCH_REACH: float = 6.2
const GUARD_TILT: float = 0.05
## How far a punch swings the arm inward and up (rad) to meet the aim line
## (and cross the windshield).
const PUNCH_INWARD: float = 0.44
const PUNCH_RISE: float = 0.22
## How far the forearm turns over in a punch (rad): the gun on it swings
## outboard, or it would hide the fist and what it hits from the pilot.
const PUNCH_ROLL: float = 1.75
const SPIKE_REST_Z: float = -6.0
const KIT_HULL := Color(1.04, 1.2, 1.37)  ## over metal_plate_02, which is dark brown on its own
const GUNMETAL := Color(0.86, 0.82, 0.8)  ## over the guns' pipe steel
const CHAR_TINT := Color(0.2, 0.18, 0.17)  ## the wreck's soot over every texture set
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
var _sets: Dictionary[String, ShaderMaterial] = {}  ## UNIT 666 / Mech Character texture set -> armor material


## Where a module's look sits (on upper_pivot; legs on legs_pivot). Arm and
## shoulder modules show as their weapons and pods.
const MODULE_SPOTS: Dictionary[StringName, Vector3] = {&"head": Vector3(0.0, 4.6, -1.0), &"torso": Vector3(0.0, -4.5, -10.0),
	&"back": Vector3(0.0, 0.5, 8.0), &"utility": Vector3(7.5, -6.0, 5.5), &"legs": Vector3(0.0, 12.0, 8.5)}


## A weapon mesh on one forearm.
class Mount:
	var root: Node3D
	var muzzle: Marker3D
	var spinner: Node3D = null  ## barrels that spin up
	var glow: Array[GeometryInstance3D] = []  ## the barrel and its rings: they glow with the charge or the heat of firing
	var idle: float = 0.0  ## how much it always glows (a plasma coil, in blue)
	var spike: Node3D = null  ## pile bunker stake


func build() -> void:
	scale = chassis_scale
	var top: float = maxf(paint.r, maxf(paint.g, paint.b))
	var tint: Color = Color.WHITE.lerp(paint / top if top > 0.0 else Color.WHITE, 0.5)
	# The kit's paints: the hull matches UNIT 666's blue-grey plate under the same tint.
	_hull = MeshUtil.pbr_mat("metal_plate_02", KIT_HULL * tint, 0.55, 0.5, 0.25)
	_dark = MeshUtil.pbr_mat("metal_plate_02", Color(0.61, 0.7, 0.8), 0.48, 0.76, 0.28)
	_accent = MeshUtil.pbr_mat("metal_plate_02", accent_color.lerp(Color.WHITE, 0.28) * 1.6, 0.50, 0.35, 0.45)
	for m: StandardMaterial3D in [_hull, _dark, _accent]:
		m.uv1_world_triplanar = false  # in the part's own space: no swimming as the mech moves
	var kit: Node3D = CHASSIS.instantiate()
	var parts: Dictionary[String, MeshInstance3D] = {}
	_sets.clear()
	for tex: String in ["unit_body", "unit_attach", "mech_char"]:
		_sets[tex] = _material(tex, tint)
	_sets["pipe"] = _material("pipe", GUNMETAL)
	for mi: MeshInstance3D in kit.find_children("*", "MeshInstance3D", true, false):
		parts[String(mi.name)] = mi
		_dress(mi)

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
		if mi.get_surface_override_material(0) == _sets.get(mi.mesh.surface_get_material(0).resource_name):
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


## One texture set (unit_body, unit_attach, mech_char, the guns' pipe) on the armor shader.
func _material(tex: String, tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PLATE_SHADER
	m.set_shader_parameter(&"tint", tint)
	for map: String in ["albedo", "normal", "orm", "emission"]:
		var path: String = "res://assets/textures/mech/%s_%s.%s" % [tex, map, "jpg" if tex == "pipe" else "png"]
		if ResourceLoader.exists(path):
			m.set_shader_parameter(StringName(map + "_tex"), load(path))
	m.set_shader_parameter(&"splat_tex", load(EffectLibrary.BLOOD_DIR + "splats.png"))
	m.set_shader_parameter(&"run_tex", load(EffectLibrary.BLOOD_DIR + "glass_run.png"))
	m.set_shader_parameter(&"blood", FluidProfile.get_profile(&"blood").fresh)
	return m


## Puts the mech's materials on a model piece's surfaces by their names: the
## real texture sets (armor_plate.gdshader) and the paints (hull, dark, accent).
func _dress(node: Node) -> void:
	for mi: MeshInstance3D in ([node] if node is MeshInstance3D else []) + node.find_children("*", "MeshInstance3D", true, false):
		for i: int in mi.mesh.get_surface_count():
			var n: String = mi.mesh.surface_get_material(i).resource_name
			var m: Material = _sets.get(n, {&"hull": _hull, &"dark": _dark, &"accent": _accent}.get(StringName(n))) as Material
			if m != null:
				mi.set_surface_override_material(i, m)


## The destroyed variant's look: every piece charred and its glows dead.
func burn_out() -> void:
	for mi: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		for i: int in mi.mesh.get_surface_count():
			var sm := mi.get_surface_override_material(i) as ShaderMaterial
			if sm != null and sm.shader == PLATE_SHADER:
				sm.set_shader_parameter(&"tint", CHAR_TINT)
				sm.set_shader_parameter(&"emission_energy", 0.0)
	for m: StandardMaterial3D in [_hull, _dark, _accent]:
		m.albedo_color = m.albedo_color * CHAR_TINT
	for m: Mount in mounts:
		if m:
			for g: GeometryInstance3D in m.glow:
				g.set_instance_shader_parameter(&"heat", 0.0)
			m.glow.clear()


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


## Where its feet are (global).
func feet() -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in 2:
		out.append(_knees[i].to_global(Vector3.DOWN * (_hips[i].position.y + _knees[i].position.y)))
	return out


## A shot drives the gun straight back (spec v2.1 4.2; user request: back, never up).
func kick_arm_recoil(side: int, amount: float) -> void:
	var i: int = 0 if side < 0 else 1
	_arm_recoil[i] = minf(_arm_recoil[i] + clampf(amount, 0.0, 2.2), 2.5)


## The guns run out again, slower than they were driven back.
func tick_arm_recoil(delta: float) -> void:
	for i: int in 2:
		_arm_recoil[i] *= exp(-6.0 * delta)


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
		_shoulders[i].rotation = Vector3(_pitch + out * PUNCH_RISE - back * 0.3, side * (TOE_IN + out * PUNCH_INWARD - back * 0.12), -side * out * PUNCH_ROLL)
		_elbows[i].rotation.x = lerpf(GUARD_TILT, -0.12, out) + back * 0.6
		_elbows[i].position = ELBOW + Vector3(0.0, 0.0, back * 1.4 - out * PUNCH_REACH) + _elbows[i].basis.z * rec * ARM_GIVE
		_rods[i].visible = out > 0.0
		var m: Mount = mounts[i]
		if m:
			m.root.position.z = GUN.z + rec * GUN_SLIDE
		if m and m.spike:
			var sp: float = spike if (i == 0) == (spike_side < 0) else 0.0
			m.spike.position.z = SPIKE_REST_Z - sp * (7.0 if sp > 0.0 else 5.0)


## Builds the forearm weapon for `stats` on one arm (-1 left, 1 right),
## replacing the one there.
func mount_weapon(side: int, stats: WeaponStats) -> Mount:
	var i: int = 0 if side < 0 else 1
	if mounts[i]:
		mounts[i].root.queue_free()
	var m := Mount.new()
	m.root = MeshUtil.pivot("Weapon_" + String(stats.id), _elbows[i])
	m.root.position = Vector3(GUN.x * float(signi(side)), GUN.y, GUN.z)
	var tip := Vector3(0.0, 0.0, -2.0)
	var wkit: Node3D = ContentRegistry.instantiate_piece("module.%s.mesh" % String(stats.id)) if stats.id != &"none" else null
	if wkit != null:
		m.root.add_child(wkit)
		_dress(wkit)
		for part: String in ["Visual", "HeatGlow"]:
			m.glow.append(wkit.find_child(part, true, false) as GeometryInstance3D)
		m.idle = 0.4 if stats.id == &"plasma" or stats.id == &"ion_lance" else 0.0
		m.spinner = wkit.find_child("Barrels", true, false) as Node3D
		m.spike = wkit.find_child("Spike", true, false) as Node3D
		tip = (wkit.find_child("MuzzlePoint", true, false) as Node3D).position
	m.muzzle = Marker3D.new()
	m.muzzle.position = tip
	m.root.add_child(m.muzzle)
	mounts[i] = m
	set_weapon_state(side, 0.0, 0.0)
	return m


func mount(side: int) -> Mount:
	return mounts[0 if side < 0 else 1]


## MechMelee.LEFT (-1) or RIGHT (1).
func fist(side: int) -> Node3D:
	return _fists[0 if side < 0 else 1]


## Barrel spin (radians) and how charged or hot (0..1) one arm's weapon is.
func set_weapon_state(side: int, barrel_angle: float, heat: float) -> void:
	var m: Mount = mount(side)
	if m == null:
		return
	if m.spinner:
		m.spinner.rotation.z = barrel_angle
	for g: GeometryInstance3D in m.glow:
		g.set_instance_shader_parameter(&"heat", -lerpf(m.idle, 1.0, heat) if m.idle > 0.0 else heat)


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
		var piece: String = "module.%s.mesh" % String(m.def().id)
		var look: Node3D = ContentRegistry.instantiate_piece(piece)
		if look == null:
			continue
		look.name = "Module_%s" % String(slot)
		look.position = MODULE_SPOTS[slot]
		(legs_pivot if slot == &"legs" else upper_pivot).add_child(look)
		_dress(look)
		var glow := look.find_child("HeatGlow", true, false) as GeometryInstance3D
		if glow:  # a shield's coils shine blue, burners and reactors are red-hot
			glow.set_instance_shader_parameter(&"heat", -0.6 if ContentRegistry.slot_node(piece).contains("shield") else 0.6)
		module_looks[slot] = look
