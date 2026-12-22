extends Node
## Named effects -> pooled instances (round-robin), light flashes, shockwave
## rings and refraction waves, pulsing fountains and a capped decal pool
## (blood splats, streaks and growing pools, oil, cracks, scorch, acid).
## Respects the gore setting (spec v2.2 3.10: organic effects are swapped for
## non-organic ones when Off; Reduced halves them, drops gibs and leaves no
## blood decals) and the quality tier's particle multiplier, particle budget
## and decal cap. Fluid decals (sourced splats with normal maps) take their
## FluidProfile's colour and gloss as they age; particles collide with a
## heightfield that follows the camera.

const GORE_SUBSTITUTE: Dictionary = {
	&"blood_puff": &"pale_sparks",
	&"blood_spray": &"pale_sparks",
	&"blood_mist": &"",
	&"gore_chunks": &"sparks",
	&"bone_shards": &"sparks",
	&"wound_ooze": &"",
	&"blood_fountain": &"spark_fountain",
}
const ORGANIC_DECALS: Array[StringName] = [&"blood", &"pool", &"streak"]
## Fluid decals: kind -> [texture name in EffectLibrary.BLOOD_DIR, variants,
## FluidProfile id].
const FLUID_DECALS: Dictionary = {
	&"blood": ["splat", 14, &"blood"], &"streak": ["streak", 7, &"blood"], &"pool": ["pool", 4, &"blood"],
	&"oil": ["splat", 14, &"oil"],
}
## A spray landing at least this big also leaves a streak along its path.
const STREAK_FROM: float = 8.0
const DECAL_COLORS: Dictionary = {
	&"crack": Color(0.15, 0.14, 0.13), &"scorch": Color(0.05, 0.04, 0.04), &"acid": Color(0.35, 0.8, 0.1),
}
const REAL_DECAL_PATHS: Dictionary = {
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
const REDUCED_RATIO: float = 0.5
const WAVE_TIME: float = 0.5
## Particle collision (spec v2.2 3.4): a heightfield this big re-centred on
## the camera in steps (it re-renders when it moves).
const HEIGHTFIELD_SIZE: Vector3 = Vector3(384.0, 400.0, 384.0)
const HEIGHTFIELD_STEP: float = 32.0
const DRY_TICK: float = 0.25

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
var _decals: Array[Decal] = []
var _decal_next: int = 0
var _decal_textures: Dictionary = {}
var _orms: Dictionary = {}  ## "<fluid>|<dry>" -> constant ORM texture
var _wet: Array[Decal] = []  ## fluid decals still drying
var _dry_clock: float = 0.0
var _heightfield: GPUParticlesCollisionHeightField3D = null
var _baked: Dictionary = {}  ## decal texture path -> Array of MultiMeshInstance3D blocks
var _quad: PlaneMesh = null
## Permanent ground stains (spec v2.3 5.6): decals leaving the pool on the
## ground paint into them.
var stains: StainLayer = null
## Decals baked so far.
var baked_decals: int = 0
var _time: float = 0.0
var _particle_mult: float = 1.0
## PerfGovernor knobs (spec v2.3 2.4): share of each spawn's particles, and
## of the budget's LOD distances effects keep (1 = all of them).
var governor_particles: float = 1.0
var effect_lod: float = 1.0
## Spec v2.3 7.2: live particles by category (sustained and peak from
## PerfBudgets times the tier's particle_mult) and the pooled dynamic lights.
var budget := EffectBudget.new(load("res://data/vfx/effect_budget.tres") as EffectBudgetConfig, 0.0, 0.0)
var lights := LightBudget.new(PerfBudgets.get_budgets().lights_shadowless, PerfBudgets.get_budgets().lights_shadowed)
var hazes := LightBudget.new(MAX_HAZES, 0)  ## heat haze cards over fires, the nearest drawn
const MAX_HAZES: int = 8
var _light_clock: float = 0.0
var _haze_mat: ShaderMaterial = null
var _haze_quad: QuadMesh = null
## Counters for tests and the debug overlay.
var spawned: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_heightfield = GPUParticlesCollisionHeightField3D.new()
	_heightfield.size = HEIGHTFIELD_SIZE
	_heightfield.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
	_heightfield.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	_heightfield.heightfield_mask = Layers.RENDER_WORLD
	add_child(_heightfield)
	_quad = PlaneMesh.new()
	_quad.size = Vector2.ONE
	stains = StainLayer.new()
	stains.name = "Stains"
	stains.quad = _quad
	add_child(stains)
	Settings.changed.connect(_on_settings_changed)
	Events.origin_shifted.connect(_on_origin_shifted)
	_on_settings_changed()


func _on_settings_changed() -> void:
	var q: QualityPreset = Settings.quality_preset()
	if not is_equal_approx(q.particle_mult, _particle_mult):
		clear()
	_particle_mult = q.particle_mult
	budget.sustained = PerfBudgets.get_budgets().particles_sustained * q.particle_mult
	budget.peak = PerfBudgets.get_budgets().particles_peak * q.particle_mult
	_resize_decals(q.decal_cap)
	if Settings.gore != Settings.Gore.FULL:
		for d: Decal in _decals:
			if ORGANIC_DECALS.has(d.get_meta(&"kind", &"") as StringName):
				d.visible = false
	for blocks: Array in _baked.values():
		for mmi: MultiMeshInstance3D in blocks:
			if ORGANIC_DECALS.has(mmi.get_meta(&"kind", &"") as StringName):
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
	if Settings.gore == Settings.Gore.REDUCED and effect in EffectLibrary.GIBS:
		return &""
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
	var ratio: float = REDUCED_RATIO if Settings.gore == Settings.Gore.REDUCED and EffectLibrary.is_organic(name_resolved) else 1.0
	ratio *= governor_particles
	var cam: Camera3D = get_viewport().get_camera_3d()
	var pri: EffectBudget.Priority = EffectBudget.Priority.HIGH if scale >= 2.0 else \
			(EffectBudget.Priority.LOW if cam and cam.is_position_behind(pos) else EffectBudget.Priority.NORMAL)
	var share: float = budget.grant(EffectLibrary.category(name_resolved), count * ratio, float(fx.get_meta(&"life")), pri,
		cam.global_position.distance_to(pos) / maxf(effect_lod, 0.05) if cam else 0.0)
	if share <= 0.0:
		return
	ratio *= share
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
	spawned[name_resolved] = int(spawned.get(name_resolved, 0)) + 1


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
	budget.add(EffectLibrary.category(e), p.amount * p.amount_ratio, duration, p)  # its owner's: counted, never refused
	spawned[e] = int(spawned.get(e, 0)) + 1
	if duration > 0.0:
		get_tree().create_timer(duration, false).timeout.connect(_stop_emitting.bind(p))
	if bool((EffectLibrary.CONTINUOUS[e] as Dictionary).get("pulse", false)):
		_pulses.append({"p": p, "t": 0.0, "dur": duration, "ratio": p.amount_ratio})
	else:
		p.set_meta(&"ratio", p.amount_ratio)  # thinned by distance (_lod_attached)
	return p


## Spec v2.3 7.2 distance LOD for attached emitters (fires, smoke columns):
## fewer cards the farther they are.
func _lod_attached(eye: Vector3) -> void:
	for o: Object in budget.emitters():
		var p := o as GPUParticles3D
		if p.has_meta(&"ratio"):
			p.amount_ratio = float(p.get_meta(&"ratio")) * budget.lod(eye.distance_to(p.global_position) / maxf(effect_lod, 0.05))


## Variant: the emitter may be freed with its parent before the timer fires.
func _stop_emitting(p: Variant) -> void:
	if is_instance_valid(p):
		(p as GPUParticles3D).emitting = false


func active_particles() -> int:
	return int(budget.total)


## Every emitting particle system: pooled effects playing and attached
## emitters (EffectMetrics reads them).
func live_emitters() -> Array[GPUParticles3D]:
	var out: Array[GPUParticles3D] = []
	for pool: Dictionary in _pools.values():
		for fx: Node3D in (pool["nodes"] as Array):
			for c: Node in fx.get_children():
				if c is GPUParticles3D and (c as GPUParticles3D).emitting:
					out.append(c as GPUParticles3D)
	for e: Object in budget.emitters():
		if (e as GPUParticles3D).is_visible_in_tree():
			out.append(e as GPUParticles3D)
	return out


## Places a decal from the capped pool (the oldest is reused). kind:
## &"blood", &"streak", &"pool", &"oil" (fluids: a random sourced shape),
## &"crack", &"scorch", &"acid". A streak's length runs along `along`.
## Organic kinds need gore Full (Reduced has no persistent decals). Null
## when refused.
func decal(kind: StringName, pos: Vector3, normal: Vector3, size: float, along: Vector3 = Vector3.ZERO) -> Decal:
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
	var aspect: float = 1.0
	if FLUID_DECALS.has(kind):
		var info: Array = FLUID_DECALS[kind]
		var name_v: String = "%s_%02d" % [info[0], RunRng.stream(&"fx").randi() % int(info[1])]
		var fluid: FluidProfile = FluidProfile.get_profile(info[2] as StringName)
		d.texture_albedo = _blood_texture(name_v)
		d.texture_normal = _blood_texture(name_v + "_n")
		d.texture_orm = _orm(fluid, false)
		d.modulate = fluid.fresh
		aspect = float(d.texture_albedo.get_width()) / float(d.texture_albedo.get_height())
		d.set_meta(&"fluid", fluid)
		d.set_meta(&"born", _time)
		if not d.get_meta(&"wet", false):
			_wet.append(d)
		d.set_meta(&"wet", true)
	else:
		d.texture_albedo = _decal_texture(kind)
		d.texture_normal = null
		d.texture_orm = null
		d.modulate = Color(0.88, 0.88, 0.88) if REAL_DECAL_PATHS.has(kind) and ResourceLoader.exists(str(REAL_DECAL_PATHS[kind])) else (DECAL_COLORS.get(kind, Color.WHITE) as Color)
		d.set_meta(&"wet", false)
	d.size = Vector3(size, minf(size * 0.6, DECAL_DEPTH), size / aspect)
	var b: Basis = _basis_from_dir(normal)
	var flat: Vector3 = along - b.y * along.dot(b.y)
	if flat.length_squared() > 0.0001:
		b = Basis(flat.normalized(), b.y, flat.normalized().cross(b.y))
	else:
		b = b.rotated(b.y, RunRng.stream(&"fx").randf() * TAU)
	d.global_transform = Transform3D(b, pos)
	d.set_meta(&"kind", kind)
	d.visible = true
	spawned[StringName("decal_" + String(kind))] = int(spawned.get(StringName("decal_" + String(kind)), 0)) + 1
	return d


## Where a spray from `from` along `dir` comes down: a splat on the ground or
## a roof below, and a big one also leaves a streak along its path. Stands
## in for per-droplet collision callbacks.
func blood_splat(from: Vector3, dir: Vector3, size: float) -> Decal:
	return _land(&"blood", from, dir, size)


## Hydraulic oil from a mech hit (spec v2.2 3.9), on the ground below.
func oil_splat(from: Vector3, size: float) -> Decal:
	return _land(&"oil", from, Vector3.ZERO, size)


func _land(kind: StringName, from: Vector3, dir: Vector3, size: float) -> Decal:
	if ORGANIC_DECALS.has(kind) and Settings.gore != Settings.Gore.FULL:
		return null
	var flat := Vector3(dir.x, 0.0, dir.z)
	var at: Vector3 = from + flat.normalized() * minf(size * 2.0, 12.0) if flat.length_squared() > 0.01 else from
	var hit: Dictionary = _ray(at + Vector3.UP, at + Vector3.DOWN * 200.0)
	if hit.is_empty():
		return null
	var pos: Vector3 = hit["position"]
	var nrm: Vector3 = hit["normal"]
	var d: Decal = decal(kind, pos, nrm, size)
	if kind == &"blood" and size >= STREAK_FROM and flat.length_squared() > 0.01:
		decal(&"streak", pos + flat.normalized() * size * 0.9, nrm, size * 2.0, flat)
	return d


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
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE)
	return world.direct_space_state.intersect_ray(q)


