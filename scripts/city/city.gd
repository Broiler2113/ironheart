class_name City
extends Node3D
## The destructible district (spec 9): builds CityGenerator's plan (the
## landmark, the highway, props, traffic); a ChunkStreamer brings the
## buildings on the blocks (WorldGen, `gen`) and takes them away. It owns
## the debris pool and the fires, runs damaged buildings' structural-integrity passes in
## time slices (WorkScheduler queue "integrity"), and steps the world
## sims (spec v2 13.5-13.7): FireGrid spreads fire, SmokeGrid carries smoke,
## UtilityGraph decides which districts a blown substation darkens and how
## far a gas blast chains. Registered as GameState.city. In the free-roam
## world (spec v2 M12, build_streamed) there are no sims (fire, smoke and
## utilities stay null).

const LAYOUT_PATH: String = "res://data/city/city_layout.tres"
const FOG_CAP: int = 6
const FOG_TIME: float = 9.0
var layout: CityLayout = null
## The biome (null: the plain city) and what BiomeGen placed for it.
var biome: BiomeDef = null
var features: Dictionary = {}
## The map's blocks and streets: what the arena's ChunkStreamer builds from.
var gen: WorldGen = null
var debris: DebrisPool = null
var buildings: Array[Building] = []  ## the special ones and those streamed in
var map := CityMap.new()  ## their footprints, for the TACTICAL screen
var props: Array[Prop] = []  ## prop_field.props
var prop_field: PropField = null
## The dressing (spec v2.3 4.2) of the streamed chunks.
var scatter: ScatterField = null
var lamps: StreetLamps = null  ## the street lamps of the streamed chunks
var occupants: Occupants = null  ## the people in the buildings
var ambient: AmbientLife = null  ## the traffic and crowds round the player
var plan: Dictionary = {}
var city_seed: int = 0
## Buildings shorter than this are LOW_BUILDINGS (the mech's wading height).
var low_height: float = 0.0
## Milliseconds the last frame's integrity passes took (debug overlay).
var integrity_ms: float = 0.0
var integrity_frame: int = -1  ## the physics frame integrity_ms is from

var fire: FireGrid = null
var smoke: SmokeGrid = null
var utilities: UtilityGraph = null
var shockwaves: ShockwaveManager = null

var _pending: Array[Building] = []
var _sim_clock: float = 0.0
var _smoke_clock: float = 0.0
var _smoke_live: bool = false
var _lit := PackedInt32Array()  ## fire cells that caught, not shown yet
var _to_heat: Array = []  ## buildings the fire has yet to be looked for under
var _hot := Rect2()  ## what burns
var _heat_dt: float = 0.0  ## s since the last round began
var _heat_for: float = 0.0  ## and how long this one heats
var _node_prop: Dictionary = {}  ## utility node -> Prop
var _districts := PackedInt64Array()  ## the blocks (ids) in the order of their nodes
var _dark: Dictionary = {}  ## block id -> true once its power is out
var _fogs: Array[FogVolume] = []
var _fires: Array[Fire] = []
var _rng := RandomNumberGenerator.new()


## `half`: half the map's side (m; 0: the WorldLayout's); `p_seed` 0: the layout's own.
func build(p_layout: CityLayout = null, p_biome: BiomeDef = null, half: float = 0.0, p_seed: int = 0) -> void:
	biome = p_biome
	_base(BiomeGen.layout(biome, p_layout if p_layout else load(LAYOUT_PATH) as CityLayout) if biome else p_layout)
	city_seed = p_seed if p_seed != 0 else layout.layout_seed
	layout = layout.for_seed(city_seed)
	_rng.seed = city_seed + 2
	gen = WorldGen.new(load(StreamWorld.WORLD_PATH) as WorldLayout, layout, city_seed, half, biome)
	plan = CityGenerator.plan(gen, biome)
	features = plan["features"]
	_build_props()
	_build_ambient()
	_build_occupants()
	_build_sims()
	for spec: Dictionary in plan["buildings"]:
		var b := Building.new()
		b.name = "Building%d" % buildings.size()
		b.mirrored = (spec["archetype"] as BuildingArchetype).kit != &"dam"  # its foot stands under the water: it would hide what that mirrors
		add_child(b)
		b.setup(spec, layout, self)
		join(b)
	Events.power_failure.connect(_on_power_failure)
	Events.hazard_triggered.connect(_on_hazard)
	Events.building_destroyed.connect(_on_building_destroyed)
	Events.phase_changed.connect(_on_phase_changed)
	set_physics_process(false)


