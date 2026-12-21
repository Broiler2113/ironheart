class_name MonsterBody
extends Node3D
## Monster rig: pelvis, two legs, a torso with four back plates over a
## glowing chest core, neck, head with eyes and a hinged jaw, two arms and a
## tail. Each plan wears its KaijuModel (MODELS), a sourced sculpt skinned to
## bones that carry the pivots' names: the pivots are laid out at its joints,
## every frame each bone follows its pivot, and hitboxes are capsules along
## its bones. The whole rig scales by MonsterStats.body_scale. Part hitboxes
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
var _osteoderm: ShaderMaterial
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
var _pelvis_y: float = 0.0
## How far the torso tips when the monster collapses (rad).
var _collapse_tip: float = 0.35
var _flinch: Vector3 = Vector3.ZERO
var _flinch_vel: Vector3 = Vector3.ZERO
var _limb_kick: Array[float] = [0.0, 0.0]
var _limb_kick_vel: Array[float] = [0.0, 0.0]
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
			_collapse_tip = 1.0
	var hue: float = stats.skin_hue
	# Sickly, washed-out hues: diseased skin, not a painted suit.
	_hide = _organic(_pick_hide(_plan, hue), Color.from_hsv(hue, 0.15, 0.4) if hue > 0.0 else Color.TRANSPARENT)
	_belly = _organic(&"hide_membrane" if _plan == BodyPlan.Style.FLYER else &"belly",
		Color.from_hsv(fposmod(hue + 0.08, 1.0), 0.14, 0.48) if hue > 0.0 else Color.TRANSPARENT)
	_variants(stats, [_hide, _belly])
	_bone = _organic(&"bone")
	_osteoderm = _organic(&"plate")
	_wound = _organic(&"wound")
	_core_mat = _organic(&"core")
	_eye_mat = _organic(&"eye")
	model = load(MODELS[_plan]) as KaijuModel
	_build_model(stats)
	_size_parts(stats.part_scale)
	Settings.changed.connect(_apply_gore)
	_apply_gore()
	_core_light = torso.get_node("CoreLight") as OmniLight3D
	pose(0.0, 0.0, 0.0, Vector3.INF, 0.0, 0.0, 0.0)


## The plan's sculpted body: pivots at its joints (rest rotation zero, so
## every pivot frame lines up with the model's), hitboxes along its bones,
## a material per mesh by KaijuModel.materials.
func _build_model(stats: MonsterStats) -> void:
	_coiled = _plan == BodyPlan.Style.SERPENTINE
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

	for m: ShaderMaterial in [_hide, _belly, _bone, _osteoderm, _wound, _core_mat, _eye_mat]:
		m.set_shader_parameter(&"skinned", true)
	_eye_mat.set_shader_parameter(&"pupils", [Vector4(sk[&"eye_l"].x, sk[&"eye_l"].y, sk[&"eye_l"].z, model.height * 0.008),
		Vector4(sk[&"eye_r"].x, sk[&"eye_r"].y, sk[&"eye_r"].z, model.height * 0.008)])
	_eye_mat.set_shader_parameter(&"has_pupils", true)
	var piece_root: Dictionary = {&"LeftArm": shoulders[0], &"RightArm": shoulders[1], &"TailEnd": tail[SEVER_TAIL_AT],
		&"Plate1": plates[&"plate_1"], &"Plate2": plates[&"plate_2"], &"Plate3": plates[&"plate_3"], &"Plate4": plates[&"plate_4"]}
	var stump_of: Dictionary = {&"Stump_LeftArm": &"left_arm", &"Stump_RightArm": &"right_arm", &"Stump_TailEnd": &"tail"}
	# The severed piece's own cut face goes with it, hidden until then.
	for k: StringName in [&"LeftArm", &"RightArm", &"TailEnd"]:
		piece_root[StringName("Cap_" + k)] = piece_root[k]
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
		mi.layers = Layers.RENDER_CREATURES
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
		if String(nm).begins_with("Cap_") or stump_of.has(nm):
			mi.visible = false
			mi.set_instance_shader_parameter(&"cap", _cut_disc(mi.mesh))
	for id: StringName in PARTS:
		if not String(id).begins_with("plate"):
			skin_meshes[id] = [body_mesh]
	var skin_of := func(root: Node3D) -> Array:
		return (_pieces.get(root, []) as Array).filter(func(mi: MeshInstance3D) -> bool: return mi.material_override in _skin_mats)
	for i: int in 2:
		(skin_meshes[ARM_IDS[i]] as Array).append_array(skin_of.call(shoulders[i]))
	(skin_meshes[&"tail"] as Array).append_array(skin_of.call(tail[SEVER_TAIL_AT]))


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


## A damage mark where a hit lands, in the space of the hitbox's joint, on
## every skin mesh of that joint.
func add_mark(hitbox: Node3D, world: Vector3, radius: float, depth: float, kind: int) -> void:
	var joint: Node3D = hitbox.get_parent() as Node3D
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


## Marks on a part, over all its joints.
func mark_count(id: StringName) -> int:
	return int(_part_marks.get(id, 0))


