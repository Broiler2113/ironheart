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
var blood: BloodModel = null
var _burst: Dictionary = {}  ## part -> thirds of its flesh at whose loss it has burst
var _bled: float = 0.0  ## damage to weak points since the last spray out of one
var _looks: Dictionary = {}  ## kind of cell -> [[what DebrisPool calls such a shred, its size], ...]
var _torn: Array[Array] = []  ## what blasts have torn off and still has to fly (`_fling`)
var _told: Dictionary = {}  ## banners about its stripped surface that were shown
var _clock: float = 0.0
var _rng := RandomNumberGenerator.new()
var _shape: CollisionShape3D = null
var contact: Contact = null  ## what its limbs run into
var _proxy_local: Array = []  ## HitProxy.local_capsule, measured on first use

const DEATH_LEAN: float = 1.25  ## rad the body tips over when it falls
const TORN_PATH: String = "res://assets/models/monsters/torn.glb"
const TORN_FLESH: PackedStringArray = ["flesh_0", "flesh_1", "flesh_2", "flesh_4"]  ## its shapes (tools/derive_gibs.py)
const TORN_HORN: PackedStringArray = ["bone_0", "bone_3"]
const TORN_BLOOD: float = 0.03  ## m3 of blood that flies with the shreds per m2 torn off
const TORN_PARCELS: int = 5  ## and with how many of a blast's it does
const FLASH: float = 0.16  ## s: what a blast tears open bursts out once its flash is gone
const BUSY_AIR: int = 240  ## parcels in the air past which wounds hold theirs back for the next burst
const WOUND_PER_AREA: Array[float] = [0.008, 0.06]  ## how much of a wound a m2 of lost hide is, of lost flesh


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
	blood = BloodModel.new(stats)
	_update_core_visual()
	if is_instance_valid(GameState.city) and (GameState.city as City).debris:
		_make_looks((GameState.city as City).debris)  # while loading, not in the first blast
	contact = Contact.new(self, stats.height * 1.3)
	for part: StringName in body.hitboxes:
		for area: Area3D in body.hitboxes[part]:
			contact.add_shapes(area)
	ai = MonsterAI.new()
	ai.name = "AI"
	add_child(ai)
	ai.setup(self)


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"monster.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	_clock += delta
	_bleed(delta)
	_shed(delta)
	if dead:
		_death_time += delta
		_collapse_blend = move_toward(_collapse_blend, 1.0, delta * 0.6)
		body.pose(delta, 0.0, Vector3.INF, 0.0, _collapse_blend, 0.0)
		_death_sequence()
		contact.touch(delta, Vector3.ZERO)
		return
	var r: Dictionary = model.update(delta)
	for c: int in r["adapted"] as Array[int]:
		Events.monster_adapted.emit(c, model.adaptation.level(c))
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
	contact.touch(delta, velocity)
	move_and_slide()


# --- damage ----------------------------------------------------------------

func take_hit(info: DamageInfo, collider: Object) -> int:
	if collider == null:
		return DamageInfo.Hit.NONE
	if not info.splash:
		info.position = body.skin_at(collider as Node3D, info.position, info.direction)
	if dead:  # meat: it still tears
		_strip(collider as Node3D, info)
		_mark(collider as Node3D, info, info.amount)
		return DamageInfo.Hit.FLESH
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
	_strip(collider as Node3D, info)
	var bare: int = body.shell.bare(body.to_rest(collider as Node3D, info.position))
	if bare > 0:  # its armor went with its hide (spec v2.9 6.4)
		var cfg: BlastChunkingConfig = body.shell.cfg
		info = info.copy()
		info.pierce = 1.0 - (1.0 - clampf(info.pierce, 0.0, 1.0)) * (cfg.skinless_armor if bare == 1 else cfg.fleshless_armor)
		info.amount *= cfg.bare_damage
		if kind == DamageInfo.Hit.ARMOR and id != &"core":
			kind = DamageInfo.Hit.FLESH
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


## What goes off on it, or hits as hard as a blast, strips its surface there
## (spec v2.9 6.3; worked out in `_shed`).
func _strip(hitbox: Node3D, info: DamageInfo) -> void:
	var cfg: BlastChunkingConfig = body.shell.cfg
	var blown: bool = info.type == DamageInfo.Type.EXPLOSIVE and info.radius > 0.0
	if not blown and info.amount < cfg.chip_min_energy:
		return
	var tier: int = 0
	for from: float in cfg.tier_damage:
		tier += int(blown and info.amount >= from)
	body.shell.waiting.append({"at": body.to_rest(hitbox, info.position), "damage": info.amount, "tier": tier,
		"radius": (info.radius if blown else clampf(info.radius, 2.0, 5.0)) / stats.body_scale,
		"most": cfg.tier_cells[tier] if blown or info.is_melee else cfg.chip_cells})