## Takes a building in: one of its own, or one a ChunkStreamer brings.
func join(b: Building) -> void:
	buildings.append(b)
	map.add(b)
	if fire:
		fire.set_fuel(b.outline(), layout.fuel_building)
	if _dark.has(b.block):
		b.set_lights(false)


## Lets go of a building a ChunkStreamer takes away.
func leave(b: Building) -> void:
	buildings.erase(b)
	map.remove(b)


## A city whose buildings a ChunkStreamer brings and takes away: the debris
## pool, the integrity slicing and the street lamps only.
func build_streamed(p_layout: CityLayout, p_seed: int) -> void:
	_base(p_layout)
	TreeKit.mesh(&"city")  # loaded here, not with the first park to stream in
	city_seed = p_seed
	_rng.seed = city_seed + 2
	_build_occupants()
	set_process(false)
	set_physics_process(false)


## What only breaking things shows waits in the tree for a moment, empty: the
## graphics card prepares it behind the loading screen, not at the first hit.
func warm() -> void:
	debris.holes.dress()
	var all := Node3D.new()
	add_child(all)
	for kit: String in BuildingArchetype.KIT_ALBEDO:
		var w := Wreckage.new()
		w.setup(kit, Vector3(5.0, 3.0, 5.0), AABB(), {} as Dictionary[StringName, Variant])
		all.add_child(w)
		w.warm()
		if kit == "apartments":
			w._batch("office", 0, FractureSet.piece(kit, "office", 0))
	MeshUtil.add(BiomeWorld.piece("heap"), Building._rubble_material(), all)
	for l: DebrisPool.Look in debris.looks:
		MeshUtil.add(l.mesh, l.mat, all)
	for m: Mesh in ambient.remains.meshes + ambient.remains.far_meshes if ambient else []:
		all.add_child(StreetRemains.instances(m, 1, AABB()))
	get_tree().create_timer(0.5, false).timeout.connect(all.queue_free)


func _base(p_layout: CityLayout) -> void:
	Building.prewarm()
	layout = p_layout if p_layout else load(LAYOUT_PATH) as CityLayout
	low_height = (load(Mech.STATS_PATH) as MechStats).low_building_height
	debris = DebrisPool.new()
	debris.name = "Debris"
	add_child(debris)
	debris.setup(Settings.quality_preset().debris_cap - DebrisPool.PART_RESERVE, layout)
	shockwaves = ShockwaveManager.new()
	shockwaves.name = "Shockwaves"
	add_child(shockwaves)
	shockwaves.setup(self)
	scatter = ScatterField.new()
	scatter.name = "Scatter"
	scatter.biome = biome.id if biome else &"city"
	add_child(scatter)
	prop_field = PropField.new()
	prop_field.name = "Props"
	add_child(prop_field)
	props = prop_field.props
	lamps = StreetLamps.new()
	lamps.name = "Lamps"
	add_child(lamps)
	lamps.setup(self)


func _build_occupants() -> void:
	occupants = Occupants.new()
	occupants.name = "Occupants"
	add_child(occupants)
	occupants.setup(self)


func _build_ambient() -> void:
	if layout.ambient == null:
		return
	ambient = AmbientLife.new()
	ambient.name = "Ambient"
	add_child(ambient)
	ambient.setup(gen.streets, layout.ambient, city_seed + 11, (biome.traffic if biome else 1.0) * Settings.quality_preset().ambient_life,
		gen.zone_at(Vector2.ZERO).pad >= 0)
	for p: Prop in props:
		if p.stats.kind == PropStats.Kind.CAR:
			ambient.sim.park(_xz(p.position), p.rotation_y, p.variant)


func _build_props() -> void:
	var by_kind: Dictionary = {}
	for st: PropStats in layout.props:
		by_kind[st.kind] = st
	for spec: Dictionary in plan["props"]:
		var st: PropStats = by_kind.get(spec["kind"]) as PropStats
		if st == null:
			continue
		prop_field.add(st, self, Color.WHITE, int(spec["seed"]), spec["pos"] as Vector3, float(spec["rot"]))
	prop_field.build()


