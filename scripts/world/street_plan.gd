class_name StreetPlan
extends RefCounted
## How the land is divided (user request: no grid). The map is cut in two
## by a street, each half again, until what is left is a block. A cut runs a
## little off the middle and a little off square, so blocks come out uneven
## and streets meet at T-junctions at odd angles. Only the first cuts are
## set: the avenues x = 0 and z = 0 and the street the elevated highway
## stands over. Every piece draws from its own generator, seeded by (seed,
## its place in the tree), so any part of the land comes out the same alone,
## in any order and on any thread.
##
## Outlines are convex, x and z, in the order that puts the inside at
## -direction.orthogonal() of every edge.

class Street:
	var id: int  ## the piece of land it cuts
	var dir: Vector2
	var side: Vector2  ## to the right of `dir`
	var at: float  ## side.dot(p) on its middle line
	var width: float
	var poly: PackedVector2Array  ## its surface: ends where the streets it meets begin
	var over: Array[Street] = [null, null]  ## the streets it meets at its start and end (null: the map's edge)

	## The point `t` m along it (dir.dot(p)), `across` m right of its middle.
	func point(t: float, across: float = 0.0) -> Vector2:
		return dir * t + side * (at + across)

	## Where along it (`across` m off its middle) it crosses `o`, `beside` m off o's.
	func crosses(o: Street, across: float = 0.0, beside: float = 0.0) -> float:
		return (o.at + beside - (at + across) * o.side.dot(side)) / o.side.dot(dir)

	## m along it from `p` to where it ends (1: on `over[1]`, 0: back to `over[0]`).
	func left(p: Vector2, k: int) -> float:
		var o: Street = over[k]
		if o == null:
			return 1000.0
		var toward: float = o.side.dot(dir) * (1.0 if k == 1 else -1.0)
		return (o.at - signf(toward) * o.width * 0.5 - o.side.dot(p)) / toward


class Block:
	var id: int
	var poly: PackedVector2Array
	var centre: Vector2
	var area: float
	var green: bool = false  ## a piece of one that is kept clear: a park (WorldGen.within)
	var zone: ZoneDef = null  ## the rest is WorldGen.settle's
	var park: bool = false
	var buildings: Array[Dictionary] = []

	func _init(p_id: int, p_poly: PackedVector2Array) -> void:
		id = p_id
		poly = p_poly
		area = StreetPlan.area_of(poly)
		for i: int in range(1, poly.size() - 1):
			centre += (poly[0] + poly[i] + poly[i + 1]) / 3.0 * (poly[i] - poly[0]).cross(poly[i + 1] - poly[0]) * 0.5 / area

	## A square on its middle, as big as the block or `most` m a side: what a
	## lake or a peak takes.
	func square(most: float) -> Rect2:
		var a: float = minf(sqrt(area), most)
		return Rect2(centre - Vector2.ONE * a * 0.5, Vector2.ONE * a)


var layout: CityLayout
var land: Rect2
## Traffic ends at its edge and no fight starts in it: a reservoir.
var barred := Rect2()
var _seed: int


## `half`: the land reaches this far from the middle (m).
func _init(p_layout: CityLayout, p_seed: int, half: float) -> void:
	layout = p_layout
	_seed = p_seed
	land = Rect2(-Vector2.ONE * half, Vector2.ONE * half * 2.0)


## {"blocks": the Blocks whose middles lie in `area`, "streets": the Streets
## that cross it}.
func within(area: Rect2) -> Dictionary:
	var blocks: Array[Block] = []
	var streets: Array[Street] = []
	_divide(corners(land), 1, [], area, RandomNumberGenerator.new(), blocks, streets)
	return {"blocks": blocks, "streets": streets.filter(func(s: Street) -> bool: return cut_to(s.poly, area).size() > 2)}


## The street crossing nearest `p`.
func crossing_near(p: Vector2) -> Vector2:
	var best := Vector2.INF
	for s: Street in within(Rect2(p - Vector2.ONE * 300.0, Vector2.ONE * 600.0))["streets"] as Array[Street]:
		for o: Street in s.over:
			if o and s.point(s.crosses(o)).distance_squared_to(p) < best.distance_squared_to(p) and not barred.has_point(s.point(s.crosses(o))):
				best = s.point(s.crosses(o))
	return best


## `above`: the streets `poly` was cut out by.
func _divide(poly: PackedVector2Array, id: int, above: Array[Street], area: Rect2, rng: RandomNumberGenerator, blocks: Array[Block], streets: Array[Street]) -> void:
	if not bounds(poly).intersects(area):
		return
	rng.seed = hash([_seed, id])
	var s: Street = _street(poly, id, rng)
	if s == null:
		var b := Block.new(id, poly)
		if area.has_point(b.centre):
			blocks.append(b)
		return
	s.poly = clip(clip(poly, s.side, s.at + s.width * 0.5), -s.side, s.width * 0.5 - s.at)
	var middle: PackedVector2Array = clip(clip(poly, s.side, s.at + 0.01), -s.side, 0.01 - s.at)
	for k: int in 2:
		var end: Vector2 = middle[0]
		for p: Vector2 in middle:
			if (p - end).dot(s.dir) * (1.0 if k == 1 else -1.0) > 0.0:
				end = p
		for o: Street in above:
			if absf(absf(o.side.dot(end) - o.at) - o.width * 0.5) < 0.1:
				s.over[k] = o
	streets.append(s)
	var below: Array[Street] = above.duplicate()
	below.append(s)
	_divide(clip(poly, s.side, s.at - s.width * 0.5), id * 2, below, area, rng, blocks, streets)
	_divide(clip(poly, -s.side, -s.at - s.width * 0.5), id * 2 + 1, below, area, rng, blocks, streets)


