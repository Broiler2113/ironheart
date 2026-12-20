extends Node
## Named effects -> pooled instances (round-robin), light flashes, shockwave
## rings and refraction waves, pulsing fountains and a capped decal pool
## (blood splats, growing ground pools, cracks, scorch, acid). Respects the
## gore setting (organic effects are swapped for non-organic ones when Off
## and thinned when Reduced; organic decals need Full) and the quality
## tier's particle multiplier, particle budget and decal cap.

const GORE_SUBSTITUTE: Dictionary = {
	&"blood_puff": &"pale_sparks",
	&"blood_spray": &"pale_sparks",
	&"blood_mist": &"",
	&"gore_chunks": &"sparks",
	&"bone_shards": &"sparks",
	&"wound_ooze": &"",
	&"blood_fountain": &"spark_fountain",
}
const ORGANIC_DECALS: Array[StringName] = [&"blood", &"pool"]
const DECAL_COLORS: Dictionary = {
	&"blood": Color(0.5, 0.03, 0.02), &"pool": Color(0.42, 0.02, 0.015), &"crack": Color(0.15, 0.14, 0.13),
	&"scorch": Color(0.05, 0.04, 0.04), &"acid": Color(0.35, 0.8, 0.1),
}
const REAL_DECAL_PATHS: Dictionary = {
	&"blood": "res://assets/textures/decals/decal_blood_splat.png",
	&"pool": "res://assets/textures/decals/decal_blood_splat.png",
	&"crack": "res://assets/textures/decals/decal_crack.png",
	&"scorch": "res://assets/textures/decals/decal_scorch.png",
	&"crater": "res://assets/textures/decals/decal_crater.png",
	&"acid": "res://assets/textures/decals/decal_acid_burn.png",
	&"bullet": "res://assets/textures/decals/decal_bullet_hole.png",
}
const DECAL_DEPTH: float = 4.0
## Decals pushed out of the pool stay as flat quads, this many per MultiMesh
## block (one draw call each), so marks never disappear from the map.
const BAKED_BLOCK: int = 512
## Baked quads sit this far off the surface (avoids z-fighting).
const BAKED_LIFT: float = 0.04
const REDUCED_RATIO: float = 0.35
const WAVE_TIME: float = 0.5

var _pools: Dictionary = {}  ## effect -> {"nodes": Array[Node3D], "next": int}
var _flashes: Array[Dictionary] = []
## Effect light flashes at once: a third of the dynamic-light budget (spec
## v2.3 2.3; fires, the cockpit and the monster's core use the rest). A new
## flash takes over the oldest.
var max_flashes: int = maxi(int(PerfBudgets.get_budgets().lights_shadowless / 3.0), 1)
var _rings: Array[Dictionary] = []
var _waves: Array[Dictionary] = []
var _pulses: Array[Dictionary] = []  ## pulsing fountains: {p, t, dur, ratio}
var _growing: Array[Dictionary] = []  ## spreading pools: {decal, t, dur, size}
var _budget: Array[Vector2] = []  ## x = expiry time, y = particle count
var _decals: Array[Decal] = []
var _decal_next: int = 0
var _decal_textures: Dictionary = {}
var _baked: Dictionary = {}  ## decal kind -> Array of MultiMeshInstance3D blocks
var _quad: PlaneMesh = null
## Decals baked so far.
var baked_decals: int = 0
var _time: float = 0.0
var _particle_mult: float = 1.0
var _max_particles: int = 20000
## PerfGovernor knobs (spec v2.3 2.4): share of each spawn's particles, and
## of EFFECT_LOD_RANGE within which small effects still spawn (1 = no cull).
var governor_particles: float = 1.0
var effect_lod: float = 1.0
const EFFECT_LOD_RANGE: float = 600.0
## Counters for tests and the debug overlay.
var spawned: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	Settings.changed.connect(_on_settings_changed)
	Events.origin_shifted.connect(_on_origin_shifted)
	_on_settings_changed()