func _build_sims() -> void:
	var bounds := Rect2(-layout.half_size, -layout.half_size, layout.half_size * 2.0, layout.half_size * 2.0).grow(40.0)
	fire = FireGrid.new()
	fire.setup(bounds.position, bounds.size, layout.fire_cell, layout, city_seed + 3)
	fire.fuel.fill(layout.fuel_ground)
	fire.moisture.fill(clampf(WeatherManager.moisture, 0.0, 1.0))
	for block: StreetPlan.Block in plan["blocks"]:
		if block.park or block.zone.pad < 0:
			fire.set_fuel(block.poly, layout.fuel_park)
	fire.wind = WeatherManager.wind
	smoke = SmokeGrid.new()
	smoke.setup(bounds.position, bounds.size, layout.smoke_cell, layout.smoke_keep)
	smoke.wind = WeatherManager.wind
	var subs := PackedVector2Array()
	var gas := PackedVector2Array()
	var sub_props: Array[Prop] = []
	var gas_props: Array[Prop] = []
	for p: Prop in props:
		if p.stats.kind == PropStats.Kind.TRANSFORMER:
			subs.append(_xz(p.position))
			sub_props.append(p)
		elif p.stats.kind == PropStats.Kind.FUEL_TANK or p.stats.kind == PropStats.Kind.PUMP:
			gas.append(_xz(p.position))
			gas_props.append(p)
	var districts := PackedVector2Array()
	for block: StreetPlan.Block in plan["blocks"]:
		districts.append(block.centre)
		_districts.append(block.id)
	utilities = UtilityGraph.build(Vector2(bounds.position.x, 0.0), subs, districts, gas, layout.substation_range)
	# build() adds the plant, the substations, the districts, then the gas
	# main's root and the gas nodes, each in the order given.
	for k: int in sub_props.size():
		_node_prop[1 + k] = sub_props[k]
	var gas0: int = 2 + subs.size() + districts.size()
	for k: int in gas_props.size():
		_node_prop[gas0 + k] = gas_props[k]


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"city.process", probe_t0)


func _probed_process(delta: float) -> void:
	_sim_clock += delta
	_smoke_clock += delta
	# Fire and smoke step on different frames (spec v2.3 2.6: spread the work).
	if _sim_clock >= layout.fire_tick:
		_fire_step(_sim_clock)
		_sim_clock = 0.0
	elif _smoke_live and _smoke_clock >= layout.fire_tick:
		var probe_t0: int = PerfProbe.start()
		smoke.wind = WeatherManager.wind
		smoke.step(_smoke_clock)
		PerfProbe.stop(&"city.smoke_step", probe_t0)
		_smoke_clock = 0.0
		_smoke_live = not fire.burning.is_empty() or smoke.active_count() > 0
	elif not _smoke_live:
		_smoke_clock = 0.0  # no catch-up step when smoke comes back
	if not _to_heat.is_empty():
		_heat()
	while not _lit.is_empty():  # one new fire a frame
		var i: int = _lit[-1]
		_lit.resize(_lit.size() - 1)
		var at: Vector2 = fire.center(i)
		if fire.fuel[i] > 0.0 and not _fire_near(at, layout.fire_cell * 2.5):
			_add_fire(at, layout.fire_cell * 2.0, fire.fuel[i] / maxf(layout.fire_burn_rate, 0.001))
			break


func _fire_step(dt: float) -> void:
	fire.wind = WeatherManager.wind
	fire.spread_rate = layout.fire_spread_rate * WeatherManager.fire_spread_mult()
	var probe_t0: int = PerfProbe.start()
	var lit: PackedInt32Array = fire.step(dt)
	PerfProbe.stop(&"city.fire_grid", probe_t0)
	_lit.append_array(lit)
	for i: int in fire.burning:
		smoke.add(fire.center(i), layout.smoke_per_fire)
		_smoke_live = true
	_heat_dt += dt
	if not fire.burning.is_empty() and _to_heat.is_empty():
		_hot = Rect2(fire.center(fire.burning[0]), Vector2.ZERO)
		for i: int in fire.burning:
			_hot = _hot.expand(fire.center(i))
		_to_heat.assign(buildings)
		_heat_for = _heat_dt
		_heat_dt = 0.0
	elif fire.burning.is_empty():
		_heat_dt = 0.0


