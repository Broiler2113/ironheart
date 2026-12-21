class_name MonsterBody
extends Node3D
## Monster rig (about 60 m tall at scale 1): pelvis, two legs, a torso with
## four back plates over a glowing chest core, neck, head with eyes and a
## hinged jaw, two arms and a tail. A plan with a KaijuModel (MODELS) wears a
## sourced sculpt, skinned to bones that carry the pivots' names: the pivots
## are laid out at its joints, every frame each bone follows its pivot, and
## hitboxes are capsules along its bones. Plans without one still build the
## old primitive layout: a quadruped's torso lies level on its arms as
## forelegs, a serpent rises from two ground coils (its legs) with a longer
## tail. The whole rig scales by MonsterStats.body_scale. Part hitboxes
## (Area3D on MONSTER_HITBOX) ride on the joints. Local -Z is forward. pose()
## drives breathing, gait, stagger, collapse and head tracking;
## sever()/detach() turn parts into rigid bodies.

const ORGANIC: String = "res://data/monster/organic/%s.tres"
## Body plan -> its sculpted body (tools/derive_kaiju.py).
const MODELS: Dictionary = {BodyPlan.Style.BIPED: "res://data/monster/models/lizard.tres",
	BodyPlan.Style.QUADRUPED: "res://data/monster/models/tortoise.tres",
	BodyPlan.Style.SERPENTINE: "res://data/monster/models/naga.tres",
	BodyPlan.Style.FLYER: "res://data/monster/models/fly.tres"}
## A model mesh's part index in the skin shader's part_damage[] (tools/derive_kaiju.py PARTS).
const PARTS: Array[StringName] = [&"core", &"head", &"jaw", &"left_arm", &"right_arm", &"tail", &"plate_1", &"plate_2",
	&"plate_3", &"plate_4", &"left_leg", &"right_leg"]
## A model bone -> the joint its hitbox capsule runs to (else KaijuModel.tips).
const NEXT_JOINT: Dictionary = {&"Pelvis": &"Torso", &"Torso": &"Neck", &"Neck": &"Head", &"Shoulder0": &"Elbow0",
	&"Elbow0": &"Hand0", &"Shoulder1": &"Elbow1", &"Elbow1": &"Hand1", &"Hip0": &"Knee0", &"Knee0": &"Ankle0",
	&"Hip1": &"Knee1", &"Knee1": &"Ankle1"}
## Vein glow by an ability's element (DamageInfo.Type): the hide's ability variant.
const VEIN_COLORS: Dictionary = {DamageInfo.Type.ACID: Color(0.45, 1.0, 0.1), DamageInfo.Type.SHOCK: Color(0.3, 0.6, 1.0),
	DamageInfo.Type.PLASMA: Color(0.7, 0.3, 1.0)}
const FIRE_GLOW := Color(1.0, 0.42, 0.12)
const PELVIS_Y: float = 29.0
const SERPENT_PELVIS_Y: float = 6.0
const SEVER_TAIL_AT: int = 1
const PLATE_IDS: Array[StringName] = [&"plate_1", &"plate_2", &"plate_3", &"plate_4"]
const ARM_IDS: Array[StringName] = [&"left_arm", &"right_arm"]
const LEG_IDS: Array[StringName] = [&"left_leg", &"right_leg"]

## Attack pose channels (act_target, set by the AI each frame; eased in pose()).
## RAISE lifts an arm out for a swing, SWEEP swings it across (-1..1), REACH
## pushes it forward and up (grab, hold); TAIL swings the tail (-1..1);
## STOMP lifts the right leg; REAR rears the torso up; LUNGE pushes it
## forward; THRASH swings the neck (-1..1).
enum Act { RAISE_L, RAISE_R, SWEEP_L, SWEEP_R, REACH_L, REACH_R, TAIL, STOMP, REAR, LUNGE, THRASH, COUNT }

var pelvis: Node3D
var torso: Node3D
var neck: Node3D
var head: Node3D
var jaw: Node3D
var shoulders: Array[Node3D] = []
var elbows: Array[Node3D] = []
var hands: Array[Node3D] = []
var hips: Array[Node3D] = []
var knees: Array[Node3D] = []
var ankles: Array[Node3D] = []
var tail: Array[Node3D] = []
var plates: Dictionary = {}  ## plate id -> pivot
var ribs: Array[Node3D] = []  ## rib halves over the core; swing open in phase 4
var hitboxes: Dictionary = {}  ## part id -> Array of Area3D
var aim_nodes: Dictionary = {}  ## part id -> Node3D the HUD and missiles aim at
var limb_roots: Dictionary = {}  ## severable part id -> joint that detaches
var stumps: Dictionary = {}  ## severable part id -> wound mesh shown after severing
var skin_meshes: Dictionary = {}  ## part id -> Array of MeshInstance3D wearing the wound shader
## Joint (a hitbox's parent) -> DamageMarks in its space (spec v2 14).
var marks: Dictionary = {}
## 0 = closed. The AI opens it for roars and bites.
var jaw_open: float = 0.0
var act_target := PackedFloat32Array()
## 0..1 eye glow boost while an attack winds up.
var eye_flare: float = 0.0

var _owner_target: Node = null
var _hide: ShaderMaterial
var _belly: ShaderMaterial
var _skin_mats: Array[ShaderMaterial] = []  ## one per skin mesh, for its marks
var _bone: ShaderMaterial
var _claw: ShaderMaterial
var _osteoderm: ShaderMaterial
var _gum: ShaderMaterial
var _wound: ShaderMaterial
var _core_mat: ShaderMaterial
var _eye_mat: ShaderMaterial
var _glow_clock: float = 0.0
var _t: float = 0.0
var _jaw_broken: bool = false
var _core_open: float = 0.0
var _core_open_target: bool = false
var _act := PackedFloat32Array()
var _blind: bool = false
var _plan: BodyPlan.Style = BodyPlan.Style.BIPED
## A flyer's wing pivots and how airborne it is (0..1, the Monster sets it).
var wings: Array[Node3D] = []
var flap: float = 0.0
var _pelvis_y: float = PELVIS_Y
## Rest angles (rad) of the torso, neck, shoulders and elbows, and how far
## the torso tips when the monster collapses.
var _torso_rest: float = -0.45
var _neck_rest: float = -0.55
var _shoulder_rest: float = 0.95
var _elbow_rest: float = 0.9
var _collapse_tip: float = 0.35
var _flinch: Vector3 = Vector3.ZERO
var _flinch_vel: Vector3 = Vector3.ZERO
var _limb_kick: Array[float] = [0.0, 0.0]
var _limb_kick_vel: Array[float] = [0.0, 0.0]
## 1 on the primitive layout (its pose() angles bend straight limbs into a
## stance); 0 on a model, whose sculpted pose is the stance.
var _rest_k: float = 1.0
var _coiled: bool = false  ## a sculpted serpent: its body lies on the ground from the pelvis

## The sculpted body, when the plan has one.
var model: KaijuModel
var skeleton: Skeleton3D
var _bones: Array[Node3D] = []  ## pivot per skeleton bone
var _bone_a: Array[Transform3D] = []
var _bone_c: Array[Transform3D] = []
var _pivots: Dictionary = {}  ## bone name -> pivot
var _rest_pos: Dictionary = {}  ## pivot -> its bind-space position
var _pieces: Dictionary = {}  ## pivot -> model meshes that go with it when it detaches
var _stump_mesh: Dictionary = {}  ## severable part -> its hidden cap mesh
var _part_damage := PackedFloat32Array()
var _skin_marks: DamageMarks
var _part_marks: Dictionary = {}  ## part -> marks it took
var _crook := PackedVector3Array()  ## per bone: the body's constant asymmetric bend
var _twitch_w := PackedFloat32Array()  ## per bone: how hard it twitches
var _skin_seed: float = 0.0
var _core_light: OmniLight3D
var _core_glow: float = 1.0