## Opens the wound shader on a part (0 = intact, 1 = torn open).
func set_wound(id: StringName, amount: float) -> void:
	var i: int = PARTS.find(id)
	if i >= 0:
		_part_damage[i] = clampf(amount, 0.0, 1.0)
		for mat: ShaderMaterial in _skin_mats:
			mat.set_shader_parameter(&"part_damage", _part_damage)


func wound(id: StringName) -> float:
	var i: int = PARTS.find(id)
	return _part_damage[i] if i >= 0 else 0.0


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
	for m: ShaderMaterial in _skin_mats + [_hide, _belly, _wound, _core_mat]:
		m.set_shader_parameter(&"gore", g)
	_wound.set_shader_parameter(&"base_color", Color(0.45, 0.05, 0.05) if g > 0.0 else Color(0.1, 0.095, 0.09))
	_wound.set_shader_parameter(&"emission_energy", 0.4 if g > 0.0 else 0.0)
	_wound.set_shader_parameter(&"has_skin_tex", g > 0.0)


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
	torso.rotation.x = breath * 0.015 + stagger * 0.4 - collapse * _collapse_tip + _act[Act.REAR] * 0.5 - _act[Act.LUNGE] * 0.25 + _flinch.x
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
		else:
			var a: float = swing + collapse * 1.2 + stomp * 0.75
			var b: float = -lift * 0.55 - collapse * 1.9 - stomp * 0.9
			hips[i].rotation.x = a
			knees[i].rotation.x = b
			ankles[i].rotation.x = -(a + b) - pelvis.rotation.x
		# Forelegs walk opposite their hind legs; arms swing a little.
		var arm_swing: float = (sin(ph + PI) * 0.4 * gait if _quad() else -swing * 0.5) + sin(_t * 0.7 + float(i)) * 0.04
		var raise: float = _act[Act.RAISE_L + i]
		var reach: float = _act[Act.REACH_L + i]
		shoulders[i].rotation = Vector3(arm_swing - stagger * 1.1 + collapse * 0.6 + raise * 0.4 + reach * 1.1 - _limb_kick[i],
			_act[Act.SWEEP_L + i] * 0.9, side * (stagger * 0.35 + collapse * 0.3 + raise * 1.0 + _limb_kick[i] * 0.4))
		elbows[i].rotation.x = -stagger * 0.5 - collapse * 0.4 + raise * 0.3 - minf(reach, 1.0) * 0.7 + _limb_kick[i] * 0.5
	for i: int in wings.size():
		var side: float = -1.0 if i == 0 else 1.0
		var beat: float = sin(_t * 4.5) * 0.55 * flap
		# Folded back as sculpted on the ground, spread out to fly.
		wings[i].rotation = Vector3(0.0, side * flap * 0.75, side * beat + stagger * 0.4 + collapse * 0.6)
	for i: int in tail.size():
		var sway: float = sin(_t * 0.9 - float(i) * 0.6) * (0.08 + 0.06 * gait)
		tail[i].rotation = Vector3(collapse * 0.04, sway + _act[Act.TAIL] * (0.28 + 0.03 * float(i)), 0.0)
	neck.rotation = Vector3(stagger * 0.3 + collapse * 0.45 - _act[Act.REAR] * 0.3 + _act[Act.LUNGE] * 0.35,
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
	(_stump_mesh[id] as Node3D).visible = true
	(stumps[id] as Node3D).visible = true
	set_part_enabled(id, false)
	return rb


## Copies the model pieces that go with `root` into a new RigidBody3D
## (debris layer; a hull of each piece) at the same place, hides them and
## `root`, and pushes it.
func detach(root: Node3D, container: Node, mass: float, push: Vector3) -> RigidBody3D:
	var xf: Transform3D = root.global_transform.orthonormalized()
	var rb := RigidBody3D.new()
	rb.name = "Severed_" + String(root.name)
	rb.collision_layer = Layers.DEBRIS
	rb.collision_mask = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.DEBRIS
	rb.mass = mass
	rb.linear_damp = 0.3
	rb.angular_damp = 0.6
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
		copy.layers = mi.layers
		copy.set_instance_shader_parameter(&"seed", mi.get_instance_shader_parameter(&"seed"))
		if mi.get_instance_shader_parameter(&"cap") is Vector4:
			copy.set_instance_shader_parameter(&"cap", mi.get_instance_shader_parameter(&"cap"))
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


## A cut face's centre and radius in bind space (the bind position rides in
## UV and UV2.x) for MasterOrganic's cross-section rings. Radius: the 80th
## percentile of the vertices' distances, as cuts are rarely round.
static func _cut_disc(mesh: Mesh) -> Vector4:
	var a: Array = mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var c := Vector3.ZERO
	for i: int in uv.size():
		c += Vector3(uv[i].x, uv[i].y, uv2[i].x)
	c /= maxf(uv.size(), 1.0)
	var d: Array[float] = []
	for i: int in uv.size():
		d.append(c.distance_to(Vector3(uv[i].x, uv[i].y, uv2[i].x)))
	d.sort()
	return Vector4(c.x, c.y, c.z, d[int(d.size() * 0.8)] if not d.is_empty() else 0.0)


## The cap shown where `id` was cut off.
func stump_mesh(id: StringName) -> MeshInstance3D:
	return _stump_mesh[id] as MeshInstance3D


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