## Spec v2.3 6.2: fire weakens the steel of what stands in it, some buildings
## a frame until all have been looked at.
func _heat() -> void:
	var probe_t0: int = PerfProbe.start()
	for k: int in mini(ceili(buildings.size() / 12.0), _to_heat.size()):
		var b: Variant = _to_heat.pop_back()  # untyped: it may have been streamed out
		if not is_instance_valid(b):
			continue
		var fp: Vector2 = (b as Building).footprint_size()
		if _hot.grow(layout.fire_cell + maxf(fp.x, fp.y) * 0.75).has_point(_xz((b as Building).global_position)):
			(b as Building).burn_from(fire, _heat_for)
	PerfProbe.stop(&"city.burn", probe_t0)


func _fire_near(at: Vector2, reach: float) -> bool:
	for f: Variant in _fires:
		if _alive(f) and _xz((f as Fire).global_position).distance_to(at) < reach:
			return true
	return false


## Smoke between two world points (density x metres): lock-on reads it.
func smoke_between(a: Vector3, b: Vector3) -> float:
	return smoke.along(_xz(a), _xz(b)) if _smoke_live else 0.0


## Raises smoke at `pos` (smoke shells).
func add_smoke(pos: Vector3, amount: float) -> void:
	smoke.add(_xz(pos), amount)
	_smoke_live = true


## What a prop or a storage tank holds goes off (spec v2 9.4), standing on `on`;
## `src` is who the blast is not meant for.
func blow_up(stats: PropStats, on: Vector3, src: Node3D) -> void:
	var at: Vector3 = on + Vector3.UP * stats.size.y * 0.5
	var big: bool = stats.blast_radius >= 15.0
	if stats.blast_type == DamageInfo.Type.SHOCK:
		VfxManager.spawn(&"electric_arcs", at, Vector3.UP, 3.0)
		VfxManager.spawn(&"explosion", at, Vector3.UP, 1.2)
	else:
		VfxManager.spawn(&"explosion_large" if big else &"explosion", at, Vector3.UP, clampf(stats.blast_radius / 12.0, 0.6, 2.5))
	VfxManager.decal(&"scorch", on, Vector3.UP, stats.blast_radius * 0.7)
	if ImpactDirector:
		ImpactDirector.trigger(&"explosion", &"gas_blast" if big else &"explosion_medium", at, Vector3.UP,
			maxf(stats.blast_damage, 400.0), &"building", src)
	Events.hazard_triggered.emit(StringName((PropStats.Kind.keys()[stats.kind] as String).to_lower()), at)
	AudioManager.play_world_delayed(&"hazard_explosion", at)
	var info := DamageInfo.make(stats.blast_damage, stats.blast_type, at, Vector3.UP, src)
	info.poise = stats.blast_poise
	Combat.explode(get_world_3d().direct_space_state, at, stats.blast_radius, info,
		Layers.MECH_HITBOX | Layers.MONSTER_HITBOX | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS)
	if stats.fire_time > 0.0:
		start_fire(on, stats.fire_radius, stats.fire_time)
		# Spec 6.1 tanks: what was inside spills and burns where it runs.
		VfxManager.ground_stain(&"burnt", on, stats.fire_radius * 2.2)
	if stats.blackout_radius > 0.0:
		Events.power_failure.emit(at, stats.blackout_radius)


## Starts a fire (the oldest goes out when max_fires burn already); the
## ground under it catches in the fire automaton, which spreads it on.
func start_fire(pos: Vector3, radius: float, time: float) -> void:
	if GameState.biome and GameState.biome.surface(_xz(pos)) > -INF:
		return  # nothing burns on water
	for o: Vector2 in [Vector2.ZERO, Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, -1.0)]:
		if fire:
			fire.ignite(_xz(pos) + o * radius * 0.7)
	_add_fire(_xz(pos), radius, time)


