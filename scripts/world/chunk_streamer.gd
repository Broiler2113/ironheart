class_name ChunkStreamer
extends Node3D
## Streams the large city around a focus point (spec v2 12.1, 12.4). Chunk
## data comes from WorldGen on the WorkerThreadPool and stays in memory once
## made (data first): a damaged building whose chunk unloads leaves a
## BuildingGrid record that is put back when it loads again. Rings by
## distance: NEAR chunks get real Building nodes (physics, destruction) in
## `city`; FAR chunks their blocks and streets and one merged box mesh
## (HLOD), which stays on for the near ones in the mirror alone (MirrorView);
## beyond far_radius nothing. Scene work goes in small steps, at most
## commit_budget_ms of them a frame (`load_now`: all at once). Sits, like `city`, under a node at
## -WorldOrigin.offset, so both use map coordinates.

enum Ring { NONE, FAR, NEAR }


class Chunk:
	var key := Vector2i.ZERO
	var data: Dictionary = {}  ## WorldGen.generate(); {} until made
	var arrays: Dictionary = {}  ## WorldGen.arrays()
	var task: int = -1
	var want: int = Ring.NONE
	var ring: int = Ring.NONE  ## what is on screen once its work is done
	var dirty: bool = false
	var land: MeshInstance3D = null  ## its block slabs and streets
	var hlod: MeshInstance3D = null
	var hlod_stale: bool = false
	var buildings: Array = []  ## per data building: Building or null
	var built: int = 0  ## buildings made, in order
	var prepared: Array = []  ## per data building: Building prepared off-thread, not yet added
	var records: Dictionary = {}  ## building index -> Building.record()
	var tops: Dictionary = {}  ## building index -> standing height (m) for the HLOD
	var scatter_ring: int = Ring.NONE  ## the ring its dressing is shown for


var gen: WorldGen = null
var world: WorldLayout = null
var city: City = null
var chunks: Dictionary = {}  ## Vector2i -> Chunk
## Main-thread loading work in the last frame and the most in one frame (µs).
var commit_usec: int = 0
var commit_usec_peak: int = 0
## The slowest single step (µs) and what it was, for tuning.
var step_usec_peak: int = 0
var step_peak_what: String = ""
var _did: String = ""  ## what the last step did
var _hlod_material: ShaderMaterial = null
var _focus := Vector2.ZERO
var _ahead := Vector2.ZERO
var _extra: Array[Vector2] = []  ## more points that keep chunks near (the monster)
var _tasks: int = 0


func setup(p_gen: WorldGen, p_city: City) -> void:
	gen = p_gen
	world = gen.world
	city = p_city
	_hlod_material = hlod_material()
	city.debris.chunk_size = world.chunk_size
	city.debris.bounds_half = gen.map_half
	Events.building_destroyed.connect(_on_building_destroyed)
	Building.prewarm()
	Ground.pads()
	Ground.streets(city.biome.id if city.biome else &"city")
	for z: ZoneDef in ([gen.zone_override] if gen.zone_override else [world.centre, world.downtown, world.suburbs, world.industrial]):
		ScatterField.request(z.scatter)


## What far building boxes wear (WorldGen.Pieces.box).
static func hlod_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/hlod_facade.gdshader")
	m.set_shader_parameter(&"facades", load("res://assets/models/city/hlod_facades.png"))
	m.set_shader_parameter(&"kits", float(BuildingArchetype.KIT_ALBEDO.size() + BuildingArchetype.ROOFS))
	m.set_shader_parameter(&"snow_albedo", load("res://assets/textures/materials/snow_02_albedo.jpg"))
	return m


## The point to stream around (map metres on x/z) and how it moves: chunks
## near where it will be in prefetch_time load early. Chunks near any of
## `extra` (the monster) are near too.
func set_focus(focus: Vector2, velocity: Vector2 = Vector2.ZERO, extra: Array[Vector2] = []) -> void:
	_focus = focus
	_ahead = focus + velocity * world.prefetch_time
	_extra = extra
	for c: Chunk in chunks.values():
		_want(c, ring_for(c.key))
	_add_around(focus, world.far_radius)
	for p: Vector2 in extra:
		_add_around(p, world.near_radius)


