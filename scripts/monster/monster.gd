class_name Monster
extends CharacterBody3D
## The monster: procedural body, part damage model, stagger and collapse.
## Its hitboxes route hits here (take_hit); broken parts detach, bleed and
## change behaviour. MonsterAI (a child) moves it and runs the attacks.

const STATS_PATH: String = "res://data/monster/monster_stats.tres"

## Set before adding to the tree for a generated monster (MonsterGenerator);
## null loads the hand-made one.
var stats: MonsterStats = null
var model := MonsterDamageModel.new()
var body: MonsterBody = null
var ai: MonsterAI = null
## World point the head tracks (INF = straight ahead).
var look_target: Vector3 = Vector3.INF
var gait: float = 0.0
## A flyer's height above the ground (MonsterAI._fly): the body and its
## hitboxes rise; the ground collider is off while it flies.
var hover: float = 0.0
var dead: bool = false
## Where severed parts go (defaults to the monster's parent).
var debris_parent: Node = null

var _stagger_blend: float = 0.0
var _collapse_blend: float = 0.0
var _death_time: float = 0.0
var _death_step: int = 0  ## wounds burst so far in the death sequence
var _fell: bool = false
var _fall_side: float = 1.0  ## +1 topples toward local +X
var _ooze_t: float = 0.0
var _pool_t: float = 0.0
var _burst: Dictionary = {}  ## part -> thirds of its flesh at whose loss it has burst
var _bled: float = 0.0  ## damage to weak points since the last spray out of one
var _rng := RandomNumberGenerator.new()
var _shape: CollisionShape3D = null
var _proxy_local: Array = []  ## HitProxy.local_capsule, measured on first use

const DEATH_LEAN: float = 1.25  ## rad the body tips over when it falls


func _ready() -> void:
	if stats == null:
		stats = load(STATS_PATH) as MonsterStats
	var k: float = stats.body_scale
	model.configure(stats, GameState.difficulty.monster_hp_mult)
	collision_layer = Layers.MONSTER_BODY
	collision_mask = Layers.WORLD | Layers.SHALLOWS
	_shape = CollisionShape3D.new()
	var cs: CollisionShape3D = _shape
	var cap := CapsuleShape3D.new()
	cap.radius = stats.body_radius
	cap.height = 46.0 * k
	cs.shape = cap
	cs.position = Vector3(0.0, 23.0 * k, 0.0)
	add_child(cs)
	VfxManager.wake(self, cs.position, Vector3(cap.radius * 2.0 + 16.0, cap.height + 10.0, cap.radius * 2.0 + 16.0))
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
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"monster.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	if dead:
		_death_time += delta
		_collapse_blend = move_toward(_collapse_blend, 1.0, delta * 0.6)
		body.pose(delta, 0.0, Vector3.INF, 0.0, _collapse_blend, 0.0)
		_death_sequence()
		return
	var r: Dictionary = model.update(delta)
	for c: int in r["adapted"] as Array[int]:
		Events.monster_adapted.emit(c, model.adaptation.level(c))
	_bleed(delta)
	if bool(r["stood_up"]):
		for id: StringName in MonsterDamageModel.LEGS:
			body.set_part_enabled(id, true)
	ai.tick(delta)
	_stagger_blend = move_toward(_stagger_blend, 1.0 if model.is_staggered() else 0.0, delta * 2.5)
	_collapse_blend = move_toward(_collapse_blend, 1.0 if model.is_collapsed() else 0.0, delta * (0.9 if model.is_collapsed() else 0.35))
	# Footfalls (shake, dust, sound) on the frame a foot touches down.
	var landed: int = body.walk(delta, get_real_velocity() if hover < 1.0 else Vector3.ZERO)
	if landed >= 0 and hover < 1.0:
		var foot: Vector3 = body.foot(landed)
		var g: float = clampf(gait, 0.3, 1.6)
		Events.monster_footstep.emit(Vector3(foot.x, 0.0, foot.z), g)
		ImpactDirector.trigger(&"footfall", &"footstep_monster", Vector3(foot.x, 0.0, foot.z), Vector3.DOWN,
			ImpactDirector.get_profile(&"footstep_monster").base_energy * g * stats.body_scale, &"ground", self)
	body.pose(delta, gait, look_target, _stagger_blend, _collapse_blend, model.limp())
	body.position.y = hover
	body.flap = clampf(hover / maxf(stats.fly_height, 1.0), 0.0, 1.0)
	if _shape.disabled != (hover > 1.0):
		_shape.disabled = hover > 1.0
	if hover > 1.0:
		velocity.y = 0.0
	elif not is_on_floor():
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
		# A broken part keeps its hitbox (it is still body): the hit goes to
		# the nearest live part like a proxy hit (spec v2.2 Q1).
		var hb: Area3D = proxy_hitbox(info.position)
		if hb == null:
			return DamageInfo.Hit.NONE
		var redirected: DamageInfo = info.copy()
		redirected.amount *= HitProxy.config().proxy_damage_mult
		info.proxy = true
		return take_hit(redirected, hb)
	var kind: int = int(collider.get_meta(&"zone_kind", -1))
	if kind < 0:
		kind = part_hit_kind(id)
	var zone: float = float(collider.get_meta(&"zone_mult", 1.0)) * (info.weak_mult if kind == DamageInfo.Hit.WEAK else 1.0)
	var r: Dictionary = model.apply_hit(id, info, zone)
	if info.source == GameState.mech and RunState.active:
		RunState.record_player_damage(info.type, float(r["damage"]))
	_hit_gore(id, kind, info, float(r["damage"]))
	_mark(collider as Node3D, info, float(r["damage"]))
	var t_kind: StringName = &"weakpoint" if kind == DamageInfo.Hit.WEAK else (&"armor" if kind == DamageInfo.Hit.ARMOR else &"flesh")
	ImpactDirector.trigger(&"hit", StringName("hit_" + String(t_kind)), info.position, info.direction, float(r["damage"]), t_kind, info.source, {"part_id": id})
	_resolve(id, r, info.direction)
	return kind