func build(damage_target: Node, stats: MonsterStats) -> void:
	_owner_target = damage_target
	act_target.resize(Act.COUNT)
	_act.resize(Act.COUNT)
	_plan = stats.plan
	scale = Vector3.ONE * stats.body_scale
	match _plan:
		BodyPlan.Style.QUADRUPED:
			_collapse_tip = 0.1
		BodyPlan.Style.SERPENTINE:
			_pelvis_y = SERPENT_PELVIS_Y
			_torso_rest = -0.15
			_collapse_tip = 1.0
	var hue: float = stats.skin_hue
	# Sickly, washed-out hues: diseased skin, not a painted suit.
	_hide = _organic(_pick_hide(_plan, hue), Color.from_hsv(hue, 0.15, 0.4) if hue > 0.0 else Color.TRANSPARENT)
	_belly = _organic(&"hide_membrane" if _plan == BodyPlan.Style.FLYER else &"belly",
		Color.from_hsv(fposmod(hue + 0.08, 1.0), 0.14, 0.48) if hue > 0.0 else Color.TRANSPARENT)
	_variants(stats, [_hide, _belly])
	_bone = _organic(&"bone")
	_claw = _organic(&"claw")
	_osteoderm = _organic(&"plate")
	_gum = _organic(&"gum")
	_wound = _organic(&"wound")
	_core_mat = _organic(&"core")
	_eye_mat = _organic(&"eye")
	if MODELS.has(_plan):
		model = load(MODELS[_plan]) as KaijuModel
		_build_model(stats)
	else:
		_build_primitives(stats)
	_size_parts(stats.part_scale)
	if model == null:
		_map_skin()
	Settings.changed.connect(_apply_gore)
	_apply_gore()
	_core_light = torso.get_node("CoreLight") as OmniLight3D
	pose(0.0, 0.0, 0.0, Vector3.INF, 0.0, 0.0, 0.0)