func _on_settings_changed() -> void:
	var q: QualityPreset = Settings.quality_preset()
	if not is_equal_approx(q.particle_mult, _particle_mult):
		clear()
	_particle_mult = q.particle_mult
	_max_particles = q.max_gpu_particles
	_resize_decals(q.decal_cap)
	if Settings.gore != Settings.Gore.FULL:
		for d: Decal in _decals:
			if ORGANIC_DECALS.has(d.get_meta(&"kind", &"") as StringName):
				d.visible = false
	for kind: StringName in ORGANIC_DECALS:
		for mmi: MultiMeshInstance3D in _baked.get(kind, []) as Array:
			mmi.visible = Settings.gore == Settings.Gore.FULL


## The streaming world moved everything by -by: marks move with it.
func _on_origin_shifted(by: Vector3) -> void:
	for c: Node in get_children():
		if c is Node3D:
			(c as Node3D).global_position -= by


## How much organic gore shows: 0 Off, REDUCED_RATIO Reduced, 1 Full. The
## one gore flag every system reads (glass blood, wound shader, stumps).
func gore_scale() -> float:
	return [0.0, REDUCED_RATIO, 1.0][clampi(Settings.gore, 0, 2)] as float


## Resolves what will actually be spawned for `effect` under the gore setting.
## Returns &"" when nothing organic may be shown.
func resolve(effect: StringName) -> StringName:
	if Settings.gore == Settings.Gore.OFF and EffectLibrary.is_organic(effect):
		return GORE_SUBSTITUTE.get(effect, &"") as StringName
	return effect


func spawn(effect: StringName, pos: Vector3, dir: Vector3 = Vector3.UP, scale: float = 1.0) -> void:
	var name_resolved: StringName = resolve(effect)
	if name_resolved == &"" or not EffectLibrary.has_effect(name_resolved):
		return
	var pool: Dictionary = _pool(name_resolved)
	var nodes: Array = pool["nodes"]
	var fx: Node3D = nodes[int(pool["next"])] as Node3D
	pool["next"] = (int(pool["next"]) + 1) % nodes.size()
	var count: int = int(fx.get_meta(&"particles"))
	if active_particles() + count > _max_particles and scale < 2.0:
		return
	if effect_lod < 1.0 and scale < 1.5 and _beyond_lod(pos):
		return
	var ratio: float = REDUCED_RATIO if Settings.gore == Settings.Gore.REDUCED and EffectLibrary.is_organic(name_resolved) else 1.0
	ratio *= governor_particles
	fx.global_transform = Transform3D(_basis_from_dir(dir), pos)
	for c: Node in fx.get_children():
		var p := c as GPUParticles3D
		if p:
			EffectLibrary.set_layer_scale(p, scale)
			p.amount_ratio = ratio
			p.restart()
			p.emitting = true
	if fx.has_meta(&"light"):
		var light: OmniLight3D = fx.get_meta(&"light") as OmniLight3D
		while _flashes.size() >= max_flashes:
			var old: OmniLight3D = _flashes.pop_front()["light"] as OmniLight3D
			if is_instance_valid(old):
				old.visible = false
		_flashes.append({"light": light, "t": 0.0, "dur": float(fx.get_meta(&"light_time")),
			"energy": float(fx.get_meta(&"light_energy")) * sqrt(scale), "range": light.omni_range})
	if fx.has_meta(&"ring"):
		_rings.append({"ring": fx.get_meta(&"ring"), "t": 0.0, "radius": float(fx.get_meta(&"ring_radius")) * scale})
	if fx.has_meta(&"wave"):
		_waves.append({"wave": fx.get_meta(&"wave"), "t": 0.0, "radius": float(fx.get_meta(&"wave_radius")) * scale})
	_budget.append(Vector2(_time + float(fx.get_meta(&"life")), float(count) * ratio))
	spawned[name_resolved] = int(spawned.get(name_resolved, 0)) + 1


## Past the governor's effect LOD reach from the camera (small effects only).
func _beyond_lod(pos: Vector3) -> bool:
	var cam: Camera3D = get_viewport().get_camera_3d()
	return cam != null and cam.global_position.distance_to(pos) > EFFECT_LOD_RANGE * effect_lod