## A damage mark on the hide where the hit landed (spec v2 14): wounds
## open flesh, burns char it.
func _mark(hitbox: Node3D, info: DamageInfo, dmg: float) -> void:
	if dmg <= 0.0 or hitbox == null:
		return
	body.add_mark(hitbox, info.position, clampf(0.5 + sqrt(dmg) * 0.12, 0.5, 3.0),
			clampf(0.2 + dmg / 800.0, 0.2, 0.38), DamageMarks.kind_for(info.type, dmg, true))


## Impact gore scaled by damage (spec v2.3 8.1): a puff on flesh, a fan
## spray from heavy flesh hits and every fist, an exit spray through a weak point (back at a
## close shooter, strands when heavy; bullets add up to one), bone shards from heavy hits; and with
## every third of a part's flesh gone its wound gives way. The sprays' gouts
## are the blood that lands.
func _hit_gore(id: StringName, kind: int, info: DamageInfo, dmg: float) -> void:
	if dmg <= 0.0:
		return
	var s: float = clampf(sqrt(dmg / stats.gore_ref_damage), 0.3, 3.0)
	var heavy: bool = dmg >= stats.gore_heavy_damage
	var back: Vector3 = -info.direction if info.direction.length_squared() > 0.01 else Vector3.UP
	if info.is_melee:  # a fist splits the hide, whatever it lands on
		heavy = true
		s = maxf(s, 1.4)
		if kind == DamageInfo.Hit.ARMOR:
			kind = DamageInfo.Hit.FLESH
	if kind == DamageInfo.Hit.FLESH or kind == DamageInfo.Hit.WEAK:
		VfxManager.spawn(&"blood_puff", info.position, back, s)
	if kind == DamageInfo.Hit.WEAK:
		_bled += dmg
	if _bled >= stats.gore_ref_damage:
		_bled = 0.0
		s = maxf(s, 1.0)
		var src := info.source as Node3D
		VfxManager.spray(&"exit", info.position, -back, s * spray_scale(), null,
			src.global_position if is_instance_valid(src) else Vector3.INF)
		if heavy:
			VfxManager.spray(&"strands", info.position, back, s * spray_scale())
	elif kind == DamageInfo.Hit.FLESH and heavy:
		VfxManager.spray(&"fan", info.position, back, s * spray_scale())
		if info.is_melee:
			VfxManager.spray(&"strands", info.position, back, s * spray_scale())
	if heavy:
		VfxManager.spawn(&"bone_shards", info.position, back, s)
	var third: int = floori((1.0 - model.fraction(id)) * 3.0)
	if third > int(_burst.get(id, 0)) and kind != DamageInfo.Hit.ARMOR:
		_burst[id] = third
		_erupt(id, info.position, back)