func clear() -> void:
	for effect: StringName in _pools:
		for n: Node3D in (_pools[effect]["nodes"] as Array):
			n.queue_free()
	_pools.clear()
	_flashes.clear()
	_rings.clear()
	_waves.clear()
	budget.clear()
	_growing.clear()
	_wet.clear()
	for d: Decal in _decals:
		d.visible = false
		d.set_meta(&"wet", false)
	for blocks: Array in _baked.values():
		for mmi: MultiMeshInstance3D in blocks:
			mmi.queue_free()
	_baked.clear()
	stains.clear()


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"vfx_manager.process", probe_t0)


func _probed_process(delta: float) -> void:
	_time += delta
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam:
		var c: Vector3 = cam.global_position.snapped(Vector3.ONE * HEIGHTFIELD_STEP)
		if not c.is_equal_approx(_heightfield.global_position):
			_heightfield.global_position = c
	_dry_clock += delta
	if _dry_clock >= DRY_TICK:
		_dry_clock = 0.0
		_dry()
	budget.step(delta)
	_light_clock -= delta
	if _light_clock <= 0.0 and cam:
		_light_clock = 0.1
		lights.update(cam.global_position, _flashes.size())
		hazes.update(cam.global_position, 0)
		_lod_attached(cam.global_position)
	var i: int = _flashes.size() - 1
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


