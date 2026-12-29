extends Node
## Renders the game's own models into raw buffers (part, depth, normal) that
## tools/derive_screen_art.py turns into the console screens' drawings: the
## player's mech, each kaiju body plan and every weapon of the kit, seen by an
## orthographic camera. Needs the real renderer; derive_screen_art.py runs it:
##   xvfb-run -a godot --path . --audio-driver Dummy res://tools/render_screen_art.tscn -- --out=<dir> [--only=<id>,<id>]
## Per drawing: <id>.0.bin (part, depth), <id>.1.bin (normal), both RGBA32F
## SIDE x SIDE, and <id>.json (metres per pixel, named points).

const SIDE: int = 1152
## The kaiju first: one built after the mech never gets done.
## Drawing -> [subject, camera yaw (0 = from the front, 90 = from its left), pitch down].
const SHOTS: Dictionary[String, Array] = {
	"kaiju_biped": ["biped", 62.0, 6.0],
	"kaiju_quadruped": ["quadruped", 62.0, 10.0],
	"kaiju_serpentine": ["serpentine", 62.0, 14.0],
	"kaiju_flyer": ["flyer", 55.0, 12.0],
	"kaiju_biped_top": ["biped", 180.0, 90.0],
	"kaiju_quadruped_top": ["quadruped", 180.0, 90.0],
	"kaiju_serpentine_top": ["serpentine", 180.0, 90.0],
	"kaiju_flyer_top": ["flyer", 180.0, 90.0],
	"mech": ["mech", 0.0, 0.0],
	"mech_top": ["mech", 180.0, 90.0],
}
## Mech model pieces -> the damage component they stand for (index in MECH_PARTS).
const MECH_PARTS: Array[StringName] = [&"torso", &"cockpit", &"sensors", &"reactor", &"left_arm", &"right_arm", &"legs"]
const SHADER: String = "shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform int mode = 0;
uniform float part = 0.0;
uniform bool skinned = false;
uniform float near_z = 0.0;
uniform float span = 1.0;
varying flat float v_part;
void vertex() { v_part = skinned ? UV2.y : part; }
void fragment() {
	if (mode == 0) { ALBEDO = vec3((floor(v_part + 0.5) + 1.0) / 32.0, clamp((-VERTEX.z - near_z) / span, 0.0, 1.0), 0.0); }
	else { ALBEDO = normalize(NORMAL) * 0.5 + 0.5; }
}"

var _out: String = ""
var _view: SubViewport
var _cam: Camera3D
var _shader := Shader.new()


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: PackedStringArray = []
	for a: String in OS.get_cmdline_user_args():
		match a.get_slice("=", 0):
			"--out":
				_out = a.get_slice("=", 1)
			"--only":
				only = a.get_slice("=", 1).split(",", false)
	DirAccess.make_dir_recursive_absolute(_out)
	_shader.code = SHADER
	_view = SubViewport.new()
	_view.size = Vector2i(SIDE, SIDE)
	_view.own_world_3d = true
	_view.use_hdr_2d = true
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_view)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_view.add_child(_cam)
	_cam.make_current()
	var shots: Dictionary[String, Array] = SHOTS.duplicate()
	for id: String in _kit_nodes():
		shots[id] = ["kit:" + id, 62.0, 16.0]
	for id: String in shots:
		if not only.is_empty() and not only.has(id):
			continue
		var s: Array = shots[id]
		await _shoot(id, str(s[0]), float(s[1]), float(s[2]))
	get_tree().quit(0)


## The kit's weapon and shoulder pod pieces.
func _kit_nodes() -> Array[String]:
	var out: Array[String] = []
	var kit: Node = (load("res://assets/models/mech/mech_kit.glb") as PackedScene).instantiate()
	for c: Node in kit.get_children():
		if String(c.name).begins_with("weapon_") or String(c.name).begins_with("mod_shoulder_"):
			out.append(String(c.name))
	kit.free()
	return out


func _shoot(id: String, subject: String, yaw: float, pitch: float) -> void:
	var points: Dictionary[String, Vector3] = {}
	var body: Node3D = _build(subject, points, pitch > 89.0)
	await get_tree().process_frame
	var mats: Array[ShaderMaterial] = []
	var box := AABB()
	var skinned: bool = body is MonsterBody
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree():
			continue
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter(&"part", float(mi.get_meta(&"part", 0)))
		m.set_shader_parameter(&"skinned", bool(mi.get_meta(&"skinned", false)))
		for i: int in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, null)
		mi.material_override = m
		mats.append(m)
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if box.size == Vector3.ZERO else box.merge(b)
	# The model faces -Z: yaw 0 looks at its front, 90 at its left side.
	var dir: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(yaw))
	dir = (dir * cos(deg_to_rad(pitch)) + Vector3.UP * sin(deg_to_rad(pitch))).normalized()
	var r: float = box.size.length() * 0.5
	var up: Vector3 = Vector3.FORWARD if pitch > 89.0 else Vector3.UP
	_cam.look_at_from_position(box.get_center() + dir * (r + 10.0), box.get_center(), up)
	_cam.near = 1.0
	_cam.far = r * 2.0 + 20.0
	_cam.size = _extent(box) * (1.7 if subject == "flyer" else 1.15 if skinned else 1.04)  # a pose reaches past the bind pose's box
	for m: ShaderMaterial in mats:
		m.set_shader_parameter(&"near_z", 10.0)
		m.set_shader_parameter(&"span", r * 2.0)
	for mode: int in 2:
		for m: ShaderMaterial in mats:
			m.set_shader_parameter(&"mode", mode)
		for f: int in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img: Image = _view.get_texture().get_image()
		img.convert(Image.FORMAT_RGBAF)
		var f := FileAccess.open("%s/%s.%d.bin" % [_out, id, mode], FileAccess.WRITE)
		f.store_buffer(img.get_data())
		f.close()
	var px: Dictionary[String, Array] = {}
	for k: String in points:
		var p: Vector2 = _cam.unproject_position(points[k])
		px[k] = [p.x, p.y]
	var js := FileAccess.open("%s/%s.json" % [_out, id], FileAccess.WRITE)
	js.store_string(JSON.stringify({"side": SIDE, "metres_per_px": _cam.size / float(SIDE), "span": r * 2.0, "points": px}))
	js.close()
	print("render_screen_art: ", id, " box ", box.size)
	body.free()