## A wound gives way: flesh and blood burst out of it, and for a moment it pumps.
func _erupt(id: StringName, at: Vector3, out: Vector3) -> void:
	AudioManager.play_3d(&"wound_burst", at, spray_scale())
	VfxManager.spray(&"fan", at, out, 1.5 * spray_scale())
	VfxManager.spray(&"chunk_shower", at, out, spray_scale())
	VfxManager.spray(&"arterial", at, (out + Vector3.UP * 0.5).normalized(), 0.7 * spray_scale(), body.aim_nodes[id] as Node3D, Vector3.INF, 2.5)


## Sprays grow with the monster (spec v2.3 8.2): 1 at 40 m tall.
func spray_scale() -> float:
	return clampf(stats.height / 40.0, 0.75, 2.2) if stats else 1.0


## Hit feedback kind for a part: armor plates and the protected core read
## as armor, the core as a weak point once its multiplier reaches 1.
func part_hit_kind(id: StringName) -> int:
	if id == &"core":
		return DamageInfo.Hit.WEAK if model.core_mult() >= 1.0 else DamageInfo.Hit.ARMOR
	return DamageInfo.Hit.ARMOR if (model.parts[id] as MonsterPartStats).armored else DamageInfo.Hit.FLESH


func _resolve(id: StringName, r: Dictionary, dir: Vector3) -> void:
	var dmg: float = float(r["damage"])
	body.set_wound(id, 1.0 - model.fraction(id))
	if dmg > 0.0:
		Events.monster_part_damaged.emit(id, dmg, model.fraction(id))
	if bool(r["broke"]):
		_on_part_broken(id, bool(r["severed"]), dir)
	if bool(r["collapsed"]):
		Events.monster_staggered.emit(true)
		Events.condition_event.emit(&"COLLAPSED", GameInfo.monster_name())
		Events.camera_trauma.emit(0.5, global_position)
	elif bool(r["staggered"]):
		Events.monster_staggered.emit(false)
		Events.condition_event.emit(&"STAGGERED", GameInfo.monster_name())
	if bool(r["died"]):
		_die()


func _on_part_broken(id: StringName, severed: bool, dir: Vector3) -> void:
	var at: Vector3 = (body.aim_nodes[id] as Node3D).global_position
	var part_label: String = stats.part_name(id) if stats else String(id).to_upper()
	Events.monster_part_broken.emit(id)
	if severed:
		var root: Node3D = body.limb_roots[id]
		var cut: Vector3 = root.global_position
		var push: Vector3 = (dir * Vector3(1.0, 0.0, 1.0)).normalized() * 6.0 + Vector3.UP * 3.0 + velocity
		_sever_gore(id, body.sever(id, debris_parent if debris_parent else get_parent(), push), -1.0)
		VfxManager.spray(&"curtain", cut, (Vector3.UP - dir).normalized(), spray_scale())
		VfxManager.spray(&"chunk_shower", cut, Vector3.UP, spray_scale())
		if stats.size_class == &"large":  # a big severing rains down on the street
			VfxManager.spray(&"blood_storm", Vector3(cut.x, global_position.y, cut.z), Vector3.DOWN, spray_scale() * 0.6, null, Vector3.INF, 4.0)
		VfxManager.blood_pool(Vector3(cut.x, global_position.y + 0.1, cut.z), stats.sever_pool_size, stats.pool_grow_time)
		Events.monster_part_severed.emit(id, cut)
		Events.condition_event.emit(&"PART_SEVERED", part_label)
		Events.camera_trauma.emit(0.6, cut)
	elif MonsterDamageModel.PLATES.has(id):
		body.detach(body.plates[id] as Node3D, debris_parent if debris_parent else get_parent(), 12000.0,
			global_basis.z * 5.0 + Vector3.UP * 6.0 + dir * 4.0)
		body.set_part_enabled(id, false)
		VfxManager.spawn(&"sparks", at, Vector3.UP, 2.5)
		VfxManager.spawn(&"debris_dust", at, Vector3.UP, 1.5)
		_update_core_visual()
		Events.condition_event.emit(&"PLATE_LOST", part_label)
		if model.core_exposed():
			Events.condition_event.emit(&"CORE_EXPOSED", GameInfo.monster_name())
	elif id == &"jaw":
		body.break_jaw()
		VfxManager.spray(&"fan", at, Vector3.DOWN, 2.0 * spray_scale())
		Events.condition_event.emit(&"ARMOR_BREACH", part_label)
	elif id == &"head":
		body.blind()
		VfxManager.spray(&"fan", at, dir * -1.0, 2.0 * spray_scale())
		VfxManager.spray(&"mist", at, dir * -1.0, 2.0 * spray_scale())
		Events.condition_event.emit(&"ARMOR_BREACH", part_label)
	elif MonsterDamageModel.LEGS.has(id):
		body.set_part_enabled(id, false)
		VfxManager.spray(&"fan", at, Vector3.UP, 2.0 * spray_scale())
		Events.condition_event.emit(&"LEG_DISABLED", part_label)