func _add_fire(at: Vector2, radius: float, time: float) -> void:
	if prop_field:  # spec 6.5: what stands in a fire chars; trees burn through
		for p: Prop in prop_field.in_ring(Vector3(at.x, 0.0, at.y), 0.0, radius):
			p.scorch()
	_fires = _fires.filter(_alive)
	while _fires.size() >= layout.max_fires:
		_fires.pop_front().queue_free()
	var f := Fire.new()
	f.radius = radius
	f.life = time
	f.dps = layout.fire_dps
	f.position = to_local(Vector3(at.x, 0.0, at.y))  # placed before _ready, which looks for neighbours' smoke
	add_child(f)
	_fires.append(f)


func fires() -> Array[Fire]:
	return _fires.filter(_alive)


## Burnt-out fires are freed: a typed lambda parameter rejects them.
static func _alive(f: Variant) -> bool:
	return is_instance_valid(f) and not (f as Node).is_queued_for_deletion()


func fire_count() -> int:
	return fires().size()


## A blown substation: every district the grid no longer reaches goes dark,
## and the street lamps round it.
func _on_power_failure(pos: Vector3, _radius: float) -> void:
	var n: int = utilities.nearest(UtilityGraph.Kind.SUBSTATION, _xz(pos))
	if n < 0:
		return
	var first: int = utilities.kinds.find(UtilityGraph.Kind.DISTRICT)
	for d: int in utilities.cut_node(n):
		var block: int = _districts[d - first]
		_dark[block] = true
	lamps.black_out(_xz((_node_prop[n] as Prop).position))
	for b: Building in buildings:
		if _dark.has(b.block):
			b.set_lights(false)


## Blasts raise smoke; a gas node going off sets off the next ones along
## its mains.
func _on_hazard(kind: StringName, at: Vector3) -> void:
	smoke.add(_xz(at), layout.smoke_per_blast)
	_smoke_live = true
	if kind != &"fuel_tank" and kind != &"pump":
		return
	for m: int in utilities.gas_chain(utilities.nearest(UtilityGraph.Kind.GAS, _xz(at)), layout.gas_chain_hops):
		var p: Prop = _node_prop.get(m) as Prop
		if p and not p.broken:
			get_tree().create_timer(layout.gas_chain_delay, false).timeout.connect(p.detonate)


## Rubble fires (spec 9.4: fires on collapsed buildings).
func _on_building_destroyed(node: Node) -> void:
	var b := node as Building
	if b and b.get_parent() == self and _rng.randf() < layout.collapse_fire_chance:
		var f: Vector2 = b.footprint_size() * 0.3
		start_fire(b.to_global(Vector3(_rng.randf_range(-f.x, f.x), 0.0, _rng.randf_range(-f.y, f.y))), layout.collapse_fire_radius, layout.collapse_fire_time)


## Phase 2: fires break out at the foot of random standing buildings.
func _on_phase_changed(_old: int, new_phase: int) -> void:
	if new_phase != 2:
		return
	var up: Array[Building] = buildings.filter(func(b: Building) -> bool: return not b.destroyed)
	for i: int in mini(layout.phase_fires, up.size()):
		var b: Building = up.pop_at(_rng.randi() % up.size())
		var half: Vector2 = b.footprint_size() * 0.5 + Vector2(3.0, 3.0)
		var side: float = 1.0 if _rng.randf() < 0.5 else -1.0
		var along: float = _rng.randf_range(-1.0, 1.0)
		var local := Vector3(half.x * side, 0.0, half.y * along) if _rng.randf() < 0.5 else Vector3(half.x * along, 0.0, half.y * side)
		start_fire(b.to_global(local), layout.phase_fire_radius, layout.phase_fire_time)


func queue_integrity(b: Building) -> void:
	if not _pending.has(b):
		_pending.append(b)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(_delta)
	PerfProbe.stop(&"city.physics_process", probe_t0)


func _probed_physics_process(_delta: float) -> void:
	var start: int = Time.get_ticks_usec()
	while not _pending.is_empty() and WorkScheduler.allow(&"integrity"):
		var t0: int = Time.get_ticks_usec()
		var b: Variant = _pending.pop_front()  # untyped: a streamed building may be freed while queued
		if is_instance_valid(b):
			(b as Building).run_integrity()
		WorkScheduler.charge(&"integrity", Time.get_ticks_usec() - t0)
		if is_instance_valid(b) and (b as Building).solved:
			break  # its results next frame
	integrity_ms = float(Time.get_ticks_usec() - start) / 1000.0
	integrity_frame = Engine.get_physics_frames()
	if _pending.is_empty():
		set_physics_process(false)