## It charges through a building: what breaks there at `at` scrapes hide off it.
func graze(at: Vector3) -> void:
	var hitbox: Area3D = proxy_hitbox(at)
	if hitbox:
		var info := DamageInfo.make(body.shell.cfg.chip_min_energy, DamageInfo.Type.KINETIC, at, -velocity.normalized(), self)
		info.radius = 5.0
		_strip(hitbox, info)


## The blasts that wait, one after another within their share of the frame:
## what they tear off flies, what they lay bare bleeds.
func _shed(delta: float) -> void:
	var shell: ShellDamage = body.shell
	while not (_torn.is_empty() and shell.waiting.is_empty()) and WorkScheduler.allow(&"shell"):
		var t0: int = Time.get_ticks_usec()
		if _torn.is_empty():
			var w: Dictionary = shell.waiting.pop_front()
			_tear_off(shell.blast(w["at"] as Vector3, float(w["radius"]), float(w["damage"]), int(w["most"]), _clock), int(w["tier"]))
		else:
			_fling(_torn.pop_back() as Array)
		WorkScheduler.charge(&"shell", Time.get_ticks_usec() - t0)
	shell.tick(delta)


func _tear_off(pieces: Array[ShellDamage.Piece], tier: int) -> void:
	if pieces.is_empty():
		return
	var shell: ShellDamage = body.shell
	var mid := Vector3.ZERO
	var out := Vector3.ZERO
	var cells: int = 0
	for p: ShellDamage.Piece in pieces:
		cells += p.cells.size()
	# A blast does not lift plates off, it tears what was there to shreds.
	var each: float = minf(shell.cfg.shreds_per_cell, float(shell.cfg.shreds_most) / cells) * VfxManager.gore_scale()
	var rest: float = 0.0
	var wet: int = TORN_PARCELS
	for p: ShellDamage.Piece in pieces:
		var joint: Node3D = body.cell_joint(p.cells[0])
		mid += body.from_rest(joint, p.at) / pieces.size()
		out += (joint.global_basis * p.out).normalized()
		rest += p.cells.size() * each
		_torn.append([p, tier, int(rest), clampi(int(rest), 0, wet)])
		wet -= int(rest)
		rest = fmod(rest, 1.0)
	if cells >= 6:
		_spray(&"fan", mid, out.normalized() if out.length_squared() > 0.01 else Vector3.UP, clampf(sqrt(cells / 25.0), 0.5, 1.8) * spray_scale(), Vector3.INF, FLASH)
	var loud: float = clampf(sqrt(cells / 30.0), 0.4, 2.0)
	AudioManager.play_3d(&"hide_tear", mid, loud)
	if pieces.any(func(p: ShellDamage.Piece) -> bool: return p.raw):
		AudioManager.play_3d(&"wound_burst", mid, loud)


## One of the pieces a blast made, a few a frame: [piece, tier, shreds, how many
## of them take blood along]. Its wound opens, its shreds fly.
func _fling(t: Array) -> void:
	var p: ShellDamage.Piece = t[0]
	var c: int = p.cells[0]
	var part: int = body.shell.shell.part[c]
	var joint: Node3D = body.cell_joint(c)
	var at: Vector3 = body.from_rest(joint, p.at)
	var way: Vector3 = (joint.global_basis * p.out).normalized()
	var area: float = p.area * stats.body_scale * stats.body_scale
	blood.open(MonsterBody.PARTS[part], joint, at, way, area * WOUND_PER_AREA[int(p.raw)])
	for i: int in int(t[2]):
		_shred(body.shell.shell.kind[c], at, way, area, int(t[1]), i < int(t[3]))
	_tell(part)