## Continuous effect (stump fountains, fires, steam) parented to `parent` at
## `local_pos`, emitting along `dir` (parent space). Stops emitting after
## `duration` seconds (0 = keeps going). Null when the gore setting hides it.
func attach(effect: StringName, parent: Node3D, local_pos: Vector3 = Vector3.ZERO, dir: Vector3 = Vector3.UP, duration: float = 0.0) -> GPUParticles3D:
	var e: StringName = resolve(effect)
	if e == &"" or not EffectLibrary.CONTINUOUS.has(e):
		return null
	var p: GPUParticles3D = EffectLibrary.continuous(e, _particle_mult)
	if Settings.gore == Settings.Gore.REDUCED and EffectLibrary.is_organic(e):
		p.amount_ratio = REDUCED_RATIO
	p.position = local_pos
	p.basis = _basis_from_dir(dir)
	parent.add_child(p)
	p.emitting = true
	spawned[e] = int(spawned.get(e, 0)) + 1
	if duration > 0.0:
		get_tree().create_timer(duration, false).timeout.connect(_stop_emitting.bind(p))
	if bool((EffectLibrary.CONTINUOUS[e] as Dictionary).get("pulse", false)):
		_pulses.append({"p": p, "t": 0.0, "dur": duration, "ratio": p.amount_ratio})
	return p


## Variant: the emitter may be freed with its parent before the timer fires.
func _stop_emitting(p: Variant) -> void:
	if is_instance_valid(p):
		(p as GPUParticles3D).emitting = false


func active_particles() -> int:
	var total: float = 0.0
	for b: Vector2 in _budget:
		total += b.y
	return int(total)


## Places a decal from the capped pool (the oldest is reused). kind:
## &"blood", &"pool", &"crack", &"scorch", &"acid". Organic kinds need gore
## Full (Reduced has no persistent decals). Null when refused.
func decal(kind: StringName, pos: Vector3, normal: Vector3, size: float) -> Decal:
	if ORGANIC_DECALS.has(kind) and Settings.gore != Settings.Gore.FULL:
		return null
	if _decals.is_empty():
		return null
	var d: Decal = _decals[_decal_next]
	_decal_next = (_decal_next + 1) % _decals.size()
	_bake(d)
	for i: int in _growing.size():
		if _growing[i]["decal"] == d:
			_growing.remove_at(i)
			break
	d.texture_albedo = _decal_texture(kind)
	d.size = Vector3(size, minf(size * 0.6, DECAL_DEPTH), size)
	d.modulate = Color(0.88, 0.88, 0.88) if REAL_DECAL_PATHS.has(kind) and ResourceLoader.exists(str(REAL_DECAL_PATHS[kind])) else (DECAL_COLORS.get(kind, Color.WHITE) as Color)
	d.global_transform = Transform3D(_basis_from_dir(normal).rotated(normal.normalized(), RunRng.stream(&"fx").randf() * TAU), pos)
	d.set_meta(&"kind", kind)
	d.visible = true
	spawned[StringName("decal_" + String(kind))] = int(spawned.get(StringName("decal_" + String(kind)), 0)) + 1
	return d


## Where a spray from `from` along `dir` comes down: a splat on the ground or
## a roof below. Stands in for per-droplet collision callbacks.
func blood_splat(from: Vector3, dir: Vector3, size: float) -> Decal:
	if Settings.gore != Settings.Gore.FULL:
		return null
	var flat := Vector3(dir.x, 0.0, dir.z)
	var at: Vector3 = from + flat.normalized() * minf(size * 2.0, 12.0) if flat.length_squared() > 0.01 else from
	var hit: Dictionary = _ray(at + Vector3.UP, at + Vector3.DOWN * 200.0)
	if hit.is_empty():
		return null
	return decal(&"blood", hit["position"] as Vector3, hit["normal"] as Vector3, size)


## A ground pool that spreads from a fifth of `size` to `size` over
## `grow_time` seconds.
func blood_pool(pos: Vector3, size: float, grow_time: float) -> Decal:
	var d: Decal = decal(&"pool", pos, Vector3.UP, size)
	if d:
		_growing.append({"decal": d, "t": 0.0, "dur": maxf(grow_time, 0.01), "size": size})
		_grow(d, size * 0.2)
	return d


func active_decals() -> int:
	return _decals.filter(func(d: Decal) -> bool: return d.visible).size()