## Arterial jets pulsing from the stump and from the cut end of the falling
## part; `stump_time` < 0: the profile's duration.
func _sever_gore(id: StringName, limb: RigidBody3D, stump_time: float) -> void:
	var stump: Node3D = body.stumps[id]
	var out_dir := Vector3(0.0, 0.4, 1.0) if id == &"tail" else Vector3(signf(stump.position.x), 0.4, -0.2)
	var t: float = stump_time if stump_time > 0.0 else SprayProfile.get_profile(&"arterial").duration
	VfxManager.spray(&"arterial", stump.global_position, stump.global_basis * out_dir.normalized(), spray_scale(), stump, Vector3.INF, t)
	VfxManager.spray(&"arterial", limb.global_position, limb.global_basis * (Vector3.FORWARD if id == &"tail" else Vector3.UP),
		spray_scale() * 0.6, limb, Vector3.INF, t * 0.45)


## Open wounds ooze while their part is under `ooze_below`, and pools
## spread under the monster while anything oozes.
func _bleed(delta: float) -> void:
	_ooze_t -= delta
	_pool_t -= delta
	if _ooze_t > 0.0:
		return
	_ooze_t = stats.ooze_interval
	var oozing: int = 0
	for id: StringName in body.skin_meshes:
		if (body.skin_meshes[id] as Array).is_empty() or not model.alive(id) or model.fraction(id) >= stats.ooze_below:
			continue
		oozing += 1
		# From the skin over one of the part's hitboxes.
		var boxes: Array = body.hitboxes[id]
		var cs := (boxes[_rng.randi() % boxes.size()] as Node).get_child(0) as CollisionShape3D
		var r: float = (cs.shape as CapsuleShape3D).radius if cs.shape is CapsuleShape3D else 2.0
		var dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.3, 0.6), _rng.randf_range(-1.0, 1.0)).normalized()
		VfxManager.spawn(&"wound_ooze", cs.global_transform * (dir * r), Vector3.DOWN, 1.0 + (stats.ooze_below - model.fraction(id)) * 2.0)
	if oozing > 0 and _pool_t <= 0.0:
		_pool_t = stats.pool_interval
		var at: Vector3 = global_position + Vector3(_rng.randf_range(-6.0, 6.0), 0.1, _rng.randf_range(-6.0, 6.0))
		VfxManager.blood_pool(at, stats.pool_size * (0.7 + 0.15 * oozing), stats.pool_grow_time)


func _update_core_visual() -> void:
	var exposure: float = inverse_lerp(stats.core_protected_mult, 1.0, minf(model.core_mult(), 1.0))
	body.set_core_exposure(exposure, model.core_forced_open)


## Final phase: the chest splits open regardless of the plates.
func force_core_open() -> void:
	model.core_forced_open = true
	_update_core_visual()


func _die() -> void:
	dead = true
	velocity = Vector3.ZERO
	ai.stop()
	for id: StringName in model.ids:
		body.set_part_enabled(id, false)
	var core: Node3D = body.aim_nodes[&"core"] as Node3D
	VfxManager.spawn(&"explosion_large", core.global_position, Vector3.UP, 1.5)
	VfxManager.spray(&"mist", core.global_position, Vector3.UP, 2.0 * spray_scale())
	VfxManager.spray(&"curtain", core.global_position, Vector3.UP, 1.5 * spray_scale())
	VfxManager.spray(&"arterial", core.global_position, core.global_basis * Vector3(0.0, 0.3, -1.0).normalized(), 1.3 * spray_scale(),
		core, Vector3.INF, stats.death_fall_start + stats.death_fall_time + 3.0)
	if stats.size_class == &"large":  # spec 8.1: a Large death rains blood over the streets
		VfxManager.spray(&"blood_storm", global_position, Vector3.DOWN, spray_scale())
	_fall_side = _fall_side_toward_city()
	create_tween().tween_property(body, ^"life", 0.0, 5.0)
	Events.camera_trauma.emit(1.0, global_position)
	Events.monster_died.emit()