## Chunk records for the map's chunks within `radius` of `p` that want a ring.
func _add_around(p: Vector2, radius: float) -> void:
	var reach: int = ceili(radius / world.chunk_size) + 1
	var at: Vector2i = gen.chunk_of(p)
	var lo: Vector2i = gen.chunk_of(-Vector2.ONE * gen.map_half)
	var hi: Vector2i = gen.chunk_of(Vector2.ONE * (gen.map_half - 0.01))
	for z: int in range(maxi(at.y - reach, lo.y), mini(at.y + reach, hi.y) + 1):
		for x: int in range(maxi(at.x - reach, lo.x), mini(at.x + reach, hi.x) + 1):
			var key := Vector2i(x, z)
			if chunks.has(key):
				continue
			var want: int = ring_for(key)
			if want != Ring.NONE:
				var c := Chunk.new()
				c.key = key
				chunks[key] = c
				_want(c, want)


func ring_for(key: Vector2i) -> int:
	var r: Rect2 = gen.chunk_rect(key)
	var d: float = _distance(r, _focus)
	if d < world.near_radius or _distance(r, _ahead) < world.near_radius:
		return Ring.NEAR
	for p: Vector2 in _extra:
		if _distance(r, p) < world.near_radius:
			return Ring.NEAR
	return Ring.FAR if d < world.far_radius else Ring.NONE


## Every chunk that should have real buildings has them.
func near_ready() -> bool:
	for c: Chunk in chunks.values():
		if c.want == Ring.NEAR and (c.dirty or c.data.is_empty()):
			return false
	return true


## How close to `p` a chunk that should have real buildings still lacks
## them (INF when none does): the sprint test's measure of keeping up.
func unready_distance(p: Vector2) -> float:
	var d: float = INF
	for c: Chunk in chunks.values():
		if c.want == Ring.NEAR and (c.dirty or c.data.is_empty()):
			d = minf(d, _distance(gen.chunk_rect(c.key), p))
	return d


static func _distance(r: Rect2, p: Vector2) -> float:
	return p.clamp(r.position, r.end).distance_to(p)


func _want(c: Chunk, want: int) -> void:
	if c.want != want or c.ring != want:
		c.want = want
		c.dirty = true


## Nothing generating and nothing left to put in or take out.
func idle() -> bool:
	return _tasks == 0 and chunks.values().all(func(c: Chunk) -> bool: return not c.dirty)


func shown(key: Vector2i) -> int:
	var c: Chunk = chunks.get(key)
	return c.ring if c and not c.dirty else Ring.NONE