## Fluid decals darken and lose their gloss as they age (spec v2.2 3.1); a
## dried one leaves the list.
func _dry() -> void:
	var i: int = _wet.size() - 1
	while i >= 0:
		var d: Decal = _wet[i]
		var f: FluidProfile = d.get_meta(&"fluid") as FluidProfile
		var age: float = _time - float(d.get_meta(&"born"))
		if not d.get_meta(&"wet", false) or f == null:
			_wet.remove_at(i)
		else:
			d.modulate = f.color_at(age)
			d.texture_orm = _orm(f, f.dryness(age) >= 0.5)
			if f.dryness(age) >= 1.0:
				d.set_meta(&"wet", false)
				_wet.remove_at(i)
		i -= 1


## Builds every effect's pool and fires one of each (and each continuous
## effect for a moment) at `pos`, behind the loading screen, so their
## shaders compile while loading rather than on first use mid-fight. Not
## counted in `spawned` or the particle budget; effects the gore setting
## hides are skipped.
func prewarm(pos: Vector3) -> void:
	for info: Array in FLUID_DECALS.values():  # a first load from disk stalls a hit 6-28 ms
		for v: int in int(info[1]):
			_blood_texture("%s_%02d" % [info[0], v])
			_blood_texture("%s_%02d_n" % [info[0], v])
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
		_wet.erase(d)
		d.queue_free()
	while _decals.size() < cap:
		var d := Decal.new()
		d.visible = false
		d.cull_mask = Layers.RENDER_WORLD
		d.upper_fade = 0.3
		d.lower_fade = 0.3
		add_child(d)
		_decals.append(d)
	_decal_next = 0