## A shred of what was torn off `area` m2 round `at` flies: it stays for good
## where it lands, and `wet`, blood flies with it.
func _shred(kind: SurfaceShell.Kind, at: Vector3, way: Vector3, area: float, tier: int, wet: bool) -> void:
	var city := GameState.city as City
	if city == null or not is_instance_valid(city) or city.debris == null:
		return
	var cfg: BlastChunkingConfig = body.shell.cfg
	if _looks.is_empty():
		_make_looks(city.debris)
	var looks: Array = _looks[kind]
	var look: Array = looks[_rng.randi() % looks.size()]  # [look, its size]
	var shape: Vector3 = look[1]
	# Most are scraps, a few hang together.
	var long: float = clampf(cfg.shred_size * exp(_rng.randfn() * 0.5), cfg.shred_size * 0.4, cfg.shred_size * 3.0)
	var size: Vector3 = shape / shape[shape.max_axis_index()] * long * Vector3(1.0, _rng.randf_range(0.7, 1.2), _rng.randf_range(0.7, 1.3))
	var side: Vector3 = way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized().rotated(way, _rng.randf() * TAU)
	var from: Vector3 = at + side * sqrt(area) * 0.5 * _rng.randf()
	var astray := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * 0.4
	var speed: float = cfg.chunk_speed * (1.0 + 0.25 * tier) * _rng.randf_range(0.25, 1.4)
	var vel: Vector3 = (way + Vector3.UP * 0.3 + astray) * speed + velocity
	city.debris.launch(Transform3D(Basis.IDENTITY, from), size, vel, Color.WHITE, self, int(look[0]))
	if wet:
		VfxManager.squirt(from, vel, area * TORN_BLOOD * VfxManager.gore_scale(), 0.12, 0.1)


## The shapes of torn.glb in the kaiju's own skin, for each kind of cell.
func _make_looks(debris: DebrisPool) -> void:
	for kind: SurfaceShell.Kind in SurfaceShell.Kind.values():
		var mat: ShaderMaterial = body.torn_material(kind)
		_looks[kind] = []
		for shape: String in TORN_HORN if kind == SurfaceShell.Kind.HORN else TORN_FLESH:
			var box: AABB = MeshUtil.from_scene(TORN_PATH, shape).get_aabb()
			var fitted: ArrayMesh = MeshUtil.from_scene(TORN_PATH, shape, Transform3D(Basis.from_scale(Vector3.ONE / box.size), -box.get_center() / box.size))
			(_looks[kind] as Array).append([debris.add_look(fitted, mat, true), box.size])


## Banners for a part whose hide has gone, whose flesh lies open: once each, no numbers.
func _tell(part: int) -> void:
	var shell: ShellDamage = body.shell
	for l: int in 2:
		var id: StringName = [&"ARMOR_STRIPPED", &"FLESH_EXPOSED"][l]
		var key := Vector2i(l, part)
		if not _told.has(key) and shell.had[l][part] >= 20 and shell.share(l, part) >= shell.cfg.tell_share * (1.0 - 0.5 * l):
			_told[key] = true
			Events.condition_event.emit(id, stats.part_name(MonsterBody.PARTS[part]))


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
## every third of a part's flesh gone its wound gives way. What gets through
## the hide leaves a wound that goes on bleeding.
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
		_spray(&"puff", info.position, back, s)
		blood.open(id, body.aim_nodes[id] as Node3D, info.position, back, 0.05 * s * s * (2.5 if heavy else 1.0))
	if kind == DamageInfo.Hit.WEAK:
		_bled += dmg
	if _bled >= stats.gore_ref_damage:
		_bled = 0.0
		s = maxf(s, 1.0)
		var src := info.source as Node3D
		_spray(&"exit", info.position, -back, s * spray_scale(), src.global_position if is_instance_valid(src) else Vector3.INF)
		if heavy:
			_spray(&"strands", info.position, back, s * spray_scale())
	elif kind == DamageInfo.Hit.FLESH and heavy:
		_spray(&"fan", info.position, back, s * spray_scale())
		if info.is_melee:
			_spray(&"strands", info.position, back, s * spray_scale())
	if heavy:
		VfxManager.spawn(&"bone_shards", info.position, back, s)
	var third: int = floori((1.0 - model.fraction(id)) * 3.0)
	if third > int(_burst.get(id, 0)) and kind != DamageInfo.Hit.ARMOR:
		_burst[id] = third
		_erupt(id, info.position, back)


## A wound gives way: flesh and blood burst out of it, and for a moment it pumps.
func _erupt(id: StringName, at: Vector3, out: Vector3) -> void:
	AudioManager.play_3d(&"wound_burst", at, spray_scale())
	_spray(&"fan", at, out, 1.5 * spray_scale())
	_spray(&"chunk_shower", at, out, spray_scale())
	blood.open(id, body.aim_nodes[id] as Node3D, at, (out + Vector3.UP * 0.5).normalized(), 1.6 * spray_scale())


