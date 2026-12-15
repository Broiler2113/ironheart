class_name BiomeGen
extends RefCounted
## A biome's generator hooks (spec v2 12.2), pure: the same biome, layout,
## city plan and seed give the same features. `layout` applies the biome's
## overrides to the district layout; `plan` then takes blocks of the city
## plan for the biome's features (clearing their buildings and props),
## adds pipelines to the props and the dam to the buildings, and returns:
## {"peaks": [{rect, height}], "slabs": [{pos, normal}], "lakes": [Rect2],
## "vents": [Vector2], "mud": [{pos: Vector2, radius}], "dam": index of
## the dam in the plan's buildings or -1}.

## Where the mech, the monster and the contract sites stand (x, z): no
## mud this close to them.
const KEEP: Array[Vector2] = [Vector2(0.0, 170.0), Vector2(0.0, -60.0), Vector2(0.0, 250.0)]
const KEEP_RADIUS: float = 40.0
## Pipelines stay off the central boulevard.
const PIPE_MIN_X: float = 50.0
## The dam: its centre line and half length (m).
const DAM_Z: float = -270.0
const DAM_HALF: float = 150.0


static func layout(def: BiomeDef, base: CityLayout) -> CityLayout:
	var l := base.duplicate() as CityLayout
	for k: StringName in def.layout:
		l.set(k, def.layout[k])
	if not def.archetypes.is_empty():
		l.archetypes = def.archetypes
	return l


static func plan(def: BiomeDef, l: CityLayout, city: Dictionary, p_seed: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = hash([p_seed, def.id])
	var blocks: Array[Rect2] = (city["blocks"] as Array[Rect2]).duplicate()
	for i: int in range(blocks.size() - 1, 0, -1):  # seeded Fisher-Yates
		var j: int = r.randi_range(0, i)
		var t: Rect2 = blocks[i]
		blocks[i] = blocks[j]
		blocks[j] = t
	# Peaks take the outermost blocks first: canyon walls and passes.
	var outer: Array[Rect2] = blocks.duplicate()
	outer.sort_custom(func(a: Rect2, b: Rect2) -> bool: return absf(a.get_center().x) > absf(b.get_center().x) + 1.0)
	var used: Array[Rect2] = []
	var peaks: Array[Dictionary] = []
	var slabs: Array[Dictionary] = []
	for b: Rect2 in outer.slice(0, def.peaks):
		var h: float = r.randf_range(def.peak_height.x, def.peak_height.y)
		peaks.append({"rect": b, "height": h})
		used.append(b)
		for k: int in def.slabs:
			slabs.append(_slab(b, h, def.peak_top, r))
	var free: Array[Rect2] = blocks.filter(func(b: Rect2) -> bool: return not used.has(b))
	var lakes: Array[Rect2] = free.slice(0, def.lakes)
	var vent_blocks: Array[Rect2] = free.slice(def.lakes, def.lakes + def.vents)
	used.append_array(lakes)
	used.append_array(vent_blocks)
	var vents: Array[Vector2] = []
	for b: Rect2 in vent_blocks:
		vents.append(b.get_center())
	var mud: Array[Dictionary] = []
	var tries: int = 0
	while mud.size() < def.mud and tries < def.mud * 20:
		tries += 1
		var p := Vector2(r.randf_range(-l.half_size, l.half_size), r.randf_range(-l.half_size, l.half_size)) * 0.9
		if KEEP.all(func(k: Vector2) -> bool: return k.distance_to(p) > KEEP_RADIUS):
			mud.append({"pos": p, "radius": r.randf_range(def.mud_radius.x, def.mud_radius.y)})
	var dam_rect := Rect2()
	if def.dam:
		dam_rect = Rect2(-DAM_HALF, DAM_Z - def.dam.footprint_min * l.cell_size * 0.5, DAM_HALF * 2.0, def.dam.footprint_min * l.cell_size)
		used.append(dam_rect)
	_clear(city, used, l)
	for key: String in ["blocks", "parks"]:
		var list: Array[Rect2] = city[key]
		for rc: Rect2 in used:
			list.erase(rc)
	var props: Array[Dictionary] = city["props"]
	var pitch: float = l.block_size + l.street_width
	var n: int = floori(l.half_size * 2.0 / pitch)
	var streets: Array[float] = []
	for i: int in n - 1:
		var x: float = (float(i) - float(n - 1) * 0.5 + 0.5) * pitch
		if absf(x) >= PIPE_MIN_X:
			streets.append(x)
	for k: int in mini(def.pipelines, streets.size()):
		var x: float = streets.pop_at(r.randi_range(0, streets.size() - 1))
		var z: float = -l.half_size + 30.0
		while z < l.half_size - 30.0:
			props.append({"kind": PropStats.Kind.FUEL_TANK, "pos": Vector3(x, 0.0, z), "rot": 0.0, "seed": r.randi()})
			z += def.pipe_spacing
	var dam: int = -1
	if def.dam:
		var buildings: Array[Dictionary] = city["buildings"]
		dam = buildings.size()
		buildings.append({"archetype": def.dam, "pos": Vector3(0.0, 0.0, DAM_Z), "nx": floori(DAM_HALF * 2.0 / l.cell_size),
			"ny": r.randi_range(def.dam.floors_min, def.dam.floors_max), "nz": def.dam.footprint_min, "seed": r.randi(), "rot": 0.0})
	return {"peaks": peaks, "slabs": slabs, "lakes": lakes, "vents": vents, "mud": mud, "dam": dam}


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


## Drops the buildings standing in `rects` and the props in or beside them.
static func _clear(city: Dictionary, rects: Array[Rect2], l: CityLayout) -> void:
	var buildings: Array[Dictionary] = city["buildings"]
	for i: int in range(buildings.size() - 1, -1, -1):
		var b: Dictionary = buildings[i]
		var size := Vector2(float(b["nx"]), float(b["nz"])) * l.cell_size
		if absf(float(b["rot"])) > 0.1:
			size = Vector2(size.y, size.x)
		var p: Vector3 = b["pos"]
		var foot := Rect2(Vector2(p.x, p.z) - size * 0.5, size)
		if rects.any(func(rc: Rect2) -> bool: return rc.intersects(foot)):
			buildings.remove_at(i)
	var props: Array[Dictionary] = city["props"]
	for i: int in range(props.size() - 1, -1, -1):
		var p: Vector3 = props[i]["pos"]
		if rects.any(func(rc: Rect2) -> bool: return rc.grow(4.0).has_point(Vector2(p.x, p.z))):
			props.remove_at(i)