func tallest() -> Building:
	var best: Building = null
	for b: Building in buildings:
		if best == null or b.height() > best.height():
			best = b
	return best


func standing() -> int:
	var n: int = 0
	for b: Building in buildings:
		if not b.destroyed:
			n += 1
	return n


## A burst of volumetric dust where a section lands (when the quality tier
## has volumetric fog). It swells and thins out over FOG_TIME.
func fog_burst(at: Vector3, size: float) -> void:
	if smoke:
		smoke.add(_xz(at), layout.smoke_per_collapse)
		_smoke_live = true
	if not Settings.quality_preset().volumetric_fog or _fogs.size() >= FOG_CAP:
		return
	var fog := FogVolume.new()
	fog.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	fog.size = Vector3(size * 2.5, size * 1.2, size * 2.5)
	var mat := FogMaterial.new()
	mat.density = 0.4
	mat.albedo = Color(0.66, 0.6, 0.54)
	fog.material = mat
	add_child(fog)
	fog.global_position = at + Vector3(0.0, size * 0.4, 0.0)
	_fogs.append(fog)
	var tw: Tween = fog.create_tween()
	tw.tween_property(fog, ^"size", fog.size * 2.2, FOG_TIME)
	tw.parallel().tween_property(mat, ^"density", 0.0, FOG_TIME)
	tw.tween_callback(_fog_done.bind(fog))


func _fog_done(fog: FogVolume) -> void:
	_fogs.erase(fog)
	fog.queue_free()


# --- debug ------------------------------------------------------------------------

## F8: drops twice the debris cap on the mech (the pool recycles the oldest).
func debug_debris_storm() -> void:
	var c: Vector3 = GameState.mech.global_position if GameState.mech else Vector3.ZERO
	for i: int in debris.cap * 2:
		var p: Vector3 = c + Vector3(_rng.randf_range(-50.0, 50.0), _rng.randf_range(35.0, 80.0), _rng.randf_range(-70.0, -20.0))
		debris.spawn(p, Vector3.ONE * _rng.randf_range(1.0, 4.0), Vector3(0.0, -8.0, 0.0))


