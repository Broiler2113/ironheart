class_name BiomeSim
extends RefCounted
## The biome mechanics' state (spec v2 12.2, 13.8), pure: lake ice cracking
## and breaking under heavy impacts, snow slabs released by blasts and
## footsteps, each vent's eruption clock and lava pool, the flood after a
## dam breach, and the movement multiplier at a point (mud, the water of
## broken ice, flood water). BiomeWorld feeds it the fight's events and
## draws what it says.

enum Ice { WHOLE, CRACKED, BROKEN }
enum Erupt { WARNING, ERUPTION }

## Feet this low count as standing in mud or water (m).
const WADE_HEIGHT: float = 2.0
## An open pond's basin: where its shore runs (1: the ends of its rectangle)
## and how far (m) from it the bed goes down to BiomeWorld.WADING.
const SHORE: float = 0.85
const SLOPE: float = 14.0

var def: BiomeDef = null
var features: Dictionary = {}
## Per lake: cell HP, row-major in ice_cell squares from the lake's corner.
var ice: Array[PackedFloat32Array] = []
var ice_dims: Array[Vector2i] = []
## Per slab: 1 once it has slid.
var released := PackedByteArray()
## Per vent: seconds to its next eruption, whether it has warned, its lava radius.
var next_eruption := PackedFloat32Array()
var warned := PackedByteArray()
var lava := PackedFloat32Array()
var breached: bool = false
var flood_time: float = 0.0
var _rng := RandomNumberGenerator.new()


func _init(p_def: BiomeDef, p_features: Dictionary, p_seed: int) -> void:
	def = p_def
	features = p_features
	_rng.seed = hash([p_seed, &"biome_sim"])
	for rc: Rect2 in features["lakes"] as Array[Rect2]:
		var dims := Vector2i(maxi(ceili(rc.size.x / def.ice_cell), 1), maxi(ceili(rc.size.y / def.ice_cell), 1))
		var hp := PackedFloat32Array()
		hp.resize(dims.x * dims.y)
		hp.fill(def.ice_hp)
		ice.append(hp)
		ice_dims.append(dims)
	released.resize((features["slabs"] as Array).size())
	for v: Vector2 in features["vents"] as Array[Vector2]:
		next_eruption.append(_interval())
		warned.append(0)
		lava.append(def.lava_radius)


# --- ice --------------------------------------------------------------------------