## The street that cuts `poly`, or null when it is a block already.
func _street(poly: PackedVector2Array, id: int, rng: RandomNumberGenerator) -> Street:
	var s := Street.new()
	s.id = id
	if id < 8:
		s.width = layout.street_width.y
		s.dir = Vector2.RIGHT if id == 2 or id == 3 else Vector2.DOWN
		s.side = -s.dir.orthogonal()
		if id < 4:
			return s  # the avenues: at = 0
		s.at = -layout.highway_x
		if layout.highway and span_of(poly, s.side).x < s.at and span_of(poly, s.side).y > s.at:
			return s
	var along := Vector2.ZERO
	for i: int in poly.size():
		var e: Vector2 = poly[(i + 1) % poly.size()] - poly[i]
		if e.length_squared() > along.length_squared():
			along = e
	along = along.normalized()
	var reach: Vector2 = span_of(poly, along)
	var wide: Vector2 = span_of(poly, along.orthogonal())
	if wide.y - wide.x > reach.y - reach.x:  # cut across the long way
		along = along.orthogonal()
		reach = wide
		wide = span_of(poly, along.orthogonal())
	var length: float = reach.y - reach.x
	if length < layout.block_size * rng.randf_range(1.0, layout.block_vary) or length < layout.block_min * 2.0 + layout.street_width.x:
		return null
	s.width = clampf(remap(wide.y - wide.x, 120.0, 600.0, layout.street_width.x, layout.street_width.y), layout.street_width.x, layout.street_width.y)
	var least: float = (layout.block_min + s.width * 0.5) / length
	var cut: float = lerpf(reach.x, reach.y, clampf(rng.randfn(0.5, 0.09), least, 1.0 - least))
	s.side = along.rotated(deg_to_rad(clampf(rng.randfn(0.0, layout.street_tilt), -2.0 * layout.street_tilt, 2.0 * layout.street_tilt)))
	s.dir = s.side.orthogonal()
	s.at = s.side.dot(along * cut + along.orthogonal() * (wide.x + wide.y) * 0.5)
	return s


## How far `poly` reaches along `d`: from, to.
static func span_of(poly: PackedVector2Array, d: Vector2) -> Vector2:
	var out := Vector2(INF, -INF)
	for p: Vector2 in poly:
		out = Vector2(minf(out.x, p.dot(d)), maxf(out.y, p.dot(d)))
	return out


# --- convex outlines ----------------------------------------------------------

static func corners(r: Rect2) -> PackedVector2Array:
	return [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]


static func bounds(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO) if not poly.is_empty() else Rect2()
	for p: Vector2 in poly:
		r = r.expand(p)
	return r


static func area_of(poly: PackedVector2Array) -> float:
	var out: float = 0.0
	for i: int in range(1, poly.size() - 1):
		out += (poly[i] - poly[0]).cross(poly[i + 1] - poly[0]) * 0.5
	return out


## What of `poly` has n.dot(p) <= d.
static func clip(poly: PackedVector2Array, n: Vector2, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in poly.size():
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % poly.size()]
		var da: float = n.dot(a) - d
		var db: float = n.dot(b) - d
		if da <= 0.0:
			out.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0):
			out.append(a.lerp(b, da / (da - db)))
	return out


## What two of them share.
static func common(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = a
	for i: int in b.size():
		var away: Vector2 = b[i].direction_to(b[(i + 1) % b.size()]).orthogonal()
		out = clip(out, away, away.dot(b[i]))
	return out


static func cut_to(poly: PackedVector2Array, r: Rect2) -> PackedVector2Array:
	return clip(clip(clip(clip(poly, Vector2.RIGHT, r.end.x), Vector2.LEFT, -r.position.x), Vector2.DOWN, r.end.y), Vector2.UP, -r.position.y)


## What of `poly` lies outside `r`, in up to four pieces.
static func without(poly: PackedVector2Array, r: Rect2) -> Array[PackedVector2Array]:
	var beside: PackedVector2Array = clip(clip(poly, Vector2.RIGHT, r.end.x), Vector2.LEFT, -r.position.x)
	var out: Array[PackedVector2Array] = [clip(poly, Vector2.RIGHT, r.position.x), clip(poly, Vector2.LEFT, -r.end.x),
		clip(beside, Vector2.DOWN, r.position.y), clip(beside, Vector2.UP, -r.end.y)]
	return out.filter(func(p: PackedVector2Array) -> bool: return area_of(p) > 1.0)


## `poly` with `m` metres taken off every edge (empty when nothing is left).
static func inset(poly: PackedVector2Array, m: float) -> PackedVector2Array:
	var out: PackedVector2Array = poly
	for i: int in poly.size():
		var away: Vector2 = poly[i].direction_to(poly[(i + 1) % poly.size()]).orthogonal()
		out = clip(out, away, away.dot(poly[i]) - m)
	return out if out.size() > 2 else PackedVector2Array()