## Death: wounds burst open one by one (an arm tears off on the way), then
## the body topples sideways onto the city.
func _death_sequence() -> void:
	while _death_step < stats.death_bursts and _death_time >= 0.4 + _death_step * stats.death_burst_interval:
		_burst_wound(_death_step)
		_death_step += 1
	var f: float = clampf((_death_time - stats.death_fall_start) / stats.death_fall_time, 0.0, 1.0)
	body.rotation.z = -_fall_side * DEATH_LEAN * f * f
	if f >= 1.0 and not _fell:
		_fell = true
		_land()


func _burst_wound(step: int) -> void:
	var ids: Array[StringName] = []
	for id: StringName in body.skin_meshes:
		if not (body.skin_meshes[id] as Array).is_empty() and body.aim_nodes.has(id) and not model.severed.get(id, false):
			ids.append(id)
	if ids.is_empty():
		return
	var id: StringName = ids[(step * 5) % ids.size()]
	var at: Vector3 = (body.aim_nodes[id] as Node3D).global_position
	body.set_wound(id, 1.0)
	AudioManager.play_3d(&"wound_burst", at, spray_scale())
	VfxManager.spray(&"curtain", at, Vector3.UP, spray_scale())
	VfxManager.spray(&"chunk_shower", at, Vector3.UP, 1.25 * spray_scale())
	Events.camera_trauma.emit(0.35, at)
	if step == 2:
		_tear_limb()


## One limb still attached rips off (visual only: the fight is over).
func _tear_limb() -> void:
	for id: StringName in [&"left_arm", &"right_arm", &"tail"]:
		if model.severed.get(id, false):
			continue
		var root: Node3D = body.limb_roots[id]
		var cut: Vector3 = root.global_position
		model.severed[id] = true
		_sever_gore(id, body.sever(id, debris_parent if debris_parent else get_parent(), global_basis.x * _fall_side * 5.0 + Vector3.UP * 4.0), 5.0)
		VfxManager.spray(&"chunk_shower", cut, Vector3.UP, 1.25 * spray_scale())
		return


## Topple toward the side with more standing buildings near the fall line.
func _fall_side_toward_city() -> float:
	if not is_instance_valid(GameState.city):
		return 1.0
	var city: City = GameState.city as City
	var count: Array[int] = [0, 0]
	for b: Building in city.buildings:
		if b.destroyed:
			continue
		for k: int in 2:
			if b.global_position.distance_to(global_position + global_basis.x * (-30.0 if k == 0 else 30.0) * stats.body_scale) < 35.0 * stats.body_scale:
				count[k] += 1
	return 1.0 if count[1] >= count[0] else -1.0


## The body hits the ground: crush damage to buildings and props along the
## fall line, dust, and a large pool.
func _land() -> void:
	var side: Vector3 = global_basis.x * _fall_side * stats.body_scale
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for k: int in 4:
		var p: Vector3 = global_position + side * (10.0 + k * 10.0) + Vector3.UP * 6.0
		var info := DamageInfo.make(stats.death_crush_damage, DamageInfo.Type.KINETIC, p, Vector3.DOWN, self)
		info.radius = stats.death_crush_radius
		Combat.explode(space, p, stats.death_crush_radius, info, Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS, false)
		VfxManager.spawn(&"dust_cloud", Vector3(p.x, global_position.y + 1.0, p.z), Vector3.UP, 2.5)
	VfxManager.blood_pool(global_position + side * 22.0 + Vector3.UP * 0.1, stats.death_pool_size, 8.0)
	Events.camera_trauma.emit(1.0, global_position + side * 25.0)
	Events.monster_landed.emit(global_position + side * 25.0)


# --- queries for targeting, HUD, AI ------------------------------------------

## The hit proxy (HitProxy): [end, end, radius, min angular size] in world space.
func proxy_capsule() -> Array:
	if _proxy_local.is_empty():
		var areas: Array = []
		for id: StringName in body.hitboxes:
			areas.append_array(body.hitboxes[id] as Array)
		_proxy_local = HitProxy.local_capsule(self, areas)
		var up := Vector3(0.0, hover, 0.0)
		_proxy_local[0] = (_proxy_local[0] as Vector3) - up
		_proxy_local[1] = (_proxy_local[1] as Vector3) - up
	var lift := Vector3(0.0, hover, 0.0)
	var cfg: HitProxyConfig = HitProxy.config()
	return [global_transform * ((_proxy_local[0] as Vector3) + lift), global_transform * ((_proxy_local[1] as Vector3) + lift),
		float(_proxy_local[2]), cfg.min_angular_deg_large if stats.size_class == &"large" else cfg.min_angular_deg_standard]