func _build_primitives(stats: MonsterStats) -> void:
	pelvis = MeshUtil.pivot("Pelvis", self, Vector3(0.0, _pelvis_y, 0.0))
	MeshUtil.capsule(7.0, 19.0, _hide, pelvis, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	_hitbox(&"core", pelvis, _capsule(7.0, 19.0), Vector3.ZERO, Vector3(0.0, 0.0, 90.0), stats.torso_mult, DamageInfo.Hit.ARMOR)
	_build_legs()
	_build_torso(stats)
	_build_head(stats)
	_build_arms()
	_build_tail()
	_mount_sculpted_details()


## The plan's sculpted body: pivots at its joints (rest rotation zero, so
## every pivot frame lines up with the model's), hitboxes along its bones,
## a material per mesh by KaijuModel.materials.
func _build_model(stats: MonsterStats) -> void:
	_rest_k = 0.0
	_coiled = _plan == BodyPlan.Style.SERPENTINE
	_torso_rest = 0.0
	_neck_rest = 0.0
	_shoulder_rest = 0.0
	_elbow_rest = 0.0
	var inst: Node3D = model.scene.instantiate() as Node3D
	inst.name = "Model"
	add_child(inst)
	skeleton = inst.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var n: int = skeleton.get_bone_count()
	_bones.resize(n)
	_bone_a.resize(n)
	_bone_c.resize(n)
	for r: int in skeleton.get_parentless_bones():
		_add_bone(r)
	pelvis = _pivots[&"Pelvis"]
	torso = _pivots[&"Torso"]
	neck = _pivots[&"Neck"]
	head = _pivots[&"Head"]
	jaw = _pivots[&"Jaw"]
	for i: int in 2:
		hips.append(_pivots[StringName("Hip%d" % i)])
		knees.append(_pivots[StringName("Knee%d" % i)])
		ankles.append(_pivots[StringName("Ankle%d" % i)])
		shoulders.append(_pivots[StringName("Shoulder%d" % i)])
		elbows.append(_pivots[StringName("Elbow%d" % i)])
		hands.append(_pivots[StringName("Hand%d" % i)])
	while _pivots.has(StringName("Tail%d" % tail.size())):
		tail.append(_pivots[StringName("Tail%d" % tail.size())])
	for w: StringName in [&"Wing0", &"Wing1"]:
		if _pivots.has(w):
			wings.append(_pivots[w])
	for rib: StringName in [&"RibL", &"RibR"]:
		if _pivots.has(rib):
			(_pivots[rib] as Node3D).set_meta(&"side", -1.0 if rib == &"RibL" else 1.0)
			ribs.append(_pivots[rib])
	_pelvis_y = pelvis.position.y
	_part_damage.resize(PARTS.size())
	_skin_marks = DamageMarks.new(4.0)

	var sk: Dictionary = model.sockets
	var core_at: Vector3 = sk[&"core"] - _rest_pos[torso]
	var light := OmniLight3D.new()
	light.name = "CoreLight"
	light.light_color = Color(1.0, 0.45, 0.15)
	light.omni_range = 26.0
	light.light_energy = 1.0
	light.position = core_at + Vector3(0.0, 0.0, -2.0)
	torso.add_child(light)
	for i: int in PLATE_IDS.size():
		var id: StringName = PLATE_IDS[i]
		var p := MeshUtil.pivot("Plate%d" % (i + 1), torso, sk[id] - _rest_pos[torso])
		_rest_pos[p] = sk[id]
		plates[id] = p

	var tm: float = stats.torso_mult
	_bone_hitbox(&"core", &"Pelvis", tm, DamageInfo.Hit.ARMOR)
	_bone_hitbox(&"core", &"Torso", tm, DamageInfo.Hit.ARMOR)
	aim_nodes[&"core"] = _hitbox(&"core", torso, _sphere(model.height * 0.07), core_at)
	for i: int in 2:
		var leg: StringName = LEG_IDS[i]
		aim_nodes[leg] = _bone_hitbox(leg, StringName("Hip%d" % i))
		_bone_hitbox(leg, StringName("Knee%d" % i))
		_bone_hitbox(leg, StringName("Ankle%d" % i))
		var arm: StringName = ARM_IDS[i]
		_bone_hitbox(arm, StringName("Shoulder%d" % i))
		aim_nodes[arm] = _bone_hitbox(arm, StringName("Elbow%d" % i))
		_bone_hitbox(arm, StringName("Hand%d" % i))
		limb_roots[arm] = shoulders[i]
	_bone_hitbox(&"head", &"Neck")
	aim_nodes[&"head"] = _bone_hitbox(&"head", &"Head")
	for e: StringName in [&"eye_l", &"eye_r"]:
		_hitbox(&"head", head, _sphere(model.height * 0.03), sk[e] - _rest_pos[head], Vector3.ZERO, stats.eye_mult,
			DamageInfo.Hit.WEAK)
	aim_nodes[&"jaw"] = _bone_hitbox(&"jaw", &"Jaw")
	for i: int in tail.size():
		var hb: Area3D = _bone_hitbox(&"tail", StringName("Tail%d" % i))
		if i == 2:
			aim_nodes[&"tail"] = hb
	limb_roots[&"tail"] = tail[SEVER_TAIL_AT]
	for id: StringName in PLATE_IDS:
		var size: Vector3 = (sk.get(StringName(String(id) + "_size"), Vector3.ONE * 4.0) as Vector3).abs()
		aim_nodes[id] = _hitbox(id, plates[id], _box(size + Vector3.ONE * 0.8), Vector3.ZERO)
		(aim_nodes[id] as Node3D).set_meta(&"top_attack", stats.plate_missile_climb)
	for id: StringName in [&"left_arm", &"right_arm", &"tail"]:
		var root: Node3D = limb_roots[id]
		var st := MeshUtil.pivot("Stump_" + String(id), root.get_parent() as Node3D, root.position)
		st.visible = false
		stumps[id] = st

	for m: ShaderMaterial in [_hide, _belly, _bone, _claw, _osteoderm, _gum, _wound, _core_mat, _eye_mat]:
		m.set_shader_parameter(&"skinned", true)
	_eye_mat.set_shader_parameter(&"pupils", [Vector4(sk[&"eye_l"].x, sk[&"eye_l"].y, sk[&"eye_l"].z, model.height * 0.008),
		Vector4(sk[&"eye_r"].x, sk[&"eye_r"].y, sk[&"eye_r"].z, model.height * 0.008)])
	_eye_mat.set_shader_parameter(&"has_pupils", true)
	var piece_root: Dictionary = {&"LeftArm": shoulders[0], &"RightArm": shoulders[1], &"TailEnd": tail[SEVER_TAIL_AT],
		&"Plate1": plates[&"plate_1"], &"Plate2": plates[&"plate_2"], &"Plate3": plates[&"plate_3"], &"Plate4": plates[&"plate_4"]}
	var stump_of: Dictionary = {&"Stump_LeftArm": &"left_arm", &"Stump_RightArm": &"right_arm", &"Stump_TailEnd": &"tail"}
	# Barbs on a severable limb's bones (Barbs_<bone>) go with it.
	for root: Node3D in [shoulders[0], shoulders[1], tail[SEVER_TAIL_AT]]:
		var under: Array[Node] = root.find_children("*", "Node3D", true, false)
		under.append(root)
		for p: Node in under:
			piece_root[StringName("Barbs_" + p.name)] = root
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(stats.display_name) ^ hash(stats.skin_hue)
	_skin_seed = rng.randf() * 10.0
	_crook.resize(n)
	_twitch_w.resize(n)
	for i: int in n:
		var bn: String = skeleton.get_bone_name(i)
		var legs: bool = bn.begins_with("Pelvis") or bn.begins_with("Hip") or bn.begins_with("Knee") or bn.begins_with("Ankle")
		_twitch_w[i] = 0.15 if legs else (0.5 if bn == "Torso" else 1.0)
		if not legs:
			_crook[i] = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * 0.09
	var body_mesh: MeshInstance3D = null
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		var nm := StringName(mi.name)
		var mat: ShaderMaterial
		var slot: StringName = model.materials.get(nm, &"skin")
		match slot:
			&"skin", &"plate", &"membrane":
				mat = ({&"plate": _osteoderm, &"membrane": _belly}.get(slot, _hide) as ShaderMaterial).duplicate() as ShaderMaterial
				_skin_mats.append(mat)
			&"eye":
				mat = _eye_mat
			&"core":
				mat = _core_mat
			&"bone":
				mat = _bone
			_:
				mat = _wound
		mi.material_override = mat
		mi.set_instance_shader_parameter(&"seed", _skin_seed)
		if nm == &"Body":
			body_mesh = mi
		if piece_root.has(nm):
			var root: Node3D = piece_root[nm]
			if not _pieces.has(root):
				_pieces[root] = []
			(_pieces[root] as Array).append(mi)
		if stump_of.has(nm):
			mi.visible = false
			_stump_mesh[stump_of[nm]] = mi
	for id: StringName in PARTS:
		if not String(id).begins_with("plate"):
			skin_meshes[id] = [body_mesh]
	for i: int in 2:
		(skin_meshes[ARM_IDS[i]] as Array).append_array(_pieces.get(shoulders[i], []))
	(skin_meshes[&"tail"] as Array).append_array(_pieces.get(tail[SEVER_TAIL_AT], []))


## A pivot for skeleton bone `i` (then its children): its parent bone's
## pivot, at the joint; and the transforms that turn the pivot's into the
## bone's pose (bone_local = A * pivot.transform * C).
func _add_bone(i: int) -> void:
	var rest: Transform3D = skeleton.get_bone_global_rest(i)
	var p: int = skeleton.get_bone_parent(i)
	var parent_rest: Transform3D = skeleton.get_bone_global_rest(p) if p >= 0 else Transform3D.IDENTITY
	var parent_node: Node3D = _bones[p] if p >= 0 else self
	var piv := MeshUtil.pivot(skeleton.get_bone_name(i), parent_node, rest.origin - (parent_rest.origin if p >= 0 else Vector3.ZERO))
	_bones[i] = piv
	_pivots[StringName(skeleton.get_bone_name(i))] = piv
	_rest_pos[piv] = rest.origin
	_bone_a[i] = parent_rest.affine_inverse() * Transform3D(Basis(), parent_rest.origin) if p >= 0 else Transform3D.IDENTITY
	_bone_c[i] = Transform3D(Basis(), -rest.origin) * rest
	for c: int in skeleton.get_bone_children(i):
		_add_bone(c)


## A capsule along a model bone, from its joint to the next joint or its tip.
func _bone_hitbox(part: StringName, bone: StringName, zone_mult: float = 1.0, zone_kind: int = -1) -> Area3D:
	var piv: Node3D = _pivots[bone]
	var from: Vector3 = _rest_pos[piv]
	var to: Vector3 = _rest_pos[_pivots[NEXT_JOINT[bone]]] if NEXT_JOINT.has(bone) else model.tips.get(bone, from + Vector3.UP)
	if bone.begins_with("Tail") and _pivots.has(StringName("Tail%d" % (int(String(bone).substr(4)) + 1))):
		to = _rest_pos[_pivots[StringName("Tail%d" % (int(String(bone).substr(4)) + 1))]]
	var r: float = float(model.radii.get(bone, 3.0)) * 1.1
	var d: Vector3 = to - from
	var a: Area3D = _hitbox(part, piv, _capsule(r, d.length() + r * 2.0), d * 0.5, Vector3.ZERO, zone_mult, zone_kind)
	if d.length() > 0.01:
		a.basis = Basis(Quaternion(Vector3.UP, d.normalized()))
	return a


## Bones follow their pivots (after pose()), bent by the body's crook, a
## tremor and rare violent spasms, worse as it gets hurt. Only the model
## twitches: hitboxes stay on the pivots.
func _sync_skeleton() -> void:
	var hurt: float = 0.0
	for v: float in _part_damage:
		hurt += v
	var k: float = 1.0 + 2.5 * hurt / float(_part_damage.size())
	for i: int in _bones.size():
		var ph: float = float(i) * 2.399
		var spasm: float = pow(maxf(sin(_t * 0.61 + ph) * sin(_t * 1.53 + ph * 1.7), 0.0), 10.0)
		var shake := Vector3(sin(_t * 23.0 + ph), sin(_t * 19.0 + ph * 2.1), sin(_t * 29.0 + ph * 0.7))
		var e: Vector3 = _crook[i] + shake * (0.004 + spasm * 0.11) * k * _twitch_w[i]
		skeleton.set_bone_pose(i, _bone_a[i] * _bones[i].transform * Transform3D(Basis.from_euler(e)) * _bone_c[i])


static func _pick_hide(plan: BodyPlan.Style, hue: float) -> StringName:
	match plan:
		BodyPlan.Style.QUADRUPED:
			return &"hide_volcanic" if hue > 0.5 else &"hide_rock"
		BodyPlan.Style.SERPENTINE:
			return &"hide_scaled"
		_:
			return &"hide_scaled" if hue < 0.45 else &"hide_volcanic"


func _mount_sculpted_details() -> void:
	_attach_detail("monster.part.head", head)
	_attach_detail("monster.part.jaw", jaw)
	_attach_detail("monster.part.torso", torso)
	for pid: StringName in plates:
		_attach_detail("monster.part.plate", plates[pid] as Node3D)
	if elbows.size() >= 2:
		_attach_detail("monster.part.left_arm", elbows[0])
		_attach_detail("monster.part.right_arm", elbows[1])
	if hips.size() >= 2:
		_attach_detail("monster.part.left_leg", hips[0])
		_attach_detail("monster.part.right_leg", hips[1])
	for i: int in range(0, tail.size(), 2):
		_attach_detail("monster.part.tail", tail[i])
	var plan_names: Dictionary = {
		BodyPlan.Style.BIPED: "biped",
		BodyPlan.Style.QUADRUPED: "quadruped",
		BodyPlan.Style.SERPENTINE: "serpentine",
		BodyPlan.Style.FLYER: "flyer",
	}
	_attach_detail("monster.plan.%s" % str(plan_names.get(_plan, "biped")), torso)


func _attach_detail(slot_id: String, parent: Node3D) -> void:
	if parent == null or not ContentRegistry.has_asset(slot_id):
		return
	var gpath: String = ContentRegistry.resolve_path(slot_id)
	if gpath == "" or not gpath.ends_with(".glb") or not ResourceLoader.exists(gpath):
		return
	var ps: PackedScene = load(gpath) as PackedScene
	if ps == null:
		return
	var inst: Node3D = ps.instantiate() as Node3D
	if inst == null:
		return
	inst.name = "Detail_" + slot_id.replace(".", "_")
	# The GLB declares its anatomical attach point; align it to the rig joint
	# instead of assuming the exported origin is the mount.
	var attach: Node3D = inst.find_child("Joint_Attach", true, false) as Node3D
	if attach != null and attach.get_parent() == inst:
		inst.transform = attach.transform.affine_inverse()
	# Hide the Stump helper subnode inside the intact detail mesh (stump shows only on sever).
	var st_n: Node = inst.find_child("Stump", true, false)
	if st_n is Node3D:
		(st_n as Node3D).visible = false
	parent.add_child(inst)
	_rebind_monster_mats(inst)


func _rebind_monster_mats(n: Node) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var sm: Material = mi.mesh.surface_get_material(0)
			var mname: String = sm.resource_name if sm != null else ""
			if mname.contains("osteoderm"):
				mi.material_override = _osteoderm
			elif mname.contains("gum"):
				mi.material_override = _gum
			elif mname.contains("bone"):
				mi.material_override = _bone
			elif mname.contains("claw"):
				mi.material_override = _claw
			elif mname.contains("core"):
				mi.material_override = _core_mat
			elif mname.contains("wound"):
				mi.material_override = _wound
			else:
				mi.material_override = _hide
	for c: Node in n.get_children():
		_rebind_monster_mats(c)


## Part types' model sizes (MonsterStats.part_scale, by slot). Legs, and
## a quadruped's forelegs, keep theirs: the feet must stay on the ground.
func _size_parts(sizes: Dictionary) -> void:
	var joints: Dictionary = {&"head": [head], &"plate": plates.values()}
	if not _coiled:
		joints[&"tail"] = [tail[0]]
	if not _quad():
		joints[&"arm"] = shoulders
	for slot: StringName in joints:
		for n: Node3D in joints[slot]:
			n.scale = Vector3.ONE * float(sizes.get(slot, 1.0))


## A MasterOrganic material from data/monster/organic/<id>.tres; `tint`
## (alpha > 0) replaces its base colour (the monster's skin hue).
static func _organic(id: StringName, tint: Color = Color.TRANSPARENT) -> ShaderMaterial:
	var m: ShaderMaterial = (load(ORGANIC % id) as OrganicMaterialDef).make()
	if tint.a > 0.0:
		m.set_shader_parameter(&"base_color", Color(tint, 1.0))
	return m


## Biome and ability variants (spec v2.2 4.5) through material parameters:
## the biome's dirt, soot or frost and wetness, veins in the element of the
## monster's first elemental ability.
func _variants(stats: MonsterStats, mats: Array[ShaderMaterial]) -> void:
	var b: BiomeDef = GameState.biome.def if GameState.biome else null
	var vein := Color(1.0, 0.3, 0.05)
	var gen: MonsterGenConfig = MonsterGenConfig.get_config()
	for ab: AbilityDef in gen.abilities:
		if stats.abilities.has(ab.id) and VEIN_COLORS.has(ab.element):
			vein = VEIN_COLORS[ab.element]
			break
	for m: ShaderMaterial in mats:
		m.set_shader_parameter(&"vein_color", vein)
		if b != null and b.organic_dirt.a > 0.0:
			m.set_shader_parameter(&"dirt_color", Color(b.organic_dirt, 1.0))
			m.set_shader_parameter(&"dirt_amount", b.organic_dirt.a)
		if b != null:
			m.set_shader_parameter(&"wetness", float(m.get_shader_parameter(&"wetness")) + b.organic_wetness)


## Skin meshes belong to the part whose hitbox shares their joint. Each
## gets its own copy of the skin material to carry its damage marks.
func _map_skin() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for id: StringName in hitboxes:
		var list: Array[MeshInstance3D] = []
		for a: Area3D in hitboxes[id]:
			for c: Node in a.get_parent().get_children():
				var mi := c as MeshInstance3D
				if mi and (mi.material_override == _hide or mi.material_override == _belly) and not mi.has_meta(&"skin_part"):
					mi.set_meta(&"skin_part", id)
					var m := (mi.material_override as ShaderMaterial).duplicate() as ShaderMaterial
					mi.material_override = m
					_skin_mats.append(m)
					mi.set_instance_shader_parameter(&"seed", _skin_seed)
					mi.set_instance_shader_parameter(&"damage", 0.0)
					list.append(mi)
		skin_meshes[id] = list


## A damage mark where a hit lands, in the space of the hitbox's joint, on
## every skin mesh of that joint.
func add_mark(hitbox: Node3D, world: Vector3, radius: float, depth: float, kind: int) -> void:
	var joint: Node3D = hitbox.get_parent() as Node3D
	if model:
		# In bind space: the joint's rest position plus the hit in its frame
		# (pivot frames line up with the model's at rest).
		_skin_marks.add(_rest_pos.get(joint, Vector3.ZERO) + joint.to_local(world), radius, depth, kind)
		var part: StringName = hitbox.get_meta(&"part_id")
		_part_marks[part] = int(_part_marks.get(part, 0)) + 1
		var bu: Array = _skin_marks.uniforms(Transform3D.IDENTITY)
		for mat: ShaderMaterial in _skin_mats:
			mat.set_shader_parameter(&"mark_count", _skin_marks.size())
			mat.set_shader_parameter(&"marks", bu[0])
			mat.set_shader_parameter(&"mark_info", bu[1])
		return
	if not marks.has(joint):
		marks[joint] = DamageMarks.new(4.0)
	var m: DamageMarks = marks[joint]
	m.add(joint.to_local(world), radius, depth, kind)
	for c: Node in joint.get_children():
		var mi := c as MeshInstance3D
		if mi and mi.has_meta(&"skin_part"):
			var u: Array = m.uniforms(mi.transform.affine_inverse())
			var mat := mi.material_override as ShaderMaterial
			mat.set_shader_parameter(&"mark_count", m.size())
			mat.set_shader_parameter(&"marks", u[0])
			mat.set_shader_parameter(&"mark_info", u[1])


## Marks on a part, over all its joints.
func mark_count(id: StringName) -> int:
	if model:
		return int(_part_marks.get(id, 0))
	var joints: Dictionary = {}
	for a: Area3D in hitboxes.get(id, []):
		joints[a.get_parent()] = true
	var n: int = 0
	for j: Node in joints:
		n += (marks[j] as DamageMarks).size() if marks.has(j) else 0
	return n


## Opens the wound shader on a part (0 = intact, 1 = torn open).
func set_wound(id: StringName, amount: float) -> void:
	if model:
		var i: int = PARTS.find(id)
		if i >= 0:
			_part_damage[i] = clampf(amount, 0.0, 1.0)
			for mat: ShaderMaterial in _skin_mats:
				mat.set_shader_parameter(&"part_damage", _part_damage)
		return
	for mi: MeshInstance3D in skin_meshes.get(id, []):
		mi.set_instance_shader_parameter(&"damage", clampf(amount, 0.0, 1.0))


func wound(id: StringName) -> float:
	if model:
		var i: int = PARTS.find(id)
		return _part_damage[i] if i >= 0 else 0.0
	var list: Array = skin_meshes.get(id, [])
	var v: Variant = (list[0] as MeshInstance3D).get_instance_shader_parameter(&"damage") if not list.is_empty() else null
	return float(v) if v != null else 0.0


## Thermal vision (a mech module): the hide glows and fog no longer hides
## it (a copy of the skin shader with fog off).
func set_thermal(on: bool) -> void:
	var sh: Shader = _hide.shader
	if on and not sh.code.contains("fog_disabled"):
		sh = Shader.new()
		sh.code = _hide.shader.code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode fog_disabled;")
	for m: ShaderMaterial in _skin_mats + [_hide, _belly]:
		m.shader = sh
		m.set_shader_parameter(&"thermal", 1.0 if on else 0.0)


## Gore Off: no flesh in wounds and stumps read as capped carapace.
func _apply_gore() -> void:
	var g: float = VfxManager.gore_scale()
	for m: ShaderMaterial in _skin_mats + [_hide, _belly, _gum, _wound, _core_mat]:
		m.set_shader_parameter(&"gore", g)
	_wound.set_shader_parameter(&"base_color", Color(0.45, 0.05, 0.05) if g > 0.0 else Color(0.1, 0.095, 0.09))
	_wound.set_shader_parameter(&"emission_energy", 0.4 if g > 0.0 else 0.0)
	_wound.set_shader_parameter(&"has_skin_tex", g > 0.0)


func _build_legs() -> void:
	for i: int in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var id: StringName = LEG_IDS[i]
		var hip := MeshUtil.pivot("Hip%d" % i, pelvis, Vector3(8.0 * side, -1.0, 0.0))
		MeshUtil.capsule(4.4, 17.0, _hide, hip, Vector3(0.0, -7.5, 0.0))
		var knee := MeshUtil.pivot("Knee%d" % i, hip, Vector3(0.0, -15.0, 0.0))
		MeshUtil.capsule(3.3, 15.0, _hide, knee, Vector3(0.0, -6.5, 0.0))
		var ankle := MeshUtil.pivot("Ankle%d" % i, knee, Vector3(0.0, -13.0, 0.0))
		MeshUtil.box(Vector3(7.5, 3.0, 11.0), _hide, ankle, Vector3(0.0, -1.2, -2.0))
		MeshUtil.box(Vector3(6.6, 1.2, 5.2), _osteoderm, ankle, Vector3(0.0, -0.2, -5.4), Vector3(-10.0, 0.0, 0.0))
		for c: int in (3 if _plan != BodyPlan.Style.SERPENTINE else 0):
			MeshUtil.cylinder(0.04, 0.55, 4.2, _claw, ankle, Vector3((c - 1) * 2.4, -2.0, -8.8), Vector3(-72.0, 0.0, 16.0 * side + (c - 1) * 4.0), 6)
		aim_nodes[id] = _hitbox(id, hip, _capsule(4.6, 17.0), Vector3(0.0, -7.5, 0.0))
		_hitbox(id, knee, _capsule(3.6, 15.0), Vector3(0.0, -6.5, 0.0))
		_hitbox(id, ankle, _box(Vector3(8.0, 3.6, 11.5)), Vector3(0.0, -1.2, -2.0))
		hips.append(hip)
		knees.append(knee)
		ankles.append(ankle)


func _build_torso(stats: MonsterStats) -> void:
	torso = MeshUtil.pivot("Torso", pelvis, Vector3(0.0, 2.0, -1.0))
	MeshUtil.capsule(9.0, 27.0, _hide, torso, Vector3(0.0, 11.0, 0.0))
	MeshUtil.capsule(6.5, 19.0, _belly, torso, Vector3(0.0, 9.0, -3.6))
	_hitbox(&"core", torso, _capsule(9.0, 27.0), Vector3(0.0, 11.0, 0.0), Vector3.ZERO, stats.torso_mult, DamageInfo.Hit.ARMOR)
	# The glowing heart sits behind the rib cage, not on the surface of it.
	MeshUtil.sphere(4.2, _core_mat, torso, Vector3(0.0, 15.5, -6.8), 20)
	var light := OmniLight3D.new()
	light.name = "CoreLight"
	light.light_color = Color(1.0, 0.45, 0.15)
	light.omni_range = 26.0
	light.light_energy = 1.0
	light.position = Vector3(0.0, 15.5, -7.4)
	torso.add_child(light)
	aim_nodes[&"core"] = _hitbox(&"core", torso, _sphere(4.4), Vector3(0.0, 15.5, -7.0))
	for r: int in 4:
		for s: float in [-1.0, 1.0]:
			var rib := MeshUtil.pivot("Rib%d" % r, torso, Vector3(s * (6.2 - r * 0.5), 10.5 + r * 3.0, -8.8))
			rib.set_meta(&"side", s)
			MeshUtil.box(Vector3(6.0 - r * 0.5, 1.2, 1.5), _bone, rib, Vector3(-s * (3.0 - r * 0.25), 0.0, 0.0), Vector3(0.0, 0.0, -s * 18.0))
			ribs.append(rib)
	for i: int in PLATE_IDS.size():
		var id: StringName = PLATE_IDS[i]
		var p := MeshUtil.pivot("Plate%d" % (i + 1), torso, Vector3(0.0, 3.5 + i * 5.6, 9.4))
		p.rotation.x = 0.25
		var w: float = 15.0 - i * 2.0
		MeshUtil.box(Vector3(w, 5.4, 2.2), _bone, p)
		MeshUtil.box(Vector3(w * 0.82, 3.4, 1.5), _osteoderm, p, Vector3(0.0, 0.7, -0.9), Vector3(-8.0, 0.0, 0.0))
		MeshUtil.box(Vector3(1.8, 4.6, 3.0), _bone, p, Vector3(0.0, 0.6, 1.6), Vector3(-20.0, 0.0, 0.0))
		# Height and depth are kept below the 5.6 m plate spacing so adjacent
		# hitboxes never overlap after the shared 0.25 rad pitch.
		aim_nodes[id] = _hitbox(id, p, _box(Vector3(w + 0.8, 4.8, 3.0)), Vector3(0.0, 0.0, 0.4))
		# Locked missiles climb over the body and dive onto it (ProjectileManager).
		(aim_nodes[id] as Node3D).set_meta(&"top_attack", stats.plate_missile_climb)
		plates[id] = p


func _build_head(stats: MonsterStats) -> void:
	neck = MeshUtil.pivot("Neck", torso, Vector3(0.0, 23.0, -2.5))
	neck.rotation.x = -0.55
	MeshUtil.capsule(4.8, 13.0, _hide, neck, Vector3(0.0, 4.0, 0.0))
	_hitbox(&"head", neck, _capsule(5.0, 13.0), Vector3(0.0, 4.0, 0.0))
	head = MeshUtil.pivot("Head", neck, Vector3(0.0, 9.5, 0.0))
	MeshUtil.box(Vector3(8.0, 6.5, 13.0), _hide, head, Vector3(0.0, 0.6, -4.0))
	MeshUtil.box(Vector3(8.8, 1.6, 5.0), _bone, head, Vector3(0.0, 3.6, -6.5))
	MeshUtil.box(Vector3(7.2, 1.2, 6.4), _gum, head, Vector3(0.0, -2.4, -8.4), Vector3(-6.0, 0.0, 0.0))
	for s: float in [-1.0, 1.0]:
		MeshUtil.cylinder(0.12, 1.6, 10.5, _bone, head, Vector3(3.4 * s, 4.4, 1.6), Vector3(-58.0, 0.0, -26.0 * s), 8)
		MeshUtil.cylinder(0.10, 1.1, 6.4, _bone, head, Vector3(4.4 * s, 0.8, -2.8), Vector3(-28.0, 0.0, -54.0 * s), 7)
		MeshUtil.cylinder(0.04, 0.85, 4.4, _claw, head, Vector3(3.0 * s, -2.2, -9.6), Vector3(168.0, 0.0, -6.0 * s), 7)
		MeshUtil.sphere(1.1, _eye_mat, head, Vector3(2.7 * s, 1.8, -10.0), 10)
		_hitbox(&"head", head, _sphere(1.8), Vector3(2.7 * s, 1.8, -10.0), Vector3.ZERO, stats.eye_mult, DamageInfo.Hit.WEAK)
	for t: int in 5:
		MeshUtil.cylinder(0.04, 0.45, 2.7, _claw, head, Vector3(-2.8 + t * 1.4, -2.6, -9.8), Vector3(168.0, 0.0, 0.0), 6)
	aim_nodes[&"head"] = _hitbox(&"head", head, _box(Vector3(8.6, 7.0, 13.6)), Vector3(0.0, 0.6, -4.0))
	jaw = MeshUtil.pivot("Jaw", head, Vector3(0.0, -2.4, -0.5))
	MeshUtil.box(Vector3(7.0, 2.4, 11.5), _hide, jaw, Vector3(0.0, -1.0, -5.2))
	MeshUtil.box(Vector3(6.6, 1.0, 6.2), _gum, jaw, Vector3(0.0, 0.3, -5.0), Vector3(4.0, 0.0, 0.0))
	MeshUtil.box(Vector3(6.8, 2.2, 6.4), _osteoderm, jaw, Vector3(0.0, -1.4, -5.4), Vector3(-8.0, 0.0, 0.0))
	for t: int in 5:
		MeshUtil.cylinder(0.04, 0.60, 2.9, _claw, jaw, Vector3(-2.8 + t * 1.4, 1.0, -9.6), Vector3(8.0, 0.0, 0.0), 6)
	aim_nodes[&"jaw"] = _hitbox(&"jaw", jaw, _box(Vector3(7.6, 3.2, 12.0)), Vector3(0.0, -1.0, -5.2))


func _build_arms() -> void:
	for i: int in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var id: StringName = ARM_IDS[i]
		var sh := MeshUtil.pivot("Shoulder%d" % i, torso, Vector3(10.5 * side, 18.0, -3.0))
		MeshUtil.sphere(4.6, _hide, sh)
		MeshUtil.capsule(3.4, 15.0, _hide, sh, Vector3(0.0, -6.5, 0.0))
		var el := MeshUtil.pivot("Elbow%d" % i, sh, Vector3(0.0, -13.0, 0.0))
		MeshUtil.capsule(2.9, 14.0, _hide, el, Vector3(0.0, -6.0, 0.0))
		var hand := MeshUtil.pivot("Hand%d" % i, el, Vector3(0.0, -12.5, -2.2))
		MeshUtil.sphere(3.0, _hide, hand, Vector3(0.0, -0.6, -1.0))
		MeshUtil.box(Vector3(5.2, 2.0, 5.6), _hide, hand, Vector3(0.0, -2.0, -3.4), Vector3(8.0, 0.0, 0.0))
		MeshUtil.box(Vector3(4.4, 1.0, 3.4), _osteoderm, hand, Vector3(0.0, -0.6, -3.2), Vector3(10.0, 0.0, 0.0))
		for c: int in 4:
			MeshUtil.cylinder(0.04, 0.5, 4.2, _claw, hand, Vector3((c - 1.5) * 1.5, -2.4, -5.4), Vector3(-34.0, 0.0, 20.0 * side + (c - 1.5) * 3.0), 6)
		_hitbox(id, sh, _capsule(3.8, 17.0), Vector3(0.0, -6.0, 0.0))
		aim_nodes[id] = _hitbox(id, el, _capsule(3.2, 14.0), Vector3(0.0, -6.0, 0.0))
		_hitbox(id, hand, _sphere(4.0), Vector3(0.0, -1.5, -1.0))
		limb_roots[id] = sh
		var stump := MeshUtil.sphere(4.0, _wound, torso, sh.position, 12)
		stump.visible = false
		stumps[id] = stump
		shoulders.append(sh)
		elbows.append(el)
		hands.append(hand)


func _build_tail() -> void:
	var parent: Node3D = pelvis
	var pos := Vector3(0.0, 0.5, 6.0)
	var count: int = 9 if _plan == BodyPlan.Style.SERPENTINE else 6
	for i: int in count:
		var seg := MeshUtil.pivot("Tail%d" % i, parent, pos)
		var f: float = float(i) / float(count - 1)
		var r: float = lerpf(5.6, 1.4, f)
		var length: float = lerpf(8.5, 5.5, f)
		MeshUtil.capsule(r, length + r * 2.0, _hide, seg, Vector3(0.0, 0.0, length * 0.5), Vector3(90.0, 0.0, 0.0))
		MeshUtil.box(Vector3(0.8, r * 0.9, r * 1.2), _bone, seg, Vector3(0.0, r * 0.9, length * 0.5), Vector3(-30.0, 0.0, 0.0))
		var hb: Area3D = _hitbox(&"tail", seg, _capsule(r * 1.1, length + r * 2.0), Vector3(0.0, 0.0, length * 0.5), Vector3(90.0, 0.0, 0.0))
		if i == 2:
			aim_nodes[&"tail"] = hb
		if i == SEVER_TAIL_AT:
			var stump := MeshUtil.sphere(r * 1.05, _wound, parent, pos, 12)
			stump.visible = false
			stumps[&"tail"] = stump
			limb_roots[&"tail"] = seg
		tail.append(seg)
		parent = seg
		pos = Vector3(0.0, 0.0, length)


## A coiled body's yaw at chain joint `j` (from the pelvis): a wave that runs
## down it as it moves, and a slow sway at rest.
func _wave(j: float, stride_phase: float, gait: float) -> float:
	return sin(stride_phase - j * 0.9) * 0.12 * gait + sin(_t * 0.9 - j * 0.6) * 0.04


func _quad() -> bool:
	return _plan == BodyPlan.Style.QUADRUPED




# --- animation -----------------------------------------------------------

## Impulse on a hit part so limbs recoil and the body visibly flinches (spec v2.1 4.3).
func apply_joint_kick(part_id: StringName, impulse_dir: Vector3, strength: float) -> void:
	var local_dir: Vector3 = global_basis.inverse() * impulse_dir.normalized() if impulse_dir.length_squared() > 0.001 else Vector3.BACK
	var s: float = clampf(strength, 0.0, 2.5)
	_flinch_vel += Vector3(-local_dir.z * 0.45, -local_dir.x * 0.55, local_dir.x * 0.35) * s * 6.0
	if part_id == &"left_arm":
		_limb_kick_vel[0] += s * 8.0
	elif part_id == &"right_arm":
		_limb_kick_vel[1] += s * 8.0


## gait: 0..1 walk amount; stride_phase: radians; look: world point to face
## (INF = straight ahead); stagger and collapse: 0..1 blends; limp: 0..1.
func pose(delta: float, gait: float, stride_phase: float, look: Vector3, stagger: float, collapse: float, limp: float) -> void:
	_t += delta
	_glow_clock -= delta
	if _glow_clock <= 0.0 and GameState.city != null:
		_glow_clock = 0.5
		_fire_glow()
	if delta > 0.0:
		const FK: float = 55.0
		const FC: float = 10.0
		_flinch_vel += (-FK * _flinch - FC * _flinch_vel) * delta
		_flinch = (_flinch + _flinch_vel * delta).clamp(Vector3(-0.35, -0.45, -0.25), Vector3(0.35, 0.45, 0.25))
		for k: int in 2:
			_limb_kick_vel[k] += (-FK * _limb_kick[k] - FC * _limb_kick_vel[k]) * delta
			_limb_kick[k] = clampf(_limb_kick[k] + _limb_kick_vel[k] * delta, -0.5, 0.6)
	for i: int in Act.COUNT:
		_act[i] = move_toward(_act[i], act_target[i], delta * 7.0) if delta > 0.0 else act_target[i]
	var breath: float = sin(_t * 1.3)
	var bob: float = absf(sin(stride_phase)) * gait
	# A coiled body stays on the ground: the pelvis carries all of it.
	var upright: float = 0.0 if _coiled else 1.0
	pelvis.position.y = _pelvis_y * (1.0 - collapse * 0.67 * upright) - bob * 1.2 * upright + breath * 0.15
	pelvis.rotation.x = (-collapse * 0.25 + stagger * 0.12) * upright
	pelvis.rotation.z = (limp * 0.07 * sin(stride_phase) + stagger * 0.05 * sin(_t * 5.0) + _flinch.z) * upright
	torso.rotation.x = _torso_rest + breath * 0.015 + stagger * 0.4 - collapse * _collapse_tip + _act[Act.REAR] * 0.5 - _act[Act.LUNGE] * 0.25 + _flinch.x
	torso.rotation.y = -_act[Act.TAIL] * 0.3 + _act[Act.THRASH] * 0.15 + _flinch.y
	for i: int in 2:
		var ph: float = stride_phase + PI * float(i)
		var swing: float = sin(ph) * 0.45 * gait * (1.0 - limp * 0.4)
		var lift: float = maxf(0.0, cos(ph)) * gait
		var stomp: float = _act[Act.STOMP] if i == 1 else 0.0
		var side: float = -1.0 if i == 0 else 1.0
		if _coiled:
			# The sculpted S of the body: a wave runs down it as it moves.
			var j: float = float(i * 3)
			hips[i].rotation = Vector3(0.0, _wave(j, stride_phase, gait), 0.0)
			knees[i].rotation = Vector3(0.0, _wave(j + 1.0, stride_phase, gait), 0.0)
			ankles[i].rotation = Vector3(0.0, _wave(j + 2.0, stride_phase, gait), 0.0)
		elif _plan == BodyPlan.Style.SERPENTINE:
			# Coils lie on the ground and undulate as it moves.
			hips[i].rotation = Vector3(-PI * 0.5, side * (0.55 + sin(ph) * 0.3 * gait + breath * 0.02), 0.0)
			knees[i].rotation = Vector3(0.0, 0.0, -side * (1.1 + sin(ph + 1.2) * 0.4 * gait))
			ankles[i].rotation = Vector3(0.0, 0.0, -side * 0.7)
		else:
			var a: float = 0.35 * _rest_k + swing + collapse * 1.2 + stomp * 0.75
			var b: float = -0.7 * _rest_k - lift * 0.55 - collapse * 1.9 - stomp * 0.9
			hips[i].rotation.x = a
			knees[i].rotation.x = b
			ankles[i].rotation.x = -(a + b) - pelvis.rotation.x
		# Forelegs walk opposite their hind legs; arms swing a little.
		var arm_swing: float = (sin(ph + PI) * 0.4 * gait if _quad() else -swing * 0.5) + sin(_t * 0.7 + float(i)) * 0.04
		var raise: float = _act[Act.RAISE_L + i]
		var reach: float = _act[Act.REACH_L + i]
		shoulders[i].rotation = Vector3(_shoulder_rest + arm_swing - stagger * 1.1 + collapse * 0.6 + raise * 0.4 + reach * 1.1 - _limb_kick[i],
			_act[Act.SWEEP_L + i] * 0.9, side * (0.22 * _rest_k + stagger * 0.35 + collapse * 0.3 + raise * 1.0 + _limb_kick[i] * 0.4))
		elbows[i].rotation.x = _elbow_rest - stagger * 0.5 - collapse * 0.4 + raise * 0.3 - minf(reach, 1.0) * 0.7 + _limb_kick[i] * 0.5
	for i: int in wings.size():
		var side: float = -1.0 if i == 0 else 1.0
		var beat: float = sin(_t * 4.5) * 0.55 * flap
		# Folded back as sculpted on the ground, spread out to fly.
		wings[i].rotation = Vector3(0.0, side * flap * 0.75, side * beat + stagger * 0.4 + collapse * 0.6)
	for i: int in tail.size():
		var sway: float = sin(_t * 0.9 - float(i) * 0.6) * (0.08 + 0.06 * gait)
		tail[i].rotation = Vector3((-0.12 if i == 0 else 0.07) * _rest_k + collapse * 0.04, sway + _act[Act.TAIL] * (0.28 + 0.03 * float(i)), 0.0)
	neck.rotation = Vector3(_neck_rest + stagger * 0.3 + collapse * 0.45 - _act[Act.REAR] * 0.3 + _act[Act.LUNGE] * 0.35,
		_act[Act.THRASH] * 0.6, _act[Act.THRASH] * 0.3)
	jaw.rotation.x = -(0.9 if _jaw_broken else jaw_open * 0.65)
	jaw.rotation.z = 0.25 if _jaw_broken else 0.0
	_look(delta, look)
	if not _blind:
		_eye_mat.set_shader_parameter(&"emission_energy", 1.2 + eye_flare * 10.0)
	_core_open = move_toward(_core_open, 1.0 if _core_open_target else 0.0, delta * 0.8)
	# The heart's light beats with MasterOrganic's beat() (shader TIME ~ ticks).
	var f: float = fposmod(fmod(Time.get_ticks_msec() * 0.001, 3600.0) * 0.75 + _skin_seed, 1.0)
	var heart: float = exp(-f * 11.0) + (0.6 * exp(-(f - 0.24) * 13.0) if f >= 0.24 else 0.0)
	_core_light.light_energy = _core_glow * (0.35 + 1.1 * heart)
	for rib: Node3D in ribs:
		rib.rotation.y = -float(rib.get_meta(&"side")) * _core_open * 1.3
	if skeleton:
		_sync_skeleton()


func _look(delta: float, look: Vector3) -> void:
	var fwd: Vector3 = -global_basis.z.normalized()
	var dir: Vector3 = fwd if not look.is_finite() else (look - head.global_position).normalized()
	var yaw: float = clampf(fwd.signed_angle_to(Vector3(dir.x, 0.0, dir.z), Vector3.UP), -1.0, 1.0)
	var pitch: float = clampf(asin(clampf(dir.y, -1.0, 1.0)), -0.7, 0.35)
	var want := Basis.from_euler(Vector3(pitch, atan2(-fwd.x, -fwd.z) + yaw, 0.0))
	var head_scale: Vector3 = head.global_basis.get_scale()
	var cur: Basis = head.global_basis.orthonormalized()
	var rot_basis: Basis = cur.slerp(want, clampf(delta * 2.5, 0.0, 1.0)) if delta > 0.0 else want
	head.global_basis = rot_basis * Basis.from_scale(head_scale)


## Burning city under the monster lights its underside (MasterOrganic's
## global `monster_under_glow`): fires within 90 m, nearer ones brighter.
func _fire_glow() -> void:
	var sum: float = 0.0
	var at := Vector2(global_position.x, global_position.z)
	for f: Fire in (GameState.city as City).fires():
		var d: float = at.distance_to(Vector2(f.global_position.x, f.global_position.z))
		sum += maxf(1.0 - d / 90.0, 0.0) * 0.35
	RenderingServer.global_shader_parameter_set(&"monster_under_glow",
		Vector4(FIRE_GLOW.r, FIRE_GLOW.g, FIRE_GLOW.b, minf(sum, 1.2)))


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"monster_under_glow", Vector4.ZERO)