## An impact of `force` within `radius` of `at`: every ice cell it reaches
## loses that much HP. Returns the cells whose state changed as
## Vector2i(lake, cell). Impacts under ice_force do nothing.
func impact(at: Vector2, radius: float, force: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if force < def.ice_force:
		return out
	var lakes: Array[Rect2] = features["lakes"]
	for l: int in lakes.size():
		if not lakes[l].grow(radius).has_point(at):
			continue
		var hp: PackedFloat32Array = ice[l]
		for c: int in hp.size():
			if hp[c] <= 0.0 or cell_rect(l, c).get_center().distance_to(at) > radius + def.ice_cell * 0.5:
				continue
			var before: int = state(hp[c])
			hp[c] -= force
			if state(hp[c]) != before:
				out.append(Vector2i(l, c))
		ice[l] = hp
	return out


func state(hp: float) -> Ice:
	return Ice.BROKEN if hp <= 0.0 else (Ice.CRACKED if hp < def.ice_hp * 0.5 else Ice.WHOLE)


func cell_rect(lake: int, c: int) -> Rect2:
	var rc: Rect2 = (features["lakes"] as Array[Rect2])[lake]
	return Rect2(rc.position + Vector2(float(c % ice_dims[lake].x), floorf(float(c) / float(ice_dims[lake].x))) * def.ice_cell,
		Vector2.ONE * def.ice_cell).intersection(rc)


## Vector2i(lake, cell) under a point, or (-1, -1).
func cell_at(p: Vector2) -> Vector2i:
	var lakes: Array[Rect2] = features["lakes"]
	for l: int in lakes.size():
		if lakes[l].has_point(p):
			var q: Vector2 = (p - lakes[l].position) / def.ice_cell
			return Vector2i(l, mini(floori(q.y), ice_dims[l].y - 1) * ice_dims[l].x + mini(floori(q.x), ice_dims[l].x - 1))
	return Vector2i(-1, -1)


## The open ponds (no ice on them): each a basin in the ground.
func ponds() -> Array[Rect2]:
	return features["lakes"] as Array[Rect2] if def.ice_hp <= 0.0 else [] as Array[Rect2]


## How high (m) the ground lies at `p`: 0, less in an open pond.
func bed(p: Vector2) -> float:
	for rc: Rect2 in ponds():
		if rc.has_point(p):
			var half: Vector2 = rc.size * 0.5
			var in_from: float = (SHORE - ((p - rc.get_center()) / half).length()) * minf(half.x, half.y)
			return -BiomeWorld.WADING * smoothstep(0.0, SLOPE, in_from)
	return 0.0


## The bed at `size` points 1 m apart from `from` on, row by row; empty: flat all over.
func beds(from: Vector2i, size: Vector2i) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var area := Rect2(from, size)
	if ponds().any(func(rc: Rect2) -> bool: return rc.intersects(area)):
		out.resize(size.x * size.y)
		for z: int in size.y:
			for x: int in size.x:
				out[z * size.x + x] = bed(Vector2(from + Vector2i(x, z)))
	return out


## Is `p` over a lake's open water?
func open_water(p: Vector2) -> bool:
	var c: Vector2i = cell_at(p)
	return c.x >= 0 and state(ice[c.x][c.y]) == Ice.BROKEN and (def.ice_hp > 0.0 or bed(p) < -0.2)


# --- avalanches -----------------------------------------------------------------

## Slabs a blast (or footstep) of `force` at `at` reaching `radius` sets
## off; each slab goes once.
func trigger(at: Vector3, radius: float, force: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if force < def.avalanche_force:
		return out
	var slabs: Array[Dictionary] = features["slabs"]
	for i: int in slabs.size():
		if released[i] == 0 and (slabs[i]["pos"] as Vector3).distance_to(at) <= def.avalanche_reach + radius:
			released[i] = 1
			out.append(i)
	return out


# --- eruptions, lava, flood ----------------------------------------------------------

## Advances the eruption clocks and the flood. Returns Vector2i(vent,
## Erupt) for each warning and eruption this step; an eruption grows the
## vent's lava pool.
func step(delta: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for v: int in next_eruption.size():
		next_eruption[v] -= delta
		if warned[v] == 0 and next_eruption[v] <= def.eruption_warning:
			warned[v] = 1
			out.append(Vector2i(v, Erupt.WARNING))
		if next_eruption[v] <= 0.0:
			out.append(Vector2i(v, Erupt.ERUPTION))
			lava[v] = minf(lava[v] + def.lava_grow, def.lava_max)
			next_eruption[v] = _interval()
			warned[v] = 0
	if breached:
		flood_time += delta
	return out


func in_lava(p: Vector2) -> bool:
	var vents: Array[Vector2] = features["vents"]
	for v: int in vents.size():
		if vents[v].distance_to(p) < lava[v]:
			return true
	return false


func breach() -> void:
	breached = true


## Water level over the valley floor (m).
func flood_level() -> float:
	return def.flood_depth * clampf(flood_time / def.flood_rise, 0.0, 1.0) if breached and def.flood_rise > 0.0 else 0.0


## The reservoir's level over the valley floor (m): it runs dry as the valley fills.
func reservoir_level() -> float:
	return BiomeGen.FULL * (1.0 - (clampf(flood_time / def.flood_rise, 0.0, 1.0) if breached else 0.0)) if def.dam else 0.0


## Water above a point: the flood below (south of) the dam, the reservoir behind it.
func water_depth(pos: Vector3) -> float:
	var level: float = 0.0
	if pos.z > BiomeGen.DAM_Z:
		level = flood_level()
	elif BiomeGen.RESERVOIR.has_point(Vector2(pos.x, pos.z)):
		level = reservoir_level()
	return maxf(level - pos.y, 0.0) if level > 0.0 else 0.0


## Movement multiplier for feet at `pos`: mud, the water of broken ice,
## flood water by depth.
func move_mult(pos: Vector3) -> float:
	var m: float = 1.0
	var p := Vector2(pos.x, pos.z)
	if pos.y < WADE_HEIGHT:
		for mud: Dictionary in features["mud"] as Array[Dictionary]:
			if (mud["pos"] as Vector2).distance_to(p) < float(mud["radius"]):
				m = minf(m, def.mud_move_mult)
		if open_water(p):
			m = minf(m, def.water_move_mult if def.ice_hp > 0.0 else lerpf(1.0, def.water_move_mult, minf(-bed(p) / WADE_HEIGHT, 1.0)))
	var d: float = water_depth(pos)
	if d > 0.0:
		m = minf(m, lerpf(1.0, def.flood_move_mult, clampf(d / def.flood_depth, 0.0, 1.0)))
	return m


func _interval() -> float:
	return _rng.randf_range(def.eruption_interval.x, def.eruption_interval.y)
