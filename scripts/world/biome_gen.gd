class_name BiomeGen
extends RefCounted
## A biome's generator hooks (spec v2 12.2), pure: the same biome, generator
## and seed give the same features. `layout` applies the biome's overrides
## to the district layout; `plan` takes blocks of the fight core for the
## biome's features, keeps `WorldGen` from building or strewing on them, and
## returns: {"peaks": [{rect, height}], "slabs": [{pos, normal}],
## "lakes": [Rect2], "vents": [Vector2], "mud": [{pos: Vector2, radius}],
## "props" and "buildings": CityGenerator specs of the pipelines and the
## dam}.

## Where the mech, the monster and the contract sites stand (x, z): no
## mud this close to them.
const KEEP: Array[Vector2] = [Vector2(0.0, 170.0), Vector2(0.0, -60.0), Vector2(0.0, 250.0)]
const KEEP_RADIUS: float = 40.0
## Pipelines stay off the central boulevard, and this far (m) from each
## other and the highway.
const PIPE_MIN_X: float = 90.0
const PIPE_APART: float = 40.0
const PIPE_ROOM: float = 4.0  ## m kept open to each side
## Sides (m) of what takes a block's middle.
const PEAK := Vector2(56.0, 90.0)
const LAKE := Vector2(50.0, 85.0)
const POND_EDGE: float = 4.0  ## lawn between a city's pond and the pavement (m)
const VENT: float = 56.0
## The dam: its centre line and half length (m).
const DAM_Z: float = -270.0
const DAM_HALF: float = 150.0
## The reservoir behind it: its water, from the dam's back, and how high that
## stands; the middles of the peaks that hold it, the first two against the
## dam's ends, how far (m) those are off them at most, their sides and heights.
const RESERVOIR := Rect2(-180.0, -640.0, 360.0, 352.5)
const FULL: float = 44.0
const RIM: Array[Vector2] = [Vector2(-162.0, -275.0), Vector2(162.0, -275.0), Vector2(-186.0, -330.0), Vector2(186.0, -330.0),
	Vector2(-188.0, -385.0), Vector2(188.0, -385.0), Vector2(-188.0, -440.0), Vector2(188.0, -440.0), Vector2(-188.0, -495.0), Vector2(188.0, -495.0),
	Vector2(-183.0, -550.0), Vector2(183.0, -550.0), Vector2(-156.0, -605.0), Vector2(156.0, -605.0),
	Vector2(-105.0, -638.0), Vector2(-52.0, -648.0), Vector2(0.0, -650.0), Vector2(52.0, -648.0), Vector2(105.0, -638.0)]
const RIM_OFF: float = 4.0
const RIM_WIDE := Vector2(98.0, 116.0)
const RIM_HIGH := Vector2(64.0, 86.0)


static func layout(def: BiomeDef, base: CityLayout) -> CityLayout:
	var l := base.duplicate() as CityLayout
	for k: StringName in def.layout:
		l.set(k, def.layout[k])
	return l