## A shown decal leaving the pool stays: on the ground it is painted into
## the stain layer (dry: a fluid in its dried colour), elsewhere (roofs,
## walls, rubble tops) it becomes a flat textured quad where it lay (its size
## then; tint as modulate).
func _bake(d: Decal) -> void:
	if not d.visible:
		return
	var kind: StringName = d.get_meta(&"kind", &"") as StringName
	if d.global_basis.y.normalized().y > 0.8 and absf(d.global_position.y) < 1.0:
		var fluid: FluidProfile = d.get_meta(&"fluid", null) as FluidProfile if FLUID_DECALS.has(kind) else null
		stains.paint(d.global_position, Vector2(d.size.x, d.size.z), d.texture_albedo, fluid.dried if fluid else d.modulate, d.global_basis.x)
		baked_decals += 1
		d.visible = false
		return
	var key: String = d.texture_albedo.resource_path
	if not _baked.has(key):
		_baked[key] = []
	var blocks: Array = _baked[key]
	if blocks.is_empty() or (blocks.back() as MultiMeshInstance3D).multimesh.visible_instance_count >= BAKED_BLOCK:
		blocks.append(_baked_block(kind, d))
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


func _baked_block(kind: StringName, d: Decal) -> MultiMeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = d.texture_albedo
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	var fluid: FluidProfile = d.get_meta(&"fluid", null) as FluidProfile if FLUID_DECALS.has(kind) else null
	if fluid:
		m.normal_enabled = true
		m.normal_texture = d.texture_normal
		m.roughness = fluid.dry_roughness
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _quad
	mm.instance_count = BAKED_BLOCK
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Baked_%s" % kind
	mmi.set_meta(&"kind", kind)
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


