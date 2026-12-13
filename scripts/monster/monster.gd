class_name Monster
extends CharacterBody3D
## The monster: procedural body, part damage model, stagger and collapse.
## Its hitboxes route hits here (take_hit); broken parts detach, bleed and
## change behaviour. MonsterAI (a child) moves it and runs the attacks.

const STATS_PATH: String = "res://data/monster/monster_stats.tres"

var stats: MonsterStats = null
var model := MonsterDamageModel.new()
var body: MonsterBody = null
var ai: MonsterAI = null
## World point the head tracks (INF = straight ahead).
var look_target: Vector3 = Vector3.INF
var gait: float = 0.0
var dead: bool = false
## Where severed parts go (defaults to the monster's parent).
var debris_parent: Node = null

var _stride_phase: float = 0.0
var _stagger_blend: float = 0.0
var _collapse_blend: float = 0.0
var _death_time: float = 0.0


func _ready() -> void:
	stats = load(STATS_PATH) as MonsterStats
	model.configure(stats, GameState.difficulty.monster_hp_mult)
	collision_layer = Layers.MONSTER_BODY
	collision_mask = Layers.WORLD
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 9.0
	cap.height = 46.0
	cs.shape = cap
	cs.position = Vector3(0.0, 23.0, 0.0)
	add_child(cs)
	body = MonsterBody.new()
	body.name = "Body"
	add_child(body)
	body.build(self, stats)
	_update_core_visual()
	ai = MonsterAI.new()
	ai.name = "AI"
	add_child(ai)
	ai.setup(self)


func _physics_process(delta: float) -> void:
	if dead:
		_death_time += delta
		_collapse_blend = move_toward(_collapse_blend, 1.0, delta * 0.6)
		body.pose(delta, 0.0, _stride_phase, Vector3.INF, 0.0, _collapse_blend, 0.0)
		body.rotation.z = move_toward(body.rotation.z, 0.5, delta * 0.15) if _death_time > 1.5 else body.rotation.z
		return
	var r: Dictionary = model.update(delta)
	if bool(r["stood_up"]):
		for id: StringName in MonsterDamageModel.LEGS:
			body.set_part_enabled(id, true)
	ai.tick(delta)
	_stagger_blend = move_toward(_stagger_blend, 1.0 if model.is_staggered() else 0.0, delta * 2.5)
	_collapse_blend = move_toward(_collapse_blend, 1.0 if model.is_collapsed() else 0.0, delta * (0.9 if model.is_collapsed() else 0.35))
	_stride_phase += gait * delta * 1.6
	body.pose(delta, gait, _stride_phase, look_target, _stagger_blend, _collapse_blend, model.limp())
	if not is_on_floor():
		velocity.y -= 30.0 * delta
	else:
		velocity.y = -1.0
	move_and_slide()


# --- damage ----------------------------------------------------------------

func take_hit(info: DamageInfo, collider: Object) -> int:
	if dead or collider == null:
		return DamageInfo.Hit.NONE
	var id: StringName = collider.get_meta(&"part_id", &"core") as StringName
	if not model.alive(id):
		return DamageInfo.Hit.NONE
	var kind: int = int(collider.get_meta(&"zone_kind", -1))
	if kind < 0:
		kind = part_hit_kind(id)
	var r: Dictionary = model.apply_hit(id, info, float(collider.get_meta(&"zone_mult", 1.0)))
	_resolve(id, r, info.direction)
	return kind


## Hit feedback kind for a part: armor plates and the protected core read
## as armor, the core as a weak point once its multiplier reaches 1.
func part_hit_kind(id: StringName) -> int:
	if id == &"core":
		return DamageInfo.Hit.WEAK if model.core_mult() >= 1.0 else DamageInfo.Hit.ARMOR
	return DamageInfo.Hit.ARMOR if (model.parts[id] as MonsterPartStats).armored else DamageInfo.Hit.FLESH


func _resolve(id: StringName, r: Dictionary, dir: Vector3) -> void:
	var dmg: float = float(r["damage"])
	if dmg > 0.0:
		Events.monster_part_damaged.emit(id, dmg, model.fraction(id))
	if bool(r["broke"]):
		_on_part_broken(id, bool(r["severed"]), dir)
	if bool(r["collapsed"]):
		Events.monster_staggered.emit(true)
		Events.camera_trauma.emit(0.5, global_position)
	elif bool(r["staggered"]):
		Events.monster_staggered.emit(false)
	if bool(r["died"]):
		_die()