## Glow and rib opening follow how exposed the core is (0..1, 1 = open).
func set_core_exposure(exposure: float, forced_open: bool) -> void:
	_core_mat.set_shader_parameter(&"emission_energy", lerpf(0.8, 7.0, exposure))
	_core_glow = lerpf(0.6, 5.0, exposure)
	_core_open_target = forced_open


func break_jaw() -> void:
	_jaw_broken = true


func blind() -> void:
	_blind = true
	_eye_mat.set_shader_parameter(&"emission_energy", 0.15)
	_eye_mat.set_shader_parameter(&"base_color", Color(0.2, 0.15, 0.1))


# --- parts ---------------------------------------------------------------

func set_part_enabled(id: StringName, enabled: bool) -> void:
	for a: Area3D in hitboxes.get(id, []):
		a.collision_layer = Layers.MONSTER_HITBOX if enabled else 0


## Detaches a severable part (arm or tail) into a falling rigid body under
## `container`, hides the limb and shows the stump.
func sever(id: StringName, container: Node, push: Vector3) -> RigidBody3D:
	var root: Node3D = limb_roots[id]
	var rb: RigidBody3D = detach(root, container, 45000.0, push)
	rb.set_meta(&"severed_part", id)
	if model:
		(_stump_mesh[id] as Node3D).visible = true
	else:
		MeshUtil.sphere(3.6 if id != &"tail" else 4.6, _wound, rb, Vector3.ZERO, 12)
	(stumps[id] as Node3D).visible = true
	set_part_enabled(id, false)
	return rb


