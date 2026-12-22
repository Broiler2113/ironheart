class_name City
extends Node3D
## The destructible district (spec 9): builds CityGenerator's plan (blocks,
## parks, rubble walls at the edge, buildings, props), owns the debris pool
## and the fires, runs damaged buildings' structural-integrity passes in
## time slices (WorkScheduler queue "integrity"), and steps the world
## sims (spec v2 13.5-13.7): FireGrid spreads fire, SmokeGrid carries smoke,
## UtilityGraph decides which districts a blown substation darkens and how
## far a gas blast chains. Registered as GameState.city. In a streamed
## world (spec v2 M12, build_streamed) a ChunkStreamer adds and removes the
## buildings and there are no sims yet (fire, smoke and utilities stay null).

const LAYOUT_PATH: String = "res://data/city/city_layout.tres"
const FOG_CAP: int = 6
const FOG_TIME: float = 9.0
const SIDEWALK := Color(0.33, 0.32, 0.31)
const GRASS := Color(0.2, 0.27, 0.13)
const EDGE_ROCK := Color(0.3, 0.27, 0.24)
const CAR_PAINTS: Array[Color] = [Color(0.6, 0.08, 0.06), Color(0.1, 0.2, 0.45), Color(0.85, 0.85, 0.82),
	Color(0.08, 0.08, 0.09), Color(0.55, 0.56, 0.58), Color(0.8, 0.6, 0.1), Color(0.15, 0.3, 0.18)]
const PROP_COLORS: Dictionary = {
	PropStats.Kind.LAMP: Color(0.22, 0.23, 0.25), PropStats.Kind.TREE: Color(0.2, 0.32, 0.12),
	PropStats.Kind.FUEL_TANK: Color(0.85, 0.84, 0.8), PropStats.Kind.PUMP: Color(0.75, 0.1, 0.08),
	PropStats.Kind.CANOPY: Color(0.82, 0.8, 0.76), PropStats.Kind.SHOP: Color(0.7, 0.62, 0.5),
	PropStats.Kind.TRANSFORMER: Color(0.38, 0.42, 0.38)}

var layout: CityLayout = null
## The biome (null: the plain city) and what BiomeGen placed for it.
var biome: BiomeDef = null
var features: Dictionary = {}
var debris: DebrisPool = null
var buildings: Array[Building] = []
var props: Array[Prop] = []  ## prop_field.props
var prop_field: PropField = null
## The dressing (spec v2.3 4.2): the core's and the streamed chunks'.
var scatter: ScatterField = null
var ambient: AmbientLife = null  ## the core's traffic and crowds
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
var _node_prop: Dictionary = {}  ## utility node -> Prop
var _district_nodes: Dictionary = {}  ## district node -> Array (Buildings, lamp Props)
var _fogs: Array[FogVolume] = []
var _fires: Array[Fire] = []
var _rng := RandomNumberGenerator.new()


func build(p_layout: CityLayout = null, p_biome: BiomeDef = null) -> void:
	biome = p_biome
	_base(BiomeGen.layout(biome, p_layout if p_layout else load(LAYOUT_PATH) as CityLayout) if biome else p_layout)
	city_seed = RunRng.stream(&"map").randi() if layout.randomise else layout.layout_seed
	_rng.seed = city_seed + 2
	plan = CityGenerator.plan(layout, city_seed)
	if biome:
		features = BiomeGen.plan(biome, layout, plan, city_seed)
	_build_ground_cover()
	# Arena builds paint a 360-degree HorizonWorld past the city. A hard
	# rubble rectangle at the playable half extent reads as the map ending,
	# especially in natural biomes, so only standalone city builds keep it.
	if biome == null:
		_build_edge()
	for spec: Dictionary in plan["buildings"]:
		var b := Building.new()
		b.name = "Building%d" % buildings.size()
		add_child(b)
		b.setup(spec, layout, self)
		buildings.append(b)
	_build_props()
	_build_scatter()
	_build_ambient()
	_build_sims()
	Events.power_failure.connect(_on_power_failure)
	Events.hazard_triggered.connect(_on_hazard)
	Events.building_destroyed.connect(_on_building_destroyed)
	Events.phase_changed.connect(_on_phase_changed)
	set_physics_process(false)