func _process(_delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(_delta)
	PerfProbe.stop(&"chunk_streamer.process", probe_t0)


func _probed_process(_delta: float) -> void:
	commit_usec = _work(int(world.commit_budget_ms * 1000.0))
	commit_usec_peak = maxi(commit_usec_peak, commit_usec)


## Loads what the focus wants while a loading screen is up: the near ring
## whatever it takes, the far one within `most` seconds.
func load_now(most: float) -> void:
	var start: int = Time.get_ticks_msec()
	while not near_ready() or (not idle() and float(Time.get_ticks_msec() - start) < most * 1000.0):
		if _work(50000) < 1000:
			OS.delay_msec(1)  # the workers are at it


## Scene work, nearest chunk first, until `budget` µs are up; returns what it took.
func _work(budget: int) -> int:
	var start: int = Time.get_ticks_usec()
	_poll()
	var cs: float = world.chunk_size
	var half_cs: float = cs * 0.5
	var fx: float = _focus.x
	var fz: float = _focus.y
	var steps: int = 0
	while steps == 0 or Time.get_ticks_usec() - start < budget:
		var best_c: Chunk = null
		var best_d: float = INF
		var fallen: Chunk = null
		for c: Chunk in chunks.values():
			if not c.dirty or c.task >= 0 or c.data.is_empty():
				if c.hlod_stale and not c.dirty and c.ring == Ring.NEAR:
					fallen = c
				continue
			if c.want != Ring.NEAR and c.buildings.any(func(b: Building) -> bool: return b != null and b.is_busy()):
				continue  # what is in the air has to land first: a record only keeps what lies
			var dx: float = float(c.key.x) * cs + half_cs - fx
			var dz: float = float(c.key.y) * cs + half_cs - fz
			var d: float = dx * dx + dz * dz
			if d < best_d:
				best_d = d
				best_c = c
		if best_c == null:
			if fallen:
				_make_hlod(fallen)
			break
		while steps == 0 or Time.get_ticks_usec() - start < budget:
			var t: int = Time.get_ticks_usec()
			var built: int = best_c.built
			var more: bool = _step(best_c)
			steps += 1
			if Time.get_ticks_usec() - t > step_usec_peak:
				step_usec_peak = Time.get_ticks_usec() - t
				step_peak_what = "%s %s, want %d built %d/%d" % [_did, best_c.key, best_c.want, built, best_c.buildings.size()]
				if best_c.built > built:
					var sp: Dictionary = best_c.data["buildings"][built]
					step_peak_what += " (%s %dx%dx%d)" % [(sp["archetype"] as BuildingArchetype).resource_path.get_file().get_basename(), sp["nx"], sp["ny"], sp["nz"]]
			if best_c.task >= 0:
				break  # waiting on its buildings' prep
			if not more:
				best_c.dirty = false
				if (best_c.ring == Ring.NEAR) != (best_c.want == Ring.NEAR):
					_persist(best_c.key, best_c.want == Ring.NEAR)
				best_c.ring = best_c.want
				break
	return Time.get_ticks_usec() - start


## Spec v2.3 5.5: a chunk's rubble and stains unpack when it comes into the
## near ring and pack when it leaves, exactly as they were.
func _persist(key: Vector2i, near: bool) -> void:
	if near:
		city.debris.stream_in(key)
		VfxManager.stains.stream_in(key)
	else:
		city.debris.stream_out(key)
		VfxManager.stains.stream_out(key)


## Pending work finishes before the streamer goes (at quit the pool stops
## running script tasks and a later wait never returns), and buildings
## prepared but never added are freed.
func _exit_tree() -> void:
	for c: Chunk in chunks.values():
		if c.task >= 0:
			WorkerThreadPool.wait_for_task_completion(c.task)
			c.task = -1
			_tasks -= 1
		_discard_prepared(c)


## Collects finished generations and starts new ones, nearest first.
func _poll() -> void:
	var waiting: Array[Chunk] = []
	for c: Chunk in chunks.values():
		if c.task >= 0 and WorkerThreadPool.is_task_completed(c.task):
			WorkerThreadPool.wait_for_task_completion(c.task)
			c.task = -1
			_tasks -= 1
			c.buildings.resize((c.data["buildings"] as Array).size())
		elif c.task < 0 and c.data.is_empty() and c.want != Ring.NONE:
			waiting.append(c)
	waiting.sort_custom(func(a: Chunk, b: Chunk) -> bool:
		return _distance(gen.chunk_rect(a.key), _focus) < _distance(gen.chunk_rect(b.key), _focus))
	for c: Chunk in waiting:
		if _tasks >= world.max_tasks:
			break
		_tasks += 1
		c.task = WorkerThreadPool.add_task(_generate.bind(c), false, "chunk")


## On a worker: the chunk's data and meshes, data last (the main thread
## only reads them once the task is done).
func _generate(c: Chunk) -> void:
	var d: Dictionary = gen.generate(c.key)
	c.arrays = gen.arrays(d)
	c.arrays["scatter"] = gen.scatter(d)
	c.data = d


## One piece of scene work towards what the chunk wants; false when it is
## there.
func _step(c: Chunk) -> bool:
	if c.want != Ring.NEAR:
		_discard_prepared(c)
	if c.want == Ring.NONE:
		_did = "drop"
		if _drop_building(c):
			return true
		_did = "hide"
		if c.scatter_ring != Ring.NONE:
			_show_scatter(c, Ring.NONE)
			return true
		if c.land or c.hlod:
			for m: MeshInstance3D in [c.land, c.hlod]:
				if m:
					m.queue_free()
			c.land = null
			c.hlod = null
			city.lamps.drop(c.key)
			return true
		return false
	_did = "land"
	if c.land == null:
		c.land = _mesh([[c.arrays["pads"], Ground.pads()], [c.arrays["streets"], Ground.streets(city.biome.id if city.biome else &"city")]],
			"Land%d_%d" % [c.key.x, c.key.y])
		return true
	_did = "lamps"
	if city.lamps.step(c.key, c.data["lamps"], c.want == Ring.NEAR):
		return true
	# Its dressing goes into the city's field a kind a step, the first time.
	var kinds: Dictionary = c.arrays.get("scatter", {})
	if not kinds.is_empty():
		var d: ScatterDef = kinds.keys()[0]
		_did = "scatter " + String(d.id)
		city.scatter.add_chunk(c.key, d, kinds[d] as Array)
		kinds.erase(d)
		return true
	_did = "ring"
	if c.scatter_ring != c.want:
		_show_scatter(c, c.want)
		return true
	if c.want == Ring.FAR:
		_did = "hlod stale" if c.hlod_stale else "hlod"
		if c.hlod == null or c.hlod_stale:
			_make_hlod(c)
			return true
		if c.hlod.layers & Layers.RENDER_WORLD == 0:
			c.hlod.layers |= Layers.RENDER_WORLD
			return true
		_did = "drop"
		return _drop_building(c)
	# NEAR: buildings in, then the HLOD goes, but for the mirror's.
	if c.built < c.buildings.size():
		_did = "build"
		if c.prepared.is_empty():
			_prepare(c)
		else:
			_build_next(c)
		return true
	_did = "mirror"
	if c.hlod == null or c.hlod_stale:
		_make_hlod(c)
		return true
	if c.hlod.layers != Layers.RENDER_MIRROR:
		c.hlod.layers = Layers.RENDER_MIRROR
		return true
	return false


func _show_scatter(c: Chunk, ring: int) -> void:
	city.scatter.set_ring(c.key, ring, world.near_radius)
	c.scatter_ring = ring


## `surfaces`: [mesh arrays, material] each; empty ones are left out.
func _mesh(surfaces: Array, label: String) -> MeshInstance3D:
	var am := ArrayMesh.new()
	for s: Array in surfaces:
		if not (s[0] as Array).is_empty():
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s[0] as Array)
			am.surface_set_material(am.get_surface_count() - 1, s[1] as Material)
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = am
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _make_hlod(c: Chunk) -> void:
	if c.hlod:
		c.hlod.queue_free()
		c.hlod = null
	var a: Array = gen.hlod(c.data, c.tops) if c.hlod_stale else c.arrays["hlod"] as Array
	c.hlod_stale = false
	c.hlod = _mesh([[a, _hlod_material]], "Hlod%d_%d" % [c.key.x, c.key.y])
	c.hlod.layers = Layers.RENDER_MIRROR if c.want == Ring.NEAR else Layers.RENDER_WORLD | Layers.RENDER_MIRROR