## The square that holds the box as the camera sees it.
func _extent(box: AABB) -> float:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i: int in 8:
		var p: Vector3 = _cam.global_transform.affine_inverse() * box.get_endpoint(i)
		lo = lo.min(Vector2(p.x, p.y))
		hi = hi.max(Vector2(p.x, p.y))
	return maxf(maxf(absf(lo.x), absf(hi.x)), maxf(absf(lo.y), absf(hi.y))) * 2.0


func _build(subject: String, points: Dictionary[String, Vector3], top: bool) -> Node3D:
	if subject == "mech":
		return _mech(points)
	if subject.begins_with("kit:"):
		var w: Node3D = _piece(subject.get_slice(":", 1))
		_view.add_child(w)
		var muzzle := w.find_child("*MuzzlePoint", true, false) as Node3D
		if muzzle != null:
			points["muzzle"] = muzzle.global_position
		return w
	return _kaiju(subject, points, top)


func _piece(node: String) -> Node3D:
	var kit: Node = (load("res://assets/models/mech/mech_kit.glb") as PackedScene).instantiate()
	var n: Node3D = kit.get_node(NodePath(node)) as Node3D
	kit.remove_child(n)
	n.owner = null
	for c: Node in n.find_children("*", "", true, false):
		c.owner = null
	kit.free()
	n.transform = Transform3D.IDENTITY
	return n


func _mech(points: Dictionary[String, Vector3]) -> Node3D:
	var b := MechBody.new()
	_view.add_child(b)
	b.build()
	b.pose(0.0, 0.0, 0.0, 0.0, 0.0)
	b.pose_arms(0.0, 0.0, 0.0)
	for mi: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false):
		var part: StringName = &"torso"
		var n := String(mi.name)
		if n == "Sensors":
			part = &"sensors"
		elif n in ["Pelvis", "Shell_L", "Shell_R", "Strut_L", "Strut_R", "Shin_L", "Shin_R"]:
			part = &"legs"
		elif n in ["Pad_L", "Forearm_L", "Rod_L", "Fist_L"]:
			part = &"left_arm"
		elif n in ["Pad_R", "Forearm_R", "Rod_R", "Fist_R"]:
			part = &"right_arm"
		mi.set_meta(&"part", MECH_PARTS.find(part))
	for comp: StringName in b.hitboxes:
		points[String(comp)] = (b.hitboxes[comp] as Area3D).global_position
	return b


func _kaiju(plan: String, points: Dictionary[String, Vector3], top: bool) -> Node3D:
	var style: int = BodyPlan.Style.keys().find(plan.to_upper())
	var seed_id: int = 4100
	while MonsterGenerator.generate(seed_id, 0).plan != style:
		seed_id += 1
	var stats: MonsterStats = MonsterGenerator.generate(seed_id, 0)
	stats.body_scale = 1.0
	var b := MonsterBody.new()
	_view.add_child(b)
	b.build(b, stats)
	# An attack stance: jaw open, the far arm reaching, wings spread from above.
	b.flap = 1.0 if plan == "flyer" and top else 0.0
	b.jaw_open = 1.0
	b.rage = 1.0
	b.act_snap = true
	if plan != "quadruped":
		b.act_target[MonsterBody.Act.REACH_R] = 0.6
		b.act_target[MonsterBody.Act.REACH_L] = 0.6 if top else 0.08
		b.act_target[MonsterBody.Act.LUNGE] = 0.4
	for i: int in 40:
		b.pose(0.05, 0.0, Vector3.INF, 0.0, 0.0, 0.0)
	b.skeleton.force_update_all_bone_transforms()
	for mi: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false):
		match b.model.materials.get(StringName(mi.name), &"skin"):
			&"eye":
				mi.set_meta(&"part", 12)
			&"core":
				mi.set_meta(&"part", 13)
			_:
				mi.set_meta(&"skinned", true)
	for id: StringName in b.aim_nodes:
		points[String(id)] = (b.aim_nodes[id] as Node3D).global_position
	for e: StringName in [&"eye_l", &"eye_r"]:
		points[String(e)] = b.head.global_transform * ((b.model.sockets[e] as Vector3) - _rest(b, b.head))
	return b


## A pivot's bind-space position: MonsterBody keeps them private, so read it off the skeleton.
func _rest(b: MonsterBody, pivot: Node3D) -> Vector3:
	return b.skeleton.get_bone_global_rest(b.skeleton.find_bone(pivot.name)).origin
