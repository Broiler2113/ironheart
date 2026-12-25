extends Node
## Named effects -> pooled instances (round-robin), light flashes,
## refraction waves, pulsing fountains and a capped decal pool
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
## A traced spray landing at least this big (m) pools in the low ground instead of splatting.
const POOL_FROM: float = 7.0
## How much wider blood pools spread in full rain.
const RAIN_SPREAD: float = 0.8
## Time step (s) of a traced spray drop's arc.
const LANDING_STEP: float = 0.15
## Sourced decal sets (tools/fetch_vfx.py).
const DECAL_PATHS: Dictionary = {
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
## What a moving gun lets off starts with its speed; the short flames and the
## light of a burst stay at the muzzle this long (s).
const RIDE_TIME: float = 0.3
## An attached emitter that jumps this far (m) in a frame was put there.
const JUMP: float = 10.0
## A moving body pushes smoke, dust and flames out of its way: this times its
## speed squared (m/s2, in its middle), WAKE_MOST at most, partly along with it.
const WAKE: float = 0.12
const WAKE_MOST: float = 800.0
const WAKE_ALONG: float = 0.35

var _pools: Dictionary = {}  ## effect -> {"nodes": Array[Node3D], "next": int}
var _flashes: Array[Dictionary] = []
var _jets: Array = []  ## [emitter, its light]: what burns on lights the world
var _riding: Dictionary = {}  ## a burst's node -> [the speed it was let off with, how long it still rides along]
var _riders: Array = []  ## [attached emitter, the body it is on, where it was, its speed]
var _wakes: Array[GPUParticlesAttractorBox3D] = []
var shot_lights: int = 0  ## lights the shots in flight carry (ProjectileManager)
## Effect light flashes at once: a third of the dynamic-light budget (spec
## v2.3 2.3; fires, the cockpit and the monster's core use the rest). A new
## flash takes over the oldest.
var max_flashes: int = maxi(int(PerfBudgets.get_budgets().lights_shadowless / 3.0), 1)
var _waves: Array[Dictionary] = []
var _landing_gen: int = 0  ## bumped by clear(): sprays still in the air land nowhere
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
var _wind := Vector2.ZERO  ## what the attached emitters' smoke drifts on
var _haze_mat: ShaderMaterial = null
var _haze_quad: QuadMesh = null
## Counters for tests and the debug overlay.
var spawned: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_priority = 1000  # after the emitters, which make up a speed of their own (_ride)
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


## `carry`: the speed of what lets it off (a running mech's muzzle): the smoke
## starts with it and the air takes it away again.
func spawn(effect: StringName, pos: Vector3, dir: Vector3 = Vector3.UP, scale: float = 1.0, carry: Vector3 = Vector3.ZERO) -> void:
	var name_resolved: StringName = resolve(effect)
	if name_resolved == &"":
		return
	if not EffectLibrary.has_effect(name_resolved):
		push_warning("VfxManager.spawn: '%s' is no burst (a continuous effect is attached)" % name_resolved)
		return
	if GameState.biome and EffectLibrary.WET.has(name_resolved) \
			and GameState.biome.splashes(pos, float(EffectLibrary.WET[name_resolved]) * scale):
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
			EffectLibrary.blow(p, WeatherManager.wind)
			(p.process_material as ParticleProcessMaterial).inherit_velocity_ratio = 0.0 if carry.is_zero_approx() or p.local_coords else 1.0
			p.amount_ratio = ratio
			p.restart()
			p.emitting = true
	_riding.erase(fx)
	if not carry.is_zero_approx():
		_riding[fx] = [carry, RIDE_TIME]
	if fx.has_meta(&"light"):
		var light: OmniLight3D = fx.get_meta(&"light") as OmniLight3D
		while _flashes.size() >= max_flashes:
			var old: OmniLight3D = _flashes.pop_front()["light"] as OmniLight3D
			if is_instance_valid(old):
				old.visible = false
		_flashes.append({"light": light, "t": 0.0, "dur": float(fx.get_meta(&"light_time")),
			"energy": float(fx.get_meta(&"light_energy")) * scale * fire_light(), "range": light.omni_range})
	if fx.has_meta(&"wave"):
		_waves.append({"wave": fx.get_meta(&"wave"), "t": 0.0, "radius": float(fx.get_meta(&"wave_radius")) * scale})
	spawned[name_resolved] = int(spawned.get(name_resolved, 0)) + 1


## A blood spray (spec v2.3 8): SprayProfile `id` at `pos` along `dir`
## (world). `scale` is the wound's size and the hit's energy (1: a standard
## hit): drops grow with it, launch speed with its square root (so arcs grow
## with it), and a spray shows its whole droplet count from
## SprayProfile.FULL_SCALE. A jet or shower (`duration`, else the profile's)
## is its own node on `parent` (a stump's jet follows the body) and pulses
## out; a burst is pooled. `shooter`: where the shot came from, for an exit
## spray's back-splash. Null when the gore setting or the budget leaves it out.
func spray(id: StringName, pos: Vector3, dir: Vector3, scale: float = 1.0, parent: Node3D = null,
		shooter: Vector3 = Vector3.INF, duration: float = -1.0) -> Node3D:
	var prof: SprayProfile = SprayProfile.get_profile(id)
	var reduced: bool = Settings.gore == Settings.Gore.REDUCED
	if prof == null or Settings.gore == Settings.Gore.OFF or (reduced and prof.kind in SprayProfile.FULL_ONLY):
		return null
	var dur: float = prof.duration if duration < 0.0 else duration
	var fx: Node3D = _spray_node(id, prof, dur, parent)
	var storm: bool = prof.kind == &"storm"
	var cam: Camera3D = get_viewport().get_camera_3d()
	var pri: EffectBudget.Priority = EffectBudget.Priority.HIGH if scale >= 2.0 else \
			(EffectBudget.Priority.LOW if cam and cam.is_position_behind(pos) else EffectBudget.Priority.NORMAL)
	var ratio: float = clampf(scale / SprayProfile.FULL_SCALE, 0.25, 1.0) * governor_particles * (REDUCED_RATIO if reduced else 1.0)
	var share: float = budget.grant(&"blood", float(fx.get_meta(&"particles")) * ratio, dur + float(fx.get_meta(&"life")), pri,
		cam.global_position.distance_to(pos) / maxf(effect_lod, 0.05) if cam else 0.0, fx.get_child(0) if dur > 0.0 else null)
	if share <= 0.0:
		if dur > 0.0:
			fx.queue_free()
		return null
	ratio *= share
	fx.global_transform = Transform3D(_basis_from_dir(Vector3.DOWN if storm else dir), pos + Vector3.UP * prof.height)
	var w: Vector2 = WeatherManager.wind
	for c: Node in fx.get_children():
		var p := c as GPUParticles3D
		if p == null:
			continue
		var off: bool = reduced and (p.name == &"Ribbons" or p.name == &"Chunks")  # Reduced: no strands, no gibs
		var m := p.process_material as ParticleProcessMaterial
		EffectLibrary.set_layer_scale(p, scale)
		EffectLibrary.set_layer_velocity(p, sqrt(scale))
		m.spread = float(m.get_meta(&"spread")) if storm else minf(float(m.get_meta(&"spread")) * sqrt(scale), 85.0)
		if m.emission_shape == ParticleProcessMaterial.EMISSION_SHAPE_BOX:
			m.emission_box_extents = (m.get_meta(&"box") as Vector3) * sqrt(scale)
		var k: float = float(m.get_meta(&"wind"))
		m.gravity = Vector3(w.x * k, m.gravity.y, w.y * k)
		p.amount_ratio = 0.0 if off else ratio
		if dur > 0.0:
			_pulses.append({"p": p, "t": 0.0, "dur": dur, "ratio": p.amount_ratio, "hz": prof.pulse_hz, "decay": prof.decay, "v": sqrt(scale)})
		else:
			p.restart()
		p.emitting = not off
	if prof.back_splash > 0.0 and shooter != Vector3.INF and pos.distance_to(shooter) < prof.back_range:
		spray(&"fan", pos, (shooter - pos).normalized(), scale * prof.back_splash)
	_trace_landings(prof, pos, dir, scale, dur)
	if storm and prof.glass > 0.0 and GameState.mech:
		var to: Vector3 = GameState.mech.global_position - pos
		if Vector2(to.x, to.z).length() < prof.area * sqrt(scale):  # under it: the glass keeps catching it
			for i: int in maxi(int(dur / 0.6), 1):
				get_tree().create_timer(prof.flight() + 0.6 * i, false).timeout.connect(Events.glass_splatter.emit.bind(&"blood", prof.glass))
			(GameState.mech as Mech).splash_blood(GameState.mech.global_position + Vector3.UP * 30.0, 1.2)
	var key := StringName("spray_" + String(id))
	spawned[key] = int(spawned.get(key, 0)) + 1
	return fx


## A pooled burst, or a new jet on `parent` (here when none) that stops
## after `dur` and goes once its last drops land.
func _spray_node(id: StringName, prof: SprayProfile, dur: float, parent: Node3D) -> Node3D:
	if dur > 0.0:
		var jet: Node3D = prof.build(_particle_mult, false)
		if parent:
			parent.add_child(jet)
		else:
			add_child(jet)
		var jid: int = jet.get_instance_id()  # an id, not the node: its parent may free it first
		get_tree().create_timer(dur, false).timeout.connect(func() -> void:
			var j := instance_from_id(jid) as Node3D
			if j:
				for c: Node in j.get_children():
					if c is GPUParticles3D:
						(c as GPUParticles3D).emitting = false)
		get_tree().create_timer(dur + float(jet.get_meta(&"life")) + 0.5, false).timeout.connect(func() -> void:
			var j := instance_from_id(jid) as Node3D
			if j:
				j.queue_free())
		return jet
	var key := StringName("spray_" + String(id))
	if not _pools.has(key):
		var nodes: Array[Node3D] = []
		for i: int in maxi(prof.pool, 1):
			var n: Node3D = prof.build(_particle_mult, true)
			add_child(n)
			nodes.append(n)
		_pools[key] = {"nodes": nodes, "next": 0}
	var pool: Dictionary = _pools[key]
	var nodes_p: Array = pool["nodes"]
	pool["next"] = (int(pool["next"]) + 1) % nodes_p.size()
	return nodes_p[(int(pool["next"]) + nodes_p.size() - 1) % nodes_p.size()] as Node3D


## Where a spray comes down (spec v2.3 8.2), traced on the CPU for the
## profile's `splats` sample drops, since GPU collisions report nothing back.
## Each lands when its drop would: a splat on the ground (baked into the stain
## layer when it leaves the decal pool), a pool in the lowest ground nearby
## for a big one, a streak running down a wall, blood on the mech and its glass.
func _trace_landings(prof: SprayProfile, from: Vector3, dir: Vector3, scale: float, dur: float) -> void:
	if prof.splats <= 0 or Settings.gore != Settings.Gore.FULL:
		return
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var g := Vector3(WeatherManager.wind.x * prof.wind, -prof.gravity, WeatherManager.wind.y * prof.wind)
	var v0: float = prof.speed() * sqrt(scale)
	var cone: float = deg_to_rad(minf(prof.spread * sqrt(scale), 85.0))
	var b: Basis = _basis_from_dir(dir)
	for i: int in prof.splats:
		var at: Vector3 = from
		var t: float = 0.0
		var hit: Dictionary = {}
		if prof.area > 0.0:  # a storm's drops fall straight from its disc
			var r: float = prof.area * sqrt(scale) * sqrt(rng.randf())
			var a: float = rng.randf() * TAU
			at += Vector3(cos(a) * r, prof.height, sin(a) * r)
			hit = _ray(at, at + Vector3.DOWN * (prof.height + 60.0), true)
			if not hit.is_empty():
				t = sqrt(2.0 * (at.y - (hit["position"] as Vector3).y) / maxf(prof.gravity, 0.1))
		else:
			var a: float = rng.randf() * TAU
			var c: float = rng.randf() * cone
			var vel: Vector3 = b * Vector3(sin(c) * cos(a), cos(c), sin(c) * sin(a)) * v0 * rng.randf_range(0.7, 1.0)
			while t < 8.0 and hit.is_empty():
				var nv: Vector3 = vel + g * LANDING_STEP
				nv -= nv.normalized() * minf(prof.drag * LANDING_STEP, nv.length())
				var nxt: Vector3 = at + (vel + nv) * 0.5 * LANDING_STEP
				hit = _ray(at, nxt, true)
				at = nxt
				vel = nv
				t += LANDING_STEP
		if not hit.is_empty():
			get_tree().create_timer(t + (rng.randf() * dur if dur > 0.0 else 0.0), false).timeout.connect(
				_spray_lands.bind(hit, prof.splat_size * scale, prof.glass, _landing_gen))


func _spray_lands(hit: Dictionary, size: float, glass: float, gen: int) -> void:
	if Settings.gore != Settings.Gore.FULL or gen != _landing_gen:  # cleared since: another map
		return
	var cid: int = int(hit.get("collider_id", 0))  # by id: the collider may be gone by now
	var col: Object = instance_from_id(cid) if is_instance_id_valid(cid) else null
	var pos: Vector3 = hit["position"]
	var n: Vector3 = hit["normal"]
	if col is Area3D and is_instance_valid(GameState.mech) \
			and (col as Node).get_meta(&"damage_target", null) == GameState.mech:
		(GameState.mech as Mech).splash_blood(pos, size * 0.25)
		if glass > 0.0:
			Events.glass_splatter.emit(&"blood", glass)
	elif absf(n.y) < 0.5:
		decal(&"streak", pos, n, size, Vector3.DOWN)  # runs down the wall
	elif size >= POOL_FROM:
		blood_pool(_low_point(pos, size * 0.5), size, 3.0)
	else:
		decal(&"blood", pos, n, size)


## The lowest ground within `r` of `pos`, rubble heightfields included:
## where blood pools.
func _low_point(pos: Vector3, r: float) -> Vector3:
	var best: Vector3 = pos
	for o: Vector3 in [Vector3(r, 0.0, 0.0), Vector3(-r, 0.0, 0.0), Vector3(0.0, 0.0, r), Vector3(0.0, 0.0, -r)]:
		var h: Dictionary = _ray(pos + o + Vector3.UP * 6.0, pos + o + Vector3.DOWN * 20.0)
		if not h.is_empty() and (h["position"] as Vector3).y < best.y - 0.2:
			best = h["position"]
	return best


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
	EffectLibrary.blow(p, WeatherManager.wind)
	parent.add_child(p)
	p.emitting = true
	var m := p.process_material as ParticleProcessMaterial
	if m.has_meta(&"rise") and not p.local_coords:  # smoke or fire off something that moves
		var on: Node = parent
		while on and not on is CharacterBody3D:
			on = on.get_parent()
		if on:
			m.inherit_velocity_ratio = float((EffectLibrary.CONTINUOUS[e] as Dictionary).get("carry", 1.0))
			_riders.append([p, on, Vector3.INF, Vector3.ZERO])
	if p.has_node(^"Light"):
		_jets.append([p, p.get_node(^"Light")])
	budget.add(EffectLibrary.category(e), p.amount * p.amount_ratio, duration, p)  # its owner's: counted, never refused
	spawned[e] = int(spawned.get(e, 0)) + 1
	if duration > 0.0:
		get_tree().create_timer(duration, false).timeout.connect(_stop_emitting.bind(p))
	if bool((EffectLibrary.CONTINUOUS[e] as Dictionary).get("pulse", false)):
		_pulses.append({"p": p, "t": 0.0, "dur": duration, "ratio": p.amount_ratio})
	else:
		p.set_meta(&"ratio", p.amount_ratio)  # thinned by distance (_lod_attached)
	return p


## A moving body parts the smoke, dust and flames around it: a box of `size`
## round `centre` (its own space) that pushes the harder the faster it moves.
func wake(body: CharacterBody3D, centre: Vector3, size: Vector3) -> void:
	var a := GPUParticlesAttractorBox3D.new()
	a.name = "Wake"
	a.position = centre
	a.size = size
	a.directionality = WAKE_ALONG
	a.visible = false
	body.add_child(a)
	_wakes.append(a)


## Gives what leaves moving things their speed. The engine takes an emitter's
## speed from how far it was moved since the last frame, which is nothing for
## what moves in physics steps and anything for a pooled one: this has the last
## word every frame.
func _ride(delta: float) -> void:
	for fx: Node3D in _riding.keys():
		var ride: Array = _riding[fx]
		if float(ride[1]) < RIDE_TIME:  # not in the frame it was let off in
			fx.global_position += (ride[0] as Vector3) * delta
		ride[1] = float(ride[1]) - delta
		if float(ride[1]) <= 0.0:
			_riding.erase(fx)
		for c: Node in fx.get_children():
			if c is GPUParticles3D:
				RenderingServer.particles_set_emitter_velocity((c as GPUParticles3D).get_base(), ride[0] as Vector3)
	for i: int in range(_riders.size() - 1, -1, -1):
		var r: Array = _riders[i]
		if not is_instance_valid(r[0]):
			_riders.remove_at(i)
			continue
		var p := r[0] as GPUParticles3D
		if not p.emitting:
			r[2] = Vector3.INF
			continue
		var at: Vector3 = p.global_position
		var step: Vector3 = at - (r[2] as Vector3)
		r[3] = (r[3] as Vector3).lerp(step / delta, minf(delta * 15.0, 1.0)) if step.length_squared() < JUMP * JUMP \
			else (r[1] as CharacterBody3D).velocity
		r[2] = at
		RenderingServer.particles_set_emitter_velocity(p.get_base(), r[3] as Vector3)
	for i: int in range(_wakes.size() - 1, -1, -1):
		if not is_instance_valid(_wakes[i]):
			_wakes.remove_at(i)
			continue
		var a: GPUParticlesAttractorBox3D = _wakes[i]
		var v: Vector3 = (a.get_parent() as CharacterBody3D).velocity
		a.visible = v.length_squared() > 9.0
		if a.visible:
			a.global_basis = ProjectileManager.facing(-v.normalized())  # its Z axis along the way it goes
			a.strength = -minf(v.length_squared() * WAKE, WAKE_MOST)


## Spec v2.3 7.2 distance LOD for attached emitters (fires, smoke columns):
## fewer cards the farther they are; and a wind that turns takes them along.
func _lod_attached(eye: Vector3) -> void:
	var turned: bool = not _wind.is_equal_approx(WeatherManager.wind)
	_wind = WeatherManager.wind
	for o: Object in budget.emitters():
		var p := o as GPUParticles3D
		if turned:
			EffectLibrary.blow(p, _wind)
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
		d.modulate = Color(0.88, 0.88, 0.88)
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
	size *= 1.0 + RAIN_SPREAD * clampf(WeatherManager.rain, 0.0, 1.0)  # on rain-wet ground it mixes and runs wider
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


func _ray(a: Vector3, b: Vector3, mech: bool = false) -> Dictionary:
	var world: World3D = get_viewport().get_world_3d()
	if world == null:
		return {}
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE
		| (Layers.MECH_HITBOX if mech else 0))
	q.collide_with_areas = mech
	return world.direct_space_state.intersect_ray(q)