## Copies every visible mesh under `root` into a new RigidBody3D (debris
## layer; one convex hull per primitive mesh, unsimplified so it is cheap
## to build mid-fight, so the compound collider hugs the shape) at the same
## place, hides `root`, and pushes it.
func detach(root: Node3D, container: Node, mass: float, push: Vector3) -> RigidBody3D:
	var xf: Transform3D = root.global_transform.orthonormalized()
	var rb := RigidBody3D.new()
	rb.name = "Severed_" + String(root.name)
	rb.collision_layer = Layers.DEBRIS
	rb.collision_mask = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.DEBRIS
	rb.mass = mass
	rb.linear_damp = 0.3
	rb.angular_damp = 0.6
	for mi: MeshInstance3D in _meshes(root):
		var copy := MeshInstance3D.new()
		copy.mesh = mi.mesh
		copy.material_override = mi.material_override
		if mi.material_override is ShaderMaterial:
			copy.set_instance_shader_parameter(&"seed", mi.get_instance_shader_parameter(&"seed"))
			copy.set_instance_shader_parameter(&"damage", 0.85)
		copy.transform = xf.affine_inverse() * mi.global_transform
		rb.add_child(copy)
		var cs := CollisionShape3D.new()
		cs.shape = mi.mesh.create_convex_shape(true, false)
		cs.transform = copy.transform
		rb.add_child(cs)
	# Model pieces (an arm, the tail end, a plate) leave in the pose they had.
	for mi: MeshInstance3D in _pieces.get(root, []):
		var copy := MeshInstance3D.new()
		var baked: ArrayMesh = _posed(mi)
		var centre: Vector3 = baked.get_meta(&"centre")
		copy.mesh = baked
		var mat := (mi.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		var torn := PackedFloat32Array()
		torn.resize(PARTS.size())
		torn.fill(0.85)
		mat.set_shader_parameter(&"part_damage", torn)
		copy.material_override = mat
		copy.set_instance_shader_parameter(&"seed", mi.get_instance_shader_parameter(&"seed"))
		copy.transform = xf.affine_inverse() * mi.global_transform * Transform3D(Basis(), centre)
		rb.add_child(copy)
		var cs := CollisionShape3D.new()
		var hull := ConvexPolygonShape3D.new()
		hull.points = baked.get_meta(&"hull")
		cs.shape = hull
		cs.transform = copy.transform
		rb.add_child(cs)
		mi.visible = false
	container.add_child(rb)
	rb.global_transform = xf
	rb.linear_velocity = push
	var tip: Vector3 = -push.cross(Vector3.UP)
	tip = tip.normalized() if tip.length_squared() > 0.01 else Vector3.RIGHT
	rb.angular_velocity = tip * 0.6 + Vector3(0.0, RunRng.stream(&"fx").randf_range(-0.3, 0.3), 0.0)
	root.visible = false
	return rb


## A skinned model piece's mesh in its current pose, centred on its box
## (meta `centre`: where that centre was in the piece's space; meta `hull`:
## about 100 of its points for the collider, as a full-mesh hull costs
## 60-90 ms). CPU skinning: the renderer's bake needs a GPU skin, which
## headless runs do not have.
func _posed(mi: MeshInstance3D) -> ArrayMesh:
	var skin: Skin = mi.skin
	var to_mi: Transform3D = mi.global_transform.affine_inverse() * skeleton.global_transform
	var mats: Array[Transform3D] = []
	for i: int in skin.get_bind_count():
		var b: int = skin.get_bind_bone(i)
		if b < 0:
			b = skeleton.find_bone(skin.get_bind_name(i))
		mats.append(to_mi * skeleton.get_bone_global_pose(b) * skin.get_bind_pose(i))
	var out := ArrayMesh.new()
	var centre: Vector3 = mi.mesh.get_aabb().get_center()
	var hull := PackedVector3Array()
	for s: int in mi.mesh.get_surface_count():
		var a: Array = mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		@warning_ignore("integer_division")
		var k: int = bones.size() / v.size()
		for i: int in v.size():
			var p := Vector3.ZERO
			var q := Vector3.ZERO
			for j: int in k:
				var t: Transform3D = mats[bones[i * k + j]]
				var wt: float = w[i * k + j]
				p += t * v[i] * wt
				q += t.basis * n[i] * wt
			v[i] = p
			n[i] = q.normalized()
		if s == 0:
			var box := AABB(v[0], Vector3.ZERO)
			for x: Vector3 in v:
				box = box.expand(x)
			centre = box.get_center()
		for i: int in v.size():
			v[i] -= centre
		for i: int in range(0, v.size(), ceili(v.size() / 100.0)):
			hull.append(v[i])
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_BONES] = null
		a[Mesh.ARRAY_WEIGHTS] = null
		var custom: int = mi.mesh.surface_get_format(s) & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, custom)
	out.set_meta(&"centre", centre)
	out.set_meta(&"hull", hull)
	return out