func decal_capacity() -> int:
	return _decals.size()


static func _grow(d: Decal, s: float) -> void:
	d.size = Vector3(s, minf(s * 0.6, DECAL_DEPTH), s)


func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var world: World3D = get_viewport().get_world_3d()
	if world == null:
		return {}
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS)
	return world.direct_space_state.intersect_ray(q)


func clear() -> void:
	for effect: StringName in _pools:
		for n: Node3D in (_pools[effect]["nodes"] as Array):
			n.queue_free()
	_pools.clear()
	_flashes.clear()
	_rings.clear()
	_waves.clear()
	_budget.clear()
	_growing.clear()
	for d: Decal in _decals:
		d.visible = false
	for blocks: Array in _baked.values():
		for mmi: MultiMeshInstance3D in blocks:
			mmi.queue_free()
	_baked.clear()


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"vfx_manager.process", probe_t0)


func _probed_process(delta: float) -> void:
	_time += delta
	var i: int = _budget.size() - 1
	while i >= 0:
		if _budget[i].x < _time:
			_budget.remove_at(i)
		i -= 1
	i = _flashes.size() - 1
	while i >= 0:
		var f: Dictionary = _flashes[i]
		var light: OmniLight3D = f["light"] as OmniLight3D
		f["t"] = float(f["t"]) + delta
		var k: float = 1.0 - float(f["t"]) / float(f["dur"])
		if k <= 0.0 or not is_instance_valid(light):
			if is_instance_valid(light):
				light.visible = false
			_flashes.remove_at(i)
		else:
			light.visible = true
			light.light_energy = float(f["energy"]) * k * k
		i -= 1
	i = _rings.size() - 1
	while i >= 0:
		var r: Dictionary = _rings[i]
		var ring: MeshInstance3D = r["ring"] as MeshInstance3D
		r["t"] = float(r["t"]) + delta
		var t: float = float(r["t"]) / 0.45
		if t >= 1.0 or not is_instance_valid(ring):
			if is_instance_valid(ring):
				ring.visible = false
			_rings.remove_at(i)
		else:
			ring.visible = true
			var rad: float = float(r["radius"]) * (0.15 + 0.85 * sqrt(t))
			ring.scale = Vector3(rad, rad * 0.4, rad)
			(ring.material_override as StandardMaterial3D).albedo_color.a = 0.6 * (1.0 - t)
		i -= 1
	i = _waves.size() - 1
	while i >= 0:
		var w: Dictionary = _waves[i]
		var wave: MeshInstance3D = w["wave"] as MeshInstance3D
		w["t"] = float(w["t"]) + delta
		var wt: float = float(w["t"]) / WAVE_TIME
		if wt >= 1.0 or not is_instance_valid(wave):
			if is_instance_valid(wave):
				wave.visible = false
			_waves.remove_at(i)
		else:
			wave.visible = true
			wave.scale = Vector3.ONE * float(w["radius"]) * (0.1 + 0.9 * sqrt(wt))
			wave.set_instance_shader_parameter(&"strength", (1.0 - wt) * (1.0 - wt))
		i -= 1
	i = _pulses.size() - 1
	while i >= 0:
		var f: Dictionary = _pulses[i]
		f["t"] = float(f["t"]) + delta
		if not is_instance_valid(f["p"]) or not (f["p"] as GPUParticles3D).emitting:
			_pulses.remove_at(i)
		else:
			var p: GPUParticles3D = f["p"] as GPUParticles3D
			var pressure: float = EffectLibrary.pulse_pressure(float(f["t"]), float(f["dur"]))
			p.amount_ratio = float(f["ratio"]) * maxf(pressure, 0.05)
			EffectLibrary.set_layer_velocity(p, 0.3 + 0.7 * pressure)
		i -= 1
	i = _growing.size() - 1
	while i >= 0:
		var g: Dictionary = _growing[i]
		g["t"] = float(g["t"]) + delta
		var gk: float = clampf(float(g["t"]) / float(g["dur"]), 0.0, 1.0)
		_grow(g["decal"] as Decal, float(g["size"]) * (0.2 + 0.8 * (1.0 - (1.0 - gk) * (1.0 - gk))))
		if gk >= 1.0:
			_growing.remove_at(i)
		i -= 1