## A city whose buildings a ChunkStreamer brings and takes away: the debris
## pool and the integrity slicing only.
func build_streamed(p_layout: CityLayout, p_seed: int) -> void:
	_base(p_layout)
	city_seed = p_seed
	_rng.seed = city_seed + 2
	set_process(false)
	set_physics_process(false)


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
	ScatterField.request(biome.density if biome and not biome.density.is_empty() else layout.scatter)


## The core's dressing (ScatterGen per block, the biome's `density` or the
## district's `scatter`), blocks placed in parallel.
func _build_ambient() -> void:
	var blocks: Array[Rect2] = plan["blocks"]
	if layout.ambient == null or blocks.is_empty():
		return
	ambient = AmbientLife.new()
	ambient.name = "Ambient"
	add_child(ambient)
	ambient.setup(blocks, layout.street_width, layout.ambient, city_seed + 11, Settings.quality_preset().ambient_life)


func _build_scatter() -> void:
	var defs: Array[ScatterDef] = biome.density if biome and not biome.density.is_empty() else layout.scatter
	if defs.is_empty():
		return
	var blocks: Array[Rect2] = plan["blocks"]
	var parks: Array[Rect2] = plan["parks"]
	var specs: Array = plan["buildings"]
	var outs: Array = []
	outs.resize(blocks.size())
	var cell: float = layout.cell_size
	var seed_base: int = city_seed
	var task: int = WorkerThreadPool.add_group_task(func(i: int) -> void:
		var r: Rect2 = blocks[i]
		var on: Array = []
		for sp: Dictionary in specs:
			var p: Vector3 = sp["pos"]
			if r.has_point(Vector2(p.x, p.z)) and (sp["archetype"] as BuildingArchetype).kind == BuildingArchetype.Kind.TOWER:
				on.append(sp)
		var o: Dictionary = {}
		ScatterGen.block(o, defs, r, parks.has(r), on, cell, hash([seed_base, r.position]), ScatterGen.density_map(seed_base))
		outs[i] = o, blocks.size(), -1, true, "scatter")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var placed: Dictionary = {}
	for o: Dictionary in outs:
		for d: ScatterDef in o:
			placed[d] = (placed.get(d, PackedFloat32Array()) as PackedFloat32Array) + (o[d] as PackedFloat32Array)
	scatter.add_core(placed)


func _build_props() -> void:
	var by_kind: Dictionary = {}
	for st: PropStats in layout.props:
		by_kind[st.kind] = st
	prop_field = PropField.new()
	prop_field.name = "Props"
	add_child(prop_field)
	props = prop_field.props
	for spec: Dictionary in plan["props"]:
		var st: PropStats = by_kind.get(spec["kind"]) as PropStats
		if st == null:
			continue
		var c: Color = PROP_COLORS.get(st.kind, Color.WHITE) as Color
		if st.kind == PropStats.Kind.TREE:
			c = snowed(WeatherManager.season_def().foliage, 0.5)
		if st.kind == PropStats.Kind.CAR:
			c = CAR_PAINTS[int(spec["seed"]) % CAR_PAINTS.size()]
		prop_field.add(st, self, c, int(spec["seed"]), spec["pos"] as Vector3, float(spec["rot"]))
	prop_field.build()


func _build_sims() -> void:
	var bounds := Rect2(-layout.half_size, -layout.half_size, layout.half_size * 2.0, layout.half_size * 2.0).grow(40.0)
	fire = FireGrid.new()
	fire.setup(bounds.position, bounds.size, layout.fire_cell, layout, city_seed + 3)
	fire.fuel.fill(layout.fuel_street)
	fire.moisture.fill(clampf(WeatherManager.moisture, 0.0, 1.0))
	for r: Rect2 in plan["blocks"]:
		fire.set_fuel(r, layout.fuel_block)
	for r: Rect2 in plan["parks"]:
		fire.set_fuel(r, layout.fuel_park)
	for b: Building in buildings:
		fire.set_fuel(_footprint(b), layout.fuel_building)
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
	for r: Rect2 in plan["blocks"]:
		districts.append(r.get_center())
	utilities = UtilityGraph.build(Vector2(bounds.position.x, 0.0), subs, districts, gas, layout.substation_range)
	# build() adds the plant, the substations, the districts, then the gas
	# main's root and the gas nodes, each in the order given.
	for k: int in sub_props.size():
		_node_prop[1 + k] = sub_props[k]
	var gas0: int = 2 + subs.size() + districts.size()
	for k: int in gas_props.size():
		_node_prop[gas0 + k] = gas_props[k]
	for d: int in districts.size():
		_district_nodes[1 + subs.size() + d] = []
	for b: Building in buildings:
		(_district_nodes[utilities.nearest(UtilityGraph.Kind.DISTRICT, _xz(b.position))] as Array).append(b)
	for p: Prop in props:
		if p.stats.kind == PropStats.Kind.LAMP:
			(_district_nodes[utilities.nearest(UtilityGraph.Kind.DISTRICT, _xz(p.position))] as Array).append(p)


