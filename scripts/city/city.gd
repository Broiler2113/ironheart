class_name City
extends Node3D
## The destructible district (spec 9): builds CityGenerator's plan (blocks,
## parks, rubble walls at the edge, buildings), owns the debris pool, and
## runs damaged buildings' structural-integrity passes in time slices
## (integrity_budget_ms per physics frame). Registered as GameState.city.

const LAYOUT_PATH: String = "res://data/city/city_layout.tres"
const FOG_CAP: int = 6
const FOG_TIME: float = 9.0
const SIDEWALK := Color(0.33, 0.32, 0.31)
const GRASS := Color(0.2, 0.27, 0.13)
const EDGE_ROCK := Color(0.3, 0.27, 0.24)

var layout: CityLayout = null
var debris: DebrisPool = null
var buildings: Array[Building] = []
var plan: Dictionary = {}
var city_seed: int = 0
## Buildings shorter than this are LOW_BUILDINGS (the mech's wading height).
var low_height: float = 0.0
## Milliseconds the last frame's integrity passes took (debug overlay).
var integrity_ms: float = 0.0

var _pending: Array[Building] = []
var _fogs: Array[FogVolume] = []


func build(p_layout: CityLayout = null) -> void:
	layout = p_layout if p_layout else load(LAYOUT_PATH) as CityLayout
	city_seed = randi() if layout.randomise else layout.layout_seed
	low_height = (load(Mech.STATS_PATH) as MechStats).low_building_height
	debris = DebrisPool.new()
	debris.name = "Debris"
	add_child(debris)
	debris.setup(Settings.quality_preset().debris_cap, layout)
	plan = CityGenerator.plan(layout, city_seed)
	_build_ground_cover()
	_build_edge()
	for spec: Dictionary in plan["buildings"]:
		var b := Building.new()
		b.name = "Building%d" % buildings.size()
		add_child(b)
		b.setup(spec, layout, self)
		buildings.append(b)
	set_physics_process(false)


func queue_integrity(b: Building) -> void:
	if not _pending.has(b):
		_pending.append(b)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	var start: int = Time.get_ticks_usec()
	var budget: float = layout.integrity_budget_ms * 1000.0
	while not _pending.is_empty():
		var b: Building = _pending.pop_front()
		if is_instance_valid(b):
			b.run_integrity()
		if float(Time.get_ticks_usec() - start) >= budget:
			break
	integrity_ms = float(Time.get_ticks_usec() - start) / 1000.0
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
		rects.append([r, 0.25, SIDEWALK])
	for r: Rect2 in plan["parks"]:
		rects.append([r.grow(-4.0), 0.4, GRASS])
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
	var mat := MeshUtil.mat(Color.WHITE, 0.95)
	mat.vertex_color_use_as_albedo = true
	mmi.material_override = mat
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
	mmi.material_override = MeshUtil.mat(EDGE_ROCK, 1.0)
	add_child(mmi)


# --- debug ------------------------------------------------------------------------

## F8: drops twice the debris cap on the mech (the pool recycles the oldest).
func debug_debris_storm() -> void:
	var c: Vector3 = GameState.mech.global_position if GameState.mech else Vector3.ZERO
	for i: int in debris.cap * 2:
		var p: Vector3 = c + Vector3(randf_range(-50.0, 50.0), randf_range(35.0, 80.0), randf_range(-70.0, -20.0))
		debris.spawn(p, Vector3.ONE * randf_range(1.0, 4.0), Vector3(0.0, -8.0, 0.0))


func debug_lines() -> PackedStringArray:
	var out := PackedStringArray([
		"city seed %d  buildings %d/%d standing  debris %d/%d  integrity %.2f ms  queue %d" % [
			city_seed, standing(), buildings.size(), debris.active_count(), debris.cap, integrity_ms, _pending.size()]])
	for b: Building in buildings:
		if b.is_busy():
			out.append("  " + b.debug_line())
	return out