## The live, enabled, non-weak hitbox nearest `at`: where a proxy hit lands.
func proxy_hitbox(at: Vector3) -> Area3D:
	var best: Area3D = null
	var best_d: float = INF
	for id: StringName in body.hitboxes:
		if not model.alive(id) or part_hit_kind(id) == DamageInfo.Hit.WEAK:
			continue
		for a: Area3D in body.hitboxes[id]:
			if a.collision_layer == 0 or int(a.get_meta(&"zone_kind", -1)) == DamageInfo.Hit.WEAK:
				continue
			var d: float = a.global_position.distance_squared_to(at)
			if d < best_d:
				best_d = d
				best = a
	return best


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


## Kills a part outright through the normal break path (the grapple rip,
## debug, scenarios). `dir` is where the blow came from (severed parts fly
## along it).
func kill_part(id: StringName, dir: Vector3 = Vector3.ZERO) -> void:
	if not dead and model.alive(id):
		_resolve(id, model.kill(id), dir if dir.length_squared() > 0.0 else -global_basis.z)


## The pile bunker finisher: the core bursts toward `from` and the monster
## dies (final phase only). Returns true if it died.
func finish(from: Vector3) -> bool:
	var core: Node3D = body.aim_nodes[&"core"] as Node3D
	var toward: Vector3 = (from - core.global_position).normalized()
	VfxManager.spray(&"exit", core.global_position, toward, 2.0 * spray_scale(), null, from)
	VfxManager.spray(&"curtain", core.global_position, (toward + Vector3.UP).normalized(), 1.5 * spray_scale())
	VfxManager.spray(&"mist", core.global_position, toward, 2.5 * spray_scale())
	kill_part(&"core", -toward)
	return dead


# --- debug -----------------------------------------------------------------

## DebugOverlay F7: the next phase starts at the next opportunity.
func debug_next_phase() -> void:
	ai.brain.force_phase(ai.brain.phase + 1)


func debug_kill_targeted_part() -> void:
	var mech: Mech = GameState.mech as Mech
	var id: StringName = mech.target_id if mech and mech.target_id != &"" else &"head"
	kill_part(id)


## DebugOverlay --capture-setup hook: "severed" breaks an arm, the jaw and
## two plates; "collapsed" takes a leg out; "marks": wounds and burns on
## every part's hitboxes; "still" freezes it in view of the cockpit;
## "flying" holds a flyer at its hover height.
func debug_capture_setup(setup: String) -> void:
	var names: PackedStringArray = setup.split(",")
	if names.has("marks"):
		var r: RandomNumberGenerator = RunRng.stream(&"fx")
		for id: StringName in body.hitboxes:
			for a: Area3D in body.hitboxes[id]:
				var shape: Shape3D = (a.get_child(0) as CollisionShape3D).shape
				var reach: float = shape.get(&"radius") if shape.get(&"radius") != null else 3.0
				for i: int in 6:
					var at: Vector3 = a.global_position + Vector3(r.randf_range(-1, 1), r.randf_range(-1, 1), r.randf_range(-1, 1)).normalized() * reach
					_mark(a, DamageInfo.make(0.0, [0, 0, 5][i % 3], at, Vector3.ZERO, null), r.randf_range(40.0, 300.0))
	if names.has("severed"):
		for id: StringName in [&"right_arm", &"jaw", &"plate_1", &"plate_2"]:
			kill_part(id)
	if names.has("collapsed"):
		kill_part(&"left_leg")
	if names.has("flying"):
		hover = stats.fly_height
	if names.has("still"):  # frozen ahead of the cockpit, three-quarter view, once the skipped intro has placed it
		ai.frozen = true
		await get_tree().create_timer(0.2).timeout
		global_position = GameState.mech.global_position + Vector3(20.0, 0.0, -130.0) * maxf(stats.body_scale, 0.4)
		rotation.y = PI + 0.7
	if names.has("away"):  # out of the way of a city shot
		ai.frozen = true
		global_position += Vector3(0.0, 0.0, -500.0)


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


## Thermal vision on the mech (spec v2 9.3): see MonsterBody.set_thermal.
func set_thermal(on: bool) -> void:
	body.set_thermal(on)