## The cap shown where `id` was cut off.
func stump_mesh(id: StringName) -> MeshInstance3D:
	return _stump_mesh[id] as MeshInstance3D if model else stumps[id] as MeshInstance3D


static func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for c: Node in root.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).visible:
			out.append(c as MeshInstance3D)
		if c is Node3D and (c as Node3D).visible and not c is Area3D:
			out.append_array(_meshes(c))
	return out


func _hitbox(part: StringName, parent: Node3D, shape: Shape3D, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO,
		zone_mult: float = 1.0, zone_kind: int = -1) -> Area3D:
	var a := Area3D.new()
	a.name = "Hit_%s" % part
	a.collision_layer = Layers.MONSTER_HITBOX
	a.collision_mask = 0
	a.monitoring = false
	a.position = pos
	a.rotation_degrees = rot_deg
	a.set_meta(&"part_id", part)
	a.set_meta(&"damage_target", _owner_target)
	if zone_mult != 1.0:
		a.set_meta(&"zone_mult", zone_mult)
	if zone_kind >= 0:
		a.set_meta(&"zone_kind", zone_kind)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	a.add_child(cs)
	parent.add_child(a)
	if not hitboxes.has(part):
		hitboxes[part] = []
	(hitboxes[part] as Array).append(a)
	return a


static func _capsule(r: float, h: float) -> CapsuleShape3D:
	var s := CapsuleShape3D.new()
	s.radius = r
	s.height = maxf(h, r * 2.0)
	return s


static func _sphere(r: float) -> SphereShape3D:
	var s := SphereShape3D.new()
	s.radius = r
	return s


static func _box(size: Vector3) -> BoxShape3D:
	var s := BoxShape3D.new()
	s.size = size
	return s