## Builds every effect's pool and fires one of each (and each continuous
## effect for a moment) at `pos`, behind the loading screen, so their
## shaders compile while loading rather than on first use mid-fight. Not
## counted in `spawned` or the particle budget; effects the gore setting
## hides are skipped.
func prewarm(pos: Vector3) -> void:
	for effect: StringName in EffectLibrary.SPECS:
		if resolve(effect) != effect:
			continue
		var fx: Node3D = (_pool(effect)["nodes"] as Array)[0] as Node3D
		fx.global_position = pos
		for c: Node in fx.get_children():
			var p := c as GPUParticles3D
			if p:
				p.restart()
				p.emitting = true
	for effect: StringName in EffectLibrary.CONTINUOUS:
		if resolve(effect) != effect:
			continue
		var p: GPUParticles3D = EffectLibrary.continuous(effect, _particle_mult)
		add_child(p)
		p.global_position = pos
		p.emitting = true
		get_tree().create_timer(0.5, false).timeout.connect(p.queue_free)


func _pool(effect: StringName) -> Dictionary:
	if not _pools.has(effect):
		var size: int = int((EffectLibrary.SPECS[effect] as Dictionary).get("pool", 8))
		var nodes: Array[Node3D] = []
		for i: int in size:
			var fx: Node3D = EffectLibrary.build(effect, _particle_mult)
			add_child(fx)
			nodes.append(fx)
		_pools[effect] = {"nodes": nodes, "next": 0}
	return _pools[effect] as Dictionary


func _resize_decals(cap: int) -> void:
	if _decals.size() > cap:
		_growing.clear()
	while _decals.size() > cap:
		var d: Decal = _decals.pop_back() as Decal
		_bake(d)
		d.queue_free()
	while _decals.size() < cap:
		var d := Decal.new()
		d.visible = false
		d.cull_mask = 1
		d.upper_fade = 0.3
		d.lower_fade = 0.3
		add_child(d)
		_decals.append(d)
	_decal_next = 0


## A shown decal leaving the pool becomes a flat textured quad where it lay
## (its size then; tint as modulate).
func _bake(d: Decal) -> void:
	if not d.visible:
		return
	var kind: StringName = d.get_meta(&"kind", &"") as StringName
	if not _baked.has(kind):
		_baked[kind] = []
	var blocks: Array = _baked[kind]
	if blocks.is_empty() or (blocks.back() as MultiMeshInstance3D).multimesh.visible_instance_count >= BAKED_BLOCK:
		blocks.append(_baked_block(kind))
	var mmi: MultiMeshInstance3D = blocks.back()
	var mm: MultiMesh = mmi.multimesh
	var k: int = mm.visible_instance_count
	var b: Basis = d.global_basis.orthonormalized()
	mm.set_instance_transform(k, Transform3D(b * Basis.from_scale(Vector3(d.size.x, 1.0, d.size.z)), d.global_position + b.y * BAKED_LIFT))
	mm.set_instance_color(k, d.modulate)
	mm.visible_instance_count = k + 1
	mmi.visible = not ORGANIC_DECALS.has(kind) or Settings.gore == Settings.Gore.FULL
	baked_decals += 1
	d.visible = false


func _baked_block(kind: StringName) -> MultiMeshInstance3D:
	if _quad == null:
		_quad = PlaneMesh.new()
		_quad.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.albedo_texture = _decal_texture(kind)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _quad
	mm.instance_count = BAKED_BLOCK
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Baked_%s" % kind
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


func _decal_texture(kind: StringName) -> Texture2D:
	if not _decal_textures.has(kind):
		var real_p: String = str(REAL_DECAL_PATHS.get(kind, ""))
		var tex: Texture2D = load(real_p) as Texture2D if real_p != "" and ResourceLoader.exists(real_p) else null
		_decal_textures[kind] = tex if tex != null else ProceduralTextures.decal(kind)
	return _decal_textures[kind] as Texture2D


static func _basis_from_dir(dir: Vector3) -> Basis:
	var y: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	var ref: Vector3 = Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x: Vector3 = ref.cross(y).normalized()
	return Basis(x, y, x.cross(y))