## `blocks`: the core's.
static func plan(def: BiomeDef, gen: WorldGen, blocks: Array[StreetPlan.Block]) -> Dictionary:
	var l: CityLayout = gen.city
	var r := RandomNumberGenerator.new()
	r.seed = hash([gen.map_seed, def.id])
	var peaks: Array[Dictionary] = []
	if def.dam:
		_keep(gen, RESERVOIR)
		gen.streets.barred = Rect2(RESERVOIR.position, Vector2(RESERVOIR.size.x, DAM_Z + 8.0 - RESERVOIR.position.y))  # into the dam's front
		for at: Vector2 in RIM:
			var wide: float = r.randf_range(RIM_WIDE.x, RIM_WIDE.y)
			var rim := Rect2(at + Vector2(r.randf_range(-RIM_OFF, RIM_OFF), r.randf_range(-RIM_OFF, RIM_OFF)) - Vector2.ONE * wide * 0.5, Vector2.ONE * wide)
			_keep(gen, rim)
			peaks.append({"rect": rim, "height": r.randf_range(RIM_HIGH.x, RIM_HIGH.y)})
	var free: Array[StreetPlan.Block] = blocks.filter(func(b: StreetPlan.Block) -> bool:
		return not gen.clear.any(func(rc: Rect2) -> bool: return rc.intersects(b.square(PEAK.y))))
	for i: int in range(free.size() - 1, 0, -1):  # seeded Fisher-Yates
		var j: int = r.randi_range(0, i)
		var t: StreetPlan.Block = free[i]
		free[i] = free[j]
		free[j] = t
	# Peaks take the outermost blocks: canyon walls and passes.
	var outer: Array[StreetPlan.Block] = free.duplicate()
	outer.sort_custom(func(a: StreetPlan.Block, b: StreetPlan.Block) -> bool: return absf(a.centre.x) > absf(b.centre.x))
	var slabs: Array[Dictionary] = []
	for b: StreetPlan.Block in outer.slice(0, def.peaks):
		var rc: Rect2 = _take(gen, b, r.randf_range(PEAK.x, PEAK.y))
		var h: float = r.randf_range(def.peak_height.x, def.peak_height.y)
		peaks.append({"rect": rc, "height": h})
		free.erase(b)
		for k: int in def.slabs:
			slabs.append(_slab(rc, h, def.peak_top, r))
	var lakes: Array[Rect2] = []
	if gen.zone_override == null and def.lakes > 0:
		lakes.append(_pond(gen))
	else:
		for b: StreetPlan.Block in free.slice(0, def.lakes):
			lakes.append(_take(gen, b, r.randf_range(LAKE.x, LAKE.y)))
	var vents: Array[Vector2] = []
	for b: StreetPlan.Block in free.slice(def.lakes, def.lakes + def.vents):
		vents.append(_take(gen, b, VENT).get_center())
	var mud: Array[Dictionary] = []
	var tries: int = 0
	while mud.size() < def.mud and tries < def.mud * 20:
		tries += 1
		var p := Vector2(r.randf_range(-l.half_size, l.half_size), r.randf_range(-l.half_size, l.half_size)) * 0.9
		if KEEP.all(func(k: Vector2) -> bool: return k.distance_to(p) > KEEP_RADIUS):
			mud.append({"pos": p, "radius": r.randf_range(def.mud_radius.x, def.mud_radius.y)})
	var props: Array[Dictionary] = []
	var lines: Array[float] = [l.highway_x if l.highway else INF]
	while lines.size() <= def.pipelines:
		var x: float = r.randf_range(PIPE_MIN_X, l.half_size - 60.0) * (1.0 if r.randf() < 0.5 else -1.0)
		if lines.any(func(o: float) -> bool: return absf(o - x) < PIPE_APART):
			continue
		lines.append(x)
		_keep(gen, Rect2(x - PIPE_ROOM, -l.half_size, PIPE_ROOM * 2.0, l.half_size * 2.0))
		var z: float = -l.half_size + 30.0
		while z < l.half_size - 30.0:
			props.append({"kind": PropStats.Kind.FUEL_TANK, "pos": Vector3(x, 0.0, z), "rot": 0.0, "seed": r.randi(), "block": 0})
			z += def.pipe_spacing
	var buildings: Array[Dictionary] = []
	if def.dam:
		var deep: float = def.dam.footprint_min * l.cell_size
		_keep(gen, Rect2(-DAM_HALF, DAM_Z - deep * 0.5, DAM_HALF * 2.0, deep))
		buildings.append({"archetype": def.dam, "pos": Vector3(0.0, 0.0, DAM_Z), "nx": floori(DAM_HALF * 2.0 / l.cell_size),
			"ny": r.randi_range(def.dam.floors_min, def.dam.floors_max), "nz": def.dam.footprint_min, "seed": r.randi(), "rot": 0.0, "block": 0})
	return {"peaks": peaks, "slabs": slabs, "lakes": lakes, "vents": vents, "mud": mud, "props": props, "buildings": buildings}


## Block `b`'s middle, `side` m wide where it fits, goes to a feature.
static func _take(gen: WorldGen, b: StreetPlan.Block, side: float) -> Rect2:
	var rc: Rect2 = b.square(side)
	gen.taken[b.id] = true
	_keep(gen, rc)
	return rc


## A city's pond: on its plaza (the last clear zone), as large as the biggest
## lawn between the streets there lets it be.
static func _pond(gen: WorldGen) -> Rect2:
	var best := Rect2()
	var plaza: Rect2 = gen.city.clear_zones.back()
	for b: StreetPlan.Block in gen.streets.within(plaza.grow(LAKE.y))["blocks"]:
		var lawn: PackedVector2Array = StreetPlan.inset(StreetPlan.cut_to(b.poly, plaza), POND_EDGE)
		if lawn.is_empty():
			continue
		var box: Rect2 = StreetPlan.bounds(lawn)
		for k: int in range(20, 0, -1):  # smaller until its corners lie on the lawn
			var size: Vector2 = (box.size * float(k) / 20.0).min(Vector2.ONE * LAKE.y)
			var rc := Rect2(box.get_center() - size * 0.5, size)
			if Array(StreetPlan.corners(rc)).all(func(c: Vector2) -> bool: return Geometry2D.is_point_in_polygon(c, lawn)):
				best = rc if rc.get_area() > best.get_area() else best
				break
	gen.keep_out.append(best)
	return best


static func _keep(gen: WorldGen, rc: Rect2) -> void:
	gen.clear.append(rc.grow(4.0))
	gen.keep_out.append(rc)


## A slab on one of the four slopes, part way down: its centre and the
## slope's outward horizontal direction.
static func _slab(b: Rect2, h: float, top: float, r: RandomNumberGenerator) -> Dictionary:
	var half: Vector2 = b.size * 0.5
	var side: int = r.randi_range(0, 3)
	var n: Vector3 = [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD][side]
	var f: float = r.randf_range(0.25, 0.55)  # from the top edge toward the foot
	var along: float = lerpf(top, 1.0, f) * r.randf_range(-0.5, 0.5)
	var out: float = lerpf(top, 1.0, f)
	var c := Vector3(b.get_center().x, h * (1.0 - f), b.get_center().y)
	if side < 2:
		c += Vector3(n.x * half.x * out, 0.0, along * half.y)
	else:
		c += Vector3(along * half.x, 0.0, n.z * half.y * out)
	return {"pos": c, "normal": n}