## DebugOverlay --capture-setup hook: "storm" drops an F8 debris storm;
## "decals" scatters more marks in front of the mech than the decal pool
## holds (the oldest bake into ground stains); "rubble" looks down on the
## storm's heap from 35 m up behind the mech.
func debug_capture_setup(setup: String) -> void:
	if setup.split(",").has("storm"):
		debug_debris_storm()
	if setup.split(",").has("rubble"):
		var c: Vector3 = GameState.mech.global_position if GameState.mech else Vector3.ZERO
		var cam := Camera3D.new()
		cam.far = 3000.0
		add_child(cam)
		cam.look_at_from_position(c + Vector3(30.0, 35.0, 10.0), c + Vector3(0.0, 0.0, -50.0))
		cam.make_current()
	if setup.split(",").has("collapse"):
		_debug_collapse(false)
	if setup.split(",").has("shatter"):
		_debug_collapse(true)
	if setup.split(",").has("sprays"):  # spec v2.3 8.5 review: every spray kind on the monster, a storm beside it
		var mon := GameState.monster as Monster
		if mon:
			mon.ai.frozen = true
			await get_tree().create_timer(0.3).timeout  # once the skipped intro has placed it
			var k: float = mon.spray_scale()
			var top: Vector3 = mon.global_position + Vector3.UP * mon.stats.height * 0.6
			var b: Basis = mon.global_basis.orthonormalized()  # the body is scaled
			var side: Vector3 = b.x
			top -= b.z * (mon.stats.body_radius + 3.0)  # on the front of the body, not inside it
			mon.blood.open(&"core", mon, top + side * 8.0, side - b.z * 0.5 + Vector3.UP * 0.5, 5.0 * k)
			VfxManager.spray(&"curtain", top, (Vector3.UP - b.z).normalized(), k)
			VfxManager.spray(&"exit", top - side * 6.0, (-side - b.z * 0.5).normalized(), 2.0 * k)
			VfxManager.spray(&"strands", top + Vector3.UP * 6.0, Vector3.UP, 2.0 * k)
			VfxManager.spray(&"chunk_shower", top - side * 10.0, Vector3.UP, k)
			VfxManager.spray(&"mist", top, Vector3.UP, 2.0 * k)
			VfxManager.spray(&"blood_storm", top, Vector3.UP, k)
			var cam := Camera3D.new()
			cam.far = 3000.0
			add_child(cam)
			cam.look_at_from_position(mon.global_position - b.z * 130.0 + side * 30.0 + Vector3.UP * 25.0, top + side * 20.0)
			cam.make_current()
	if setup.split(",").has("effects"):  # spec v2.3 S7 review: fires, an explosion, sparks
		var c: Vector3 = GameState.mech.global_position if GameState.mech else Vector3.ZERO
		var at := Vector3(c.x - 45.0, 0.0, c.z - 45.0)
		for o: Vector3 in [Vector3(-14.0, 0.0, 6.0), Vector3(16.0, 0.0, -10.0)]:
			start_fire(at + o, 6.0, 60.0)
		VfxManager.spawn(&"explosion_large", at + Vector3(0.0, 4.0, -6.0), Vector3.UP, 1.5)
		VfxManager.spawn(&"sparks", at + Vector3(-6.0, 3.0, 4.0), Vector3.UP, 2.0)
		var cam := Camera3D.new()
		cam.far = 3000.0
		add_child(cam)
		cam.look_at_from_position(at + Vector3(-45.0, 22.0, 35.0), at + Vector3(0.0, 8.0, 0.0))
		cam.make_current()
	if setup.split(",").has("decals"):
		var c: Vector3 = GameState.mech.global_position if GameState.mech else Vector3.ZERO
		var kinds: Array[StringName] = [&"scorch", &"blood", &"acid", &"crack"]
		for i: int in VfxManager.decal_capacity() + 60:
			var p := Vector3(c.x + _rng.randf_range(-40.0, 40.0), 0.0, c.z + _rng.randf_range(-90.0, -25.0))
			VfxManager.decal(kinds[i % kinds.size()], p, Vector3.UP, _rng.randf_range(5.0, 12.0))


## Capture "collapse" (spec v2.3 S4 review): the nearest concrete block of
## five floors or more loses its ground columns on one side; a camera 90 m
## off watches the progressive collapse. "shatter": the landmark loses all
## of them (its landed sections cut into Voronoi shards).
func _debug_collapse(hero: bool) -> void:
	var c: Vector3 = GameState.mech.global_position if GameState.mech else Vector3.ZERO
	var best: Building = null
	for b: Building in buildings:
		var fits: bool = b.archetype.hero_shards > 0 if hero else \
			b.archetype.structure and b.archetype.structure.rebar and b.grid.ny >= 5 and b.archetype.kind == BuildingArchetype.Kind.TOWER
		if fits and (best == null or b.global_position.distance_to(c) < best.global_position.distance_to(c)):
			best = b
	if best == null:
		return
	var g: BuildingGrid = best.grid
	for i: int in g.size():
		if g.type[i] == BuildingGrid.Cell.COLUMN and g.coords(i).y == 0 and (hero or g.coords(i).x >= g.nx - 2):
			Combat.hit(best, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, best.to_global(g.center(i)), Vector3.FORWARD, null))
	var cam := Camera3D.new()
	cam.far = 3000.0
	add_child(cam)
	var mid: Vector3 = best.global_position + Vector3(0.0, best.height() * (0.15 if hero else 0.4), 0.0)
	var off: float = 1.4 if hero else 1.0
	cam.look_at_from_position(mid + (best.global_basis.x * 70.0 + best.global_basis.z * 55.0) * off + Vector3(0.0, 10.0, 0.0), mid)
	cam.make_current()


func debug_lines() -> PackedStringArray:
	var out := PackedStringArray([
		"city seed %d  buildings %d/%d standing  debris %d/%d  fires %d  integrity %.2f ms  queue %d" % [
			city_seed, standing(), buildings.size(), debris.active_count(), debris.cap, fire_count(), integrity_ms, _pending.size()]])
	for b: Building in buildings:
		if b.is_busy():
			out.append("  " + b.debug_line())
	return out