func _blood_texture(file: String) -> Texture2D:
	var key := StringName(file)
	if not _decal_textures.has(key):
		_decal_textures[key] = load(EffectLibrary.BLOOD_DIR + file + ".png") as Texture2D
	return _decal_textures[key] as Texture2D


## A constant ORM map (AO 1, the fluid's roughness wet or dry, metal 0):
## decals take gloss only from a texture.
func _orm(f: FluidProfile, dry: bool) -> Texture2D:
	var key: String = "%s|%s" % [f.resource_path, dry]
	if not _orms.has(key):
		var img := Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
		img.fill(Color(1.0, f.dry_roughness if dry else f.fresh_roughness, 0.0))
		_orms[key] = ImageTexture.create_from_image(img)
	return _orms[key] as Texture2D


## Paints a permanent ground stain of `kind`'s decal texture straight into
## the stain layer (collapse dust, ash): no live decal first.
## A heat haze card over a fire of `radius` (spec v2.3 7.2), parented to
## `parent`; only the nearest MAX_HAZES draw.
func heat_haze(parent: Node3D, radius: float) -> MeshInstance3D:
	if _haze_mat == null:
		_haze_mat = ShaderMaterial.new()
		_haze_mat.shader = load("res://shaders/heat_haze.gdshader") as Shader
		_haze_mat.set_shader_parameter(&"distort_tex", load(EffectLibrary.WAVE_NRM_PATH) as Texture2D)
		# The screen copy holds only opaque geometry: drawn first among the
		# transparents, the haze bends the background and flames and smoke draw over it.
		_haze_mat.render_priority = Material.RENDER_PRIORITY_MIN
	var mi := MeshInstance3D.new()
	mi.mesh = _quad_upright()
	mi.material_override = _haze_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3(radius * 2.0 + 4.0, radius * 3.0 + 6.0, 1.0)
	mi.position = Vector3(0.0, (radius * 3.0 + 6.0) * 0.5 + 0.5, 0.0)
	parent.add_child(mi)
	hazes.add(mi)
	return mi


func _quad_upright() -> QuadMesh:
	if _haze_quad == null:
		_haze_quad = QuadMesh.new()
		_haze_quad.size = Vector2.ONE
	return _haze_quad


func ground_stain(kind: StringName, pos: Vector3, size: float, tint: Color) -> void:
	stains.paint(pos, Vector2(size, size), _decal_texture(kind), tint, Vector3(cos(pos.x), 0.0, sin(pos.z)))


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