## A ground colour under the season's snow cover (`share` of it for trees).
static func snowed(c: Color, share: float = 1.0) -> Color:
	return c.lerp(Color(0.86, 0.88, 0.92), WeatherManager.season_def().snow_cover * share)


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


## A building's ground rect on the map (axis-aligned around its rotation).
func _footprint(b: Building) -> Rect2:
	var half: Vector2 = b.footprint_size() * 0.5
	var r := Rect2(_xz(b.to_global(Vector3(-half.x, 0.0, -half.y))), Vector2.ZERO)
	for c: Vector3 in [Vector3(half.x, 0.0, -half.y), Vector3(-half.x, 0.0, half.y), Vector3(half.x, 0.0, half.y)]:
		r = r.expand(_xz(b.to_global(c)))
	return r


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


func _fire_step(dt: float) -> void:
	fire.wind = WeatherManager.wind
	fire.spread_rate = layout.fire_spread_rate * WeatherManager.fire_spread_mult()
	var probe_t0: int = PerfProbe.start()
	var lit: PackedInt32Array = fire.step(dt)
	PerfProbe.stop(&"city.fire_grid", probe_t0)
	for i: int in lit:
		var at: Vector2 = fire.center(i)
		if not _fire_near(at, layout.fire_cell * 2.5):
			_add_fire(at, layout.fire_cell * 2.0, fire.fuel[i] / maxf(layout.fire_burn_rate, 0.001))
	for i: int in fire.burning:
		smoke.add(fire.center(i), layout.smoke_per_fire)
		_smoke_live = true
	if not fire.burning.is_empty():
		var hot := Rect2(fire.center(fire.burning[0]), Vector2.ZERO)
		for i: int in fire.burning:
			hot = hot.expand(fire.center(i))
		probe_t0 = PerfProbe.start()
		for b: Building in buildings:  # spec v2.3 6.2: fire-weakened steel
			var fp: Vector2 = b.footprint_size()
			if hot.grow(layout.fire_cell + maxf(fp.x, fp.y) * 0.75).has_point(_xz(b.global_position)):
				b.burn_from(fire, dt)
		PerfProbe.stop(&"city.burn", probe_t0)


func _fire_near(at: Vector2, reach: float) -> bool:
	for f: Fire in fires():
		if _xz(f.global_position).distance_to(at) < reach:
			return true
	return false


## Smoke between two world points (density x metres): lock-on reads it.
func smoke_between(a: Vector3, b: Vector3) -> float:
	return smoke.along(_xz(a), _xz(b)) if _smoke_live else 0.0


## Raises smoke at `pos` (smoke shells).
func add_smoke(pos: Vector3, amount: float) -> void:
	smoke.add(_xz(pos), amount)
	_smoke_live = true


## Starts a fire (the oldest goes out when max_fires burn already); the
## ground under it catches in the fire automaton, which spreads it on.
func start_fire(pos: Vector3, radius: float, time: float) -> void:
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


## A blown substation: every district the grid no longer reaches goes dark
## (windows and street lamps).
func _on_power_failure(pos: Vector3, _radius: float) -> void:
	var n: int = utilities.nearest(UtilityGraph.Kind.SUBSTATION, _xz(pos))
	if n < 0:
		return
	for d: int in utilities.cut_node(n):
		for node: Object in _district_nodes[d] as Array:
			if node is Building:
				(node as Building).set_lights(false)
			elif node is Prop:
				(node as Prop).set_lit(false)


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