## How much the light of what burns shows: by day the sun drowns most of it
## (TimeOfDayDef.street_light is how dark it is); the flash setting dims it.
func fire_light() -> float:
	return Settings.flash_intensity * lerpf(0.35, 1.0, WeatherManager.time_def().street_light)


func clear() -> void:
	_landing_gen += 1
	for effect: StringName in _pools:
		for n: Node3D in (_pools[effect]["nodes"] as Array):
			n.queue_free()
	_pools.clear()
	_riding.clear()
	_flashes.clear()
	_jets.clear()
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
	if delta > 0.0:
		_ride(delta)
	_light_clock -= delta
	if _light_clock <= 0.0 and cam:
		_light_clock = 0.1
		lights.update(cam.global_position, _flashes.size() + shot_lights
			+ _jets.reduce(func(n: int, j: Array) -> int: return n + int(is_instance_valid(j[1]) and (j[1] as Light3D).visible), 0))
		hazes.update(cam.global_position, 0)
		_lod_attached(cam.global_position)
	var i: int = _jets.size() - 1
	while i >= 0:
		if is_instance_valid(_jets[i][0]):  # it trembles, it does not flicker
			var l := _jets[i][1] as OmniLight3D
			var full: float = float(l.get_meta(&"energy")) * fire_light()
			l.light_energy = move_toward(l.light_energy, full * (0.88 + 0.08 * sin(_time * 23.0) + 0.04 * sin(_time * 61.0))
				if (_jets[i][0] as GPUParticles3D).emitting else 0.0, full * delta * 6.0)
			l.visible = l.light_energy > 0.0
		else:
			_jets.remove_at(i)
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
			var pressure: float = EffectLibrary.pulse_pressure(float(f["t"]), float(f["dur"]), float(f.get("hz", 1.2)), float(f.get("decay", 1.5)))
			p.amount_ratio = float(f["ratio"]) * maxf(pressure, 0.05)
			EffectLibrary.set_layer_velocity(p, float(f.get("v", 1.0)) * sqrt(maxf(pressure, 0.09)))  # speed by sqrt(pressure): reach goes with pressure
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
	for id: StringName in SprayProfile.IDS:
		var prof: SprayProfile = SprayProfile.get_profile(id)
		var fx: Node3D = _spray_node(id, prof, 0.5 if prof.duration > 0.0 else 0.0, null)
		fx.global_position = pos
		for c: Node in fx.get_children():
			if c is GPUParticles3D:
				(c as GPUParticles3D).restart()
				(c as GPUParticles3D).emitting = true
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
		_decal_textures[kind] = load(str(DECAL_PATHS[kind])) as Texture2D
	return _decal_textures[kind] as Texture2D


static func _basis_from_dir(dir: Vector3) -> Basis:
	var y: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	var ref: Vector3 = Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x: Vector3 = ref.cross(y).normalized()
	return Basis(x, y, x.cross(y))