func _on_part_broken(id: StringName, severed: bool, dir: Vector3) -> void:
	var at: Vector3 = (body.aim_nodes[id] as Node3D).global_position
	Events.monster_part_broken.emit(id)
	if severed:
		var root: Node3D = body.limb_roots[id]
		var cut: Vector3 = root.global_position
		var push: Vector3 = (dir * Vector3(1.0, 0.0, 1.0)).normalized() * 6.0 + Vector3.UP * 3.0 + velocity
		body.sever(id, debris_parent if debris_parent else get_parent(), push)
		var stump: Node3D = body.stumps[id]
		var out_dir := Vector3(0.0, 0.4, 1.0) if id == &"tail" else Vector3(signf(stump.position.x), 0.4, -0.2)
		VfxManager.attach(&"blood_fountain", stump, Vector3.ZERO, out_dir.normalized(), 9.0)
		VfxManager.spawn(&"gore_chunks", cut, Vector3.UP, 2.0)
		VfxManager.spawn(&"blood_spray", cut, dir * -1.0, 2.5)
		Events.monster_part_severed.emit(id, cut)
		Events.camera_trauma.emit(0.6, cut)
		GameState.hit_stop(0.08)
	elif MonsterDamageModel.PLATES.has(id):
		body.detach(body.plates[id] as Node3D, debris_parent if debris_parent else get_parent(), 12000.0,
			global_basis.z * 5.0 + Vector3.UP * 6.0 + dir * 4.0)
		body.set_part_enabled(id, false)
		VfxManager.spawn(&"sparks", at, Vector3.UP, 2.5)
		VfxManager.spawn(&"debris_dust", at, Vector3.UP, 1.5)
		_update_core_visual()
	elif id == &"jaw":
		body.break_jaw()
		VfxManager.spawn(&"blood_spray", at, Vector3.DOWN, 2.0)
	elif id == &"head":
		body.blind()
		VfxManager.spawn(&"blood_spray", at, dir * -1.0, 2.0)
	elif MonsterDamageModel.LEGS.has(id):
		body.set_part_enabled(id, false)
		VfxManager.spawn(&"blood_spray", at, Vector3.UP, 2.0)


func _update_core_visual() -> void:
	var exposure: float = inverse_lerp(stats.core_protected_mult, 1.0, minf(model.core_mult(), 1.0))
	body.set_core_exposure(exposure, model.core_forced_open)


## Phase 4: the chest splits open regardless of the plates.
func force_core_open() -> void:
	model.core_forced_open = true
	_update_core_visual()


func _die() -> void:
	dead = true
	velocity = Vector3.ZERO
	ai.stop()
	for id: StringName in model.ids:
		body.set_part_enabled(id, false)
	VfxManager.spawn(&"explosion_large", (body.aim_nodes[&"core"] as Node3D).global_position, Vector3.UP, 1.5)
	Events.camera_trauma.emit(1.0, global_position)
	Events.monster_died.emit()


# --- queries for targeting, HUD, AI ------------------------------------------

## Lockable parts in cycling order: {id, node, alive}.
func target_candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: StringName in model.ids:
		if model.has_part(id):
			out.append({"id": id, "node": body.aim_nodes[id], "alive": model.alive(id) and not dead})
	return out


func overall_health() -> float:
	return model.overall_health()


func part_health(id: StringName) -> float:
	return model.fraction(id) if model.hp.has(id) else 0.0


func part_node(id: StringName) -> Node3D:
	return body.aim_nodes.get(id, null) as Node3D


## Kills a part outright through the normal break path (debug, scenarios).
func kill_part(id: StringName) -> void:
	if not dead and model.alive(id):
		_resolve(id, model.kill(id), -global_basis.z)


# --- debug -----------------------------------------------------------------

## DebugOverlay F7: the next phase starts at the next opportunity.
func debug_next_phase() -> void:
	ai.brain.force_phase(ai.brain.phase + 1)


func debug_kill_targeted_part() -> void:
	var mech: Mech = GameState.mech as Mech
	var id: StringName = mech.target_id if mech and mech.target_id != &"" else &"head"
	kill_part(id)


## DebugOverlay --capture-setup hook: "severed" breaks an arm, the jaw and
## two plates; "collapsed" takes a leg out.
func debug_capture_setup(setup: String) -> void:
	var names: PackedStringArray = setup.split(",")
	if names.has("severed"):
		for id: StringName in [&"right_arm", &"jaw", &"plate_1", &"plate_2"]:
			kill_part(id)
	if names.has("collapsed"):
		kill_part(&"left_leg")


func debug_lines() -> PackedStringArray:
	var parts: PackedStringArray = []
	for id: StringName in model.ids:
		parts.append("%s %d%%" % [id, int(model.fraction(id) * 100.0)])
	var state: String = "DEAD" if dead else ("COLLAPSED %.1fs" % model.collapse_left if model.is_collapsed() else ("STAGGER %.1fs" % model.stagger_left if model.is_staggered() else ""))
	return PackedStringArray([
		"MONSTER health %.1f%%  poise %.0f/%.0f  core x%.2f %s" % [model.overall_health() * 100.0, model.poise, model.poise_threshold(), model.core_mult(), state],
		"  " + ", ".join(parts),
		"  " + ai.debug_line(),
	])