# --- static scenery -------------------------------------------------------------

## Sidewalk slabs under every block, grass on the parks.
func _build_ground_cover() -> void:
	var rects: Array = []
	for r: Rect2 in plan["blocks"]:
		rects.append([r, 0.25, snowed(SIDEWALK)])
	for r: Rect2 in plan["parks"]:
		var grass: Color = WeatherManager.season_def().foliage.darkened(0.3)
		rects.append([r.grow(-4.0), 0.4, snowed(grass.lerp(biome.ground, biome.park_tint) if biome else grass)])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = rects.size()
	for i: int in rects.size():
		var r: Rect2 = rects[i][0]
		var h: float = rects[i][1]
		var c: Vector2 = r.get_center()
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(r.size.x, h, r.size.y)), Vector3(c.x, h * 0.5, c.y)))
		mm.set_instance_color(i, rects[i][2] as Color)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GroundCover"
	mmi.multimesh = mm
	var ground_slug: String = "hangar_concrete_floor"
	if biome != null:
		match biome.id:
			&"forest":
				ground_slug = "sparse_grass"
			&"desert":
				ground_slug = "sand_01"
			&"tundra":
				ground_slug = "snow_02"
			&"volcanic":
				ground_slug = "volcanic_rock_tiles"
			&"swamp":
				ground_slug = "brown_mud_02"
			&"mountains", &"dam":
				ground_slug = "rock_face_03"
	mmi.material_override = MeshUtil.pbr_mat(ground_slug, Color(1.25, 1.25, 1.25), 0.94, 0.0, 0.14, true, true)
	add_child(mmi)


## Collapsed rubble walls just inside the arena bounds (the barrier the
## mech stops at), steep enough to read as impassable.
func _build_edge() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = city_seed + 1
	var xf: Array[Transform3D] = []
	var reach: float = layout.half_size + 4.0
	for side: int in 4:
		var along: float = -reach
		while along < reach:
			var w: float = rng.randf_range(30.0, 60.0)
			var size := Vector3(w, rng.randf_range(14.0, 38.0), rng.randf_range(22.0, 34.0))
			var p := Vector3(along + w * 0.5, 0.0, reach + size.z * 0.25)
			var t := Transform3D(Basis(Vector3.UP, rng.randf_range(-0.15, 0.15)).scaled(size), Vector3.ZERO)
			xf.append(Transform3D(Basis(Vector3.UP, PI * 0.5 * float(side)), Vector3.ZERO) * Transform3D(t.basis, p))
			along += w * 0.7
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Building.frustum_mesh(Building.frustum_points(Vector2(0.5, 0.5), Vector2(0.18, 0.12), 1.0))
	mm.instance_count = xf.size()
	for i: int in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "EdgeRubble"
	mmi.multimesh = mm
	var edge_tint: Color = snowed(biome.edge if biome else EDGE_ROCK, 0.5).lerp(Color.WHITE, 0.35)
	var edge_slug: String = "volcanic_rock_tiles" if biome != null and biome.id == &"volcanic" else ("snow_02" if biome != null and biome.id == &"tundra" else "rock_face_03")
	mmi.material_override = MeshUtil.pbr_mat(edge_slug, edge_tint, 0.98, 0.0, 0.10, true, false)
	add_child(mmi)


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
			VfxManager.spray(&"arterial", top + side * 8.0, (side - b.z * 0.5 + Vector3.UP * 0.5).normalized(), k, mon)
			VfxManager.spray(&"curtain", top, (Vector3.UP - b.z).normalized(), k)
			VfxManager.spray(&"exit", top - side * 6.0, (-side - b.z * 0.5).normalized(), 2.0 * k)
			VfxManager.spray(&"strands", top + Vector3.UP * 6.0, Vector3.UP, 2.0 * k)
			VfxManager.spray(&"chunk_shower", top - side * 10.0, Vector3.UP, k)
			VfxManager.spray(&"mist", top, Vector3.UP, 2.0 * k)
			VfxManager.spray(&"blood_storm", mon.global_position + side * 60.0, Vector3.DOWN, k)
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