## Starts a worker task preparing the chunk's buildings still to make
## (grid, buffers, collision boxes: Building.prepare), damage records put back.
func _prepare(c: Chunk) -> void:
	var specs: Array = []
	c.prepared.resize(c.buildings.size())
	for i: int in range(c.built, c.buildings.size()):
		if c.records.has(i) and float(c.tops.get(i, 1.0)) <= 0.0 and not (c.records[i] as Dictionary).has("wreck"):
			continue  # nothing left of it
		var spec: Dictionary = c.data["buildings"][i]
		if c.records.has(i):
			spec = spec.duplicate()
			spec["record"] = c.records[i]
		var b := Building.new()
		c.prepared[i] = b
		specs.append([b, spec])
	_tasks += 1
	c.task = WorkerThreadPool.add_task(_prepare_all.bind(specs, city.layout.cell_size), false, "buildings")


static func _prepare_all(specs: Array, width: float) -> void:
	for pair: Array in specs:
		(pair[0] as Building).prepare(pair[1] as Dictionary, width)


func _build_next(c: Chunk) -> void:
	var i: int = c.built
	c.built += 1
	var b: Building = c.prepared[i]
	if b == null:
		return
	c.prepared[i] = null
	b.name = "B%d_%d_%d" % [c.key.x, c.key.y, i]
	city.add_child(b)
	b.setup(c.data["buildings"][i] as Dictionary, city.layout, city)
	city.join(b)
	c.buildings[i] = b


func _discard_prepared(c: Chunk) -> void:
	for b: Variant in c.prepared:
		if b != null:
			(b as Building).free()
	c.prepared = []


## A near building fell: the mirror's boxes show it (`_work`).
func _on_building_destroyed(b: Node) -> void:
	for c: Chunk in chunks.values():
		var i: int = c.buildings.find(b)
		if i >= 0:
			c.tops[i] = _standing((b as Building).grid)
			c.hlod_stale = true
			return


## How high (m) what is left of a building reaches.
static func _standing(g: BuildingGrid) -> float:
	var top: int = -1
	for k: int in g.size():
		if g.is_alive(k):
			top = maxi(top, g.coords(k).y)
	return float(top + 1) * g.cell.y


## Takes the last made building away, keeping its damage. False when none.
func _drop_building(c: Chunk) -> bool:
	while c.built > 0:
		c.built -= 1
		var i: int = c.built
		var b: Building = c.buildings[i]
		c.buildings[i] = null
		if b == null:
			continue
		var g: BuildingGrid = b.grid
		var hurt: bool = b.burst_count() > 0
		for k: int in g.size():
			if g.hp[k] < g.max_hp[k] or (g.max_hp[k] > 0.0 and not g.is_alive(k)):
				hurt = true
				break
		if hurt:
			c.records[i] = b.record()
			c.tops[i] = _standing(g)
			c.hlod_stale = true
		city.leave(b)
		b.queue_free()
		return true
	return false