func _spray(id: StringName, at: Vector3, dir: Vector3, s: float, shooter: Vector3 = Vector3.INF, wait: float = 0.0) -> void:
	if Settings.gore != Settings.Gore.OFF:
		VfxManager.spray(id, at, dir, s, velocity, shooter, wait)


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
		_sever_gore(id, body.sever(id, debris_parent if debris_parent else get_parent(), push))
		_spray(&"curtain", cut, (Vector3.UP - dir).normalized(), spray_scale())
		_spray(&"chunk_shower", cut, Vector3.UP, spray_scale())
		if stats.size_class == &"large":  # a big severing rains down on the street
			_spray(&"blood_storm", cut, Vector3.UP, spray_scale() * 0.6)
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
		_spray(&"fan", at, Vector3.DOWN, 2.0 * spray_scale())
		Events.condition_event.emit(&"ARMOR_BREACH", part_label)
	elif id == &"head":
		body.blind()
		_spray(&"fan", at, dir * -1.0, 2.0 * spray_scale())
		_spray(&"mist", at, dir * -1.0, 2.0 * spray_scale())
		Events.condition_event.emit(&"ARMOR_BREACH", part_label)
	elif MonsterDamageModel.LEGS.has(id):
		body.set_part_enabled(id, false)
		_spray(&"fan", at, Vector3.UP, 2.0 * spray_scale())
		Events.condition_event.emit(&"LEG_DISABLED", part_label)


## The stump and the cut end of the falling part gush in time with the heart
## until they clot.
func _sever_gore(id: StringName, limb: RigidBody3D) -> void:
	blood.follow(body.limb_roots[id] as Node3D, limb)
	var stump: Node3D = body.stumps[id]
	var out_dir := Vector3(0.0, 0.4, 1.0) if id == &"tail" else Vector3(signf(stump.position.x), 0.4, -0.2)
	var wide: float = 5.0 * spray_scale()
	blood.open(id, stump, stump.global_position, stump.global_basis * out_dir, wide)
	blood.open(id, limb, limb.global_position, limb.global_basis * (Vector3.FORWARD if id == &"tail" else Vector3.UP), wide * 0.6)


## What its wounds let out (BloodModel): thrown in jets while the heart drives
## it, else it falls from them.
func _bleed(delta: float) -> void:
	if Settings.gore == Settings.Gore.OFF:
		return
	var jet: BloodEmissionProfile = BloodEmissionProfile.get_profile(&"arterial")
	for e: Array in blood.tick(delta, VfxManager.gouts.alive() > BUSY_AIR):
		var w: Dictionary = e[0]
		var node := w["node"] as Node3D
		var hard: float = e[2]
		var b := Basis(Quaternion(Vector3.UP, (node.global_basis * (w["out"] as Vector3)).normalized()))
		var out: Vector3 = b * BloodGouts.cone(_rng, jet.spread + 25.0 * (1.0 - minf(hard, 1.0)))
		var carry: Vector3 = (node as RigidBody3D).linear_velocity if node is RigidBody3D else velocity
		VfxManager.squirt(node.global_transform * (w["at"] as Vector3), out * jet.speed() * sqrt(spray_scale() * hard) + carry, float(e[1]),
			jet.stray * (0.4 + hard), jet.leave, jet.aimed * minf(hard, 1.0))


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
	for id: StringName in MonsterDamageModel.LEGS:  # what is left of it can still be shot to pieces
		body.set_part_enabled(id, true)
	var core: Node3D = body.aim_nodes[&"core"] as Node3D
	VfxManager.spawn(&"explosion_large", core.global_position, Vector3.UP, 1.5)
	_spray(&"mist", core.global_position, Vector3.UP, 2.0 * spray_scale())
	_spray(&"curtain", core.global_position, Vector3.UP, 1.5 * spray_scale())
	blood.open(&"core", core, core.global_position, core.global_basis * Vector3(0.0, 0.3, -1.0), 9.0 * spray_scale())
	if stats.size_class == &"large":  # a Large death rains blood over the streets
		_spray(&"blood_storm", core.global_position, Vector3.UP, spray_scale())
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
	_spray(&"curtain", at, Vector3.UP, spray_scale())
	_spray(&"chunk_shower", at, Vector3.UP, 1.25 * spray_scale())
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
		_sever_gore(id, body.sever(id, debris_parent if debris_parent else get_parent(), global_basis.x * _fall_side * 5.0 + Vector3.UP * 4.0))
		_spray(&"chunk_shower", cut, Vector3.UP, 1.25 * spray_scale())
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
	for k: int in 3:  # what is left is pressed out of it, and runs together under it
		_spray(&"curtain", global_position + side * (14.0 + k * 10.0) + Vector3.UP * 5.0, global_basis.z * (1.0 if k == 1 else -1.0) + Vector3.UP * 0.3, spray_scale())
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
	_spray(&"exit", core.global_position, toward, 2.0 * spray_scale(), from)
	_spray(&"curtain", core.global_position, (toward + Vector3.UP).normalized(), 1.5 * spray_scale())
	_spray(&"mist", core.global_position, toward, 2.5 * spray_scale())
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
