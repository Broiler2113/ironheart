class_name FallingPart
extends Node3D
## Spec v2.8 5: what came loose of a building, falling as one body. While it
## still hangs on what is about to give it sways and sinks (a span sags). Then
## it comes straight down and is crushed floor after floor where it strikes,
## breaking as many of the floors that stand below it as its own weight does
## (MaterialDef.crush), or it turns over the edge of what still holds one side,
## breaks in two and falls along the street. Whatever of it strikes goes to
## bits there (Wreckage), and breaks what it strikes: the street, the floors
## below, another building (Building.rammed), which may come down in its turn.

const SPLIT: float = 0.42  ## rad of lean at which a tall one breaks in two, its parts again a little later
const TALL: int = 14  ## floors, to break
const EARLY: float = 9.0  ## m above the crush at which a wall may already burst out
const BROKEN: float = 0.35  ## share of what strikes that goes to bits; the rest comes off in stretches of up to 2 x 2 cells
const DEPTH: float = 6.0  ## cells whose weight pushes behind each that strikes a building, at most
const RACKED: float = 0.75  ## rad a frame leans before its joints tear
const SLICE: int = 2500  ## µs a band may break for in one tick: the rest of it goes on in the next
const FAR: float = 8.0  ## m it may move before all its cells are looked at again
const STEP: float = 2.0  ## and may sink in for want of time


## A few floors of it.
class Band:
	var node: Node3D = null
	var box: AABB = AABB()  ## in the band's space, as all below
	var at: Array[Vector3] = []  ## per cell: its middle
	var held: Array[Array] = []  ## per cell: [part, index, transform, look, on the outside] of each of its pieces
	var meshes: Dictionary[int, MultiMesh] = {}  ## per part
	var early: PackedFloat32Array = PackedFloat32Array()  ## per cell: m before it strikes that it bursts
	var left: int = 0
	var prop: Node3D = null  ## a chimney or a water tower on its cell `prop_on`
	var prop_on: int = -1
	var slack: float = 0.0  ## m until one of its cells can strike


var building: Building = null
var bands: Array[Band] = []  ## lowest first
var others: Array[Building] = []  ## others it can fall on
var _into: Array[Transform3D] = []  ## from this one's space into theirs: they stand still
var _boxes: Array[AABB] = []  ## and what they fill there
var middle: Vector3 = Vector3.ZERO  ## its own, in the building
var waiting: int = 0  ## bands still to be taken from the building
var delay: float = 0.0  ## s until it lets go
var pull: float = 14.0  ## m/s²
var vel: Vector3 = Vector3.ZERO
var axis: Vector3 = Vector3.RIGHT
var spin: float = 0.0  ## rad/s about it
var lean: float = 0.0
var breaks: float = SPLIT  ## at this lean
var sag: float = 0.0
var hinge: Dictionary = {}  ## StressGraph.topple's
var racks: Vector3 = Vector3.ZERO  ## the way a low frame shears over: its floors stay level, its walls lean
var stands: bool = false  ## its foot is still where it stood: the ground is no blow to it
var floors: int = 1
var _whole: float = 0.0  ## s of `delay` at first
var _long: float = 1.0  ## m from the hinge to its far end
var _round: float = INF  ## m from its middle within which all of it is
var _of: int = -1  ## bands that was measured with
var _tops: PackedInt32Array = PackedInt32Array()  ## per column of the grid: the highest floor that may stand
var _crushed: int = 0  ## cells, since the last dust
var _puffs: int = 0
var _down: int = 0  ## and since the last blow to the ground
var _landed: bool = false  ## there was one
var _at: Vector3 = Vector3.ZERO  ## the sum of their places
var _spread: AABB = AABB()
var _hits: PackedFloat32Array = PackedFloat32Array()


## `box`: the cells' room in the building.
func setup(b: Building, box: AABB, wait: float, p_pull: float, tip: Dictionary, toward: Vector3) -> void:
	building = b
	delay = wait
	_whole = maxf(wait, 0.01)
	pull = p_pull
	hinge = tip
	middle = box.get_center()
	position = middle
	floors = roundi(box.size.y / b.grid.cell.y)
	_long = maxf(box.size.y, box.size.x * 0.5)
	axis = (tip["axis"] as Vector3) if not tip.is_empty() else Vector3.UP.cross(toward).normalized()
	if tip.is_empty():
		spin = (0.12 if b.structure != null and b.structure.ductility > 0.0 else 0.06) * b._rng.randf_range(0.5, 1.5)
	_columns()
	_look_round()


func _columns() -> void:
	_tops.resize(building.grid.nx * building.grid.nz)
	_tops.fill(building.grid.ny - 1)
	_hits.resize(_tops.size())
	_hits.fill(0.0)


func gone() -> bool:
	return waiting == 0 and bands.is_empty()


func step(delta: float) -> void:
	if _of != bands.size() or racks != Vector3.ZERO:
		_of = bands.size()
		_round = 0.0
		for band: Band in bands:
			_round = maxf(_round, (band.node.transform * band.box.get_center()).length() + band.box.size.length() * 0.5)
	if delay > 0.0:
		delay -= delta
		var b: Building = building
		if b.archetype.kind == BuildingArchetype.Kind.ELEVATED:
			var more: float = minf(b.layout.span_sag * delta / _whole, b.layout.span_sag - sag)
			sag += more
			position.y -= more
		elif b.collapse_stage != &"crack":  # it groans: sways, sinks into the floors that give
			rotate(axis, (0.012 + 0.03 * sin((_whole - delay) * 9.0)) * delta)
			position.y -= 0.25 * delta
		if delay <= 0.0:
			b._enter_collapse_stage(&"fall")
			AudioManager.play_world_delayed(&"debris_whistle", global_position)
		return
	if waiting > 0:
		return
	var by: float = 0.0
	if not hinge.is_empty() and hinge["held"] and not (hinge["held"] as Array[int]).any(building.grid.is_alive):
		if lean > 0.3:
			_let_go()  # what it turned on is gone
		else:  # its foot drops to the ground, and it goes on over
			hinge["held"] = [] as Array[int]
			hinge["rest"] = 0.0
	if racks != Vector3.ZERO:
		by = _rack(delta)
	elif not hinge.is_empty():
		if hinge.has("rest"):  # its foot is shot away: it drops onto what is left as it leans
			vel.y -= pull * delta
			var drop: float = minf(-vel.y * delta, (hinge["hinge"] as Vector3).y - float(hinge["rest"]))
			hinge["hinge"] -= Vector3(0.0, drop, 0.0)
			position.y -= drop
			by = drop
			if drop <= 0.0:
				vel = Vector3.ZERO  # it stands on it
		spin = minf(spin + 1.5 * Wreckage.PULL / _long * (0.12 + sin(lean)) * delta, 0.9)
		var r := Basis(axis, spin * delta)
		var to: Vector3 = (hinge["hinge"] as Vector3) + r * (position - (hinge["hinge"] as Vector3))
		by += position.distance_to(to)
		position = to
		basis = r * basis
		if lean + spin * delta >= building.layout.topple_angle:  # it tears off, with all it gained
			_let_go()
	else:
		vel.y -= pull * delta
		by = vel.length() * delta
		position += vel * delta
		basis = Basis(axis, spin * delta) * basis
	if racks == Vector3.ZERO:
		lean += spin * delta
	if lean > breaks and floors >= TALL and bands.size() > 1:
		_split()
	_strike(by + spin * delta * _long)


func _let_go() -> void:
	vel = (axis * spin).cross(position - (hinge["hinge"] as Vector3))
	hinge = {}
	stands = false


## A frame's walls lean ever faster while their feet stay; boards pop off as
## its joints work. How far (m) its top went.
func _rack(delta: float) -> float:
	var rng: RandomNumberGenerator = building._rng
	var half: float = floors * building.grid.cell.y * 0.5
	spin = minf(spin + 1.5 * Wreckage.PULL / _long * (0.1 + sin(lean)) * delta, 1.8)
	lean += spin * delta
	var up: Vector3 = racks * sin(lean) + Vector3.UP * cos(lean)
	basis = Basis(Vector3.RIGHT, up, Vector3.BACK)
	position = middle + (up - Vector3.UP) * half
	if rng.randf() < 5.0 * delta:
		var band: Band = bands[-1]
		var k: int = rng.randi() % band.at.size()
		if not band.held[k].is_empty():
			_shatter(band, k, transform * band.node.transform)
	if lean > RACKED:
		vel = (racks * cos(lean) - Vector3.UP * sin(lean)) * spin * half
		spin *= 0.2
		axis = Vector3.UP.cross(racks)
		racks = Vector3.ZERO
		stands = false
		AudioManager.play_world_delayed(building.structure.break_sound, global_position, 60.0)
	return spin * delta * half * 2.0


## What has reached something that stands, the heap or the ground goes to bits.
func _strike(moved: float) -> void:
	var g: BuildingGrid = building.grid
	var high: Vector3 = g.cell * 0.5
	var killed := PackedInt32Array()
	var last := Vector3.ZERO
	var crush: float = building.structure.crush if building.structure != null else 1.0
	for band: Band in bands:
		band.slack -= moved
		if band.slack > 0.0 or band.left == 0:
			continue
		if band.slack > -STEP and not WorkScheduler.allow(&"wreck"):  # but never sinks in for want of time
			continue
		var t0: int = Time.get_ticks_usec()
		var xf: Transform3D = transform * band.node.transform
		var reach: float = absf(xf.basis.x.y) * high.x + absf(xf.basis.y.y) * high.y + absf(xf.basis.z.y) * high.z
		band.slack = FAR
		var near: Array[Array] = _beside(band, xf)
		var blows: Dictionary[Building, PackedVector3Array] = {}
		var pivot: Vector3 = hinge["hinge"] if not hinge.is_empty() else position
		for k: int in band.at.size():
			if band.held[k].is_empty():
				continue
			var p: Vector3 = xf * band.at[k]
			var x: int = floori(p.x / g.cell.x + g.nx * 0.5)
			var z: int = floori(p.z / g.cell.z + g.nz * 0.5)
			var rests: float = 0.0
			var c: int = -1
			if g.inside(x, 0, z):
				c = x + z * g.nx
				while _tops[c] >= 0 and not g.is_alive(g.idx(x, _tops[c], z)):
					_tops[c] -= 1
				rests = float(_tops[c] + 1) * g.cell.y if _tops[c] >= 0 else building.rubble_height * 0.6
			var clear: float = INF if stands else p.y - reach - rests - band.early[k] * minf(-vel.y * 0.1, 1.0)
			var v: Vector3 = vel + (axis * spin).cross(p - pivot)
			var met: Building = _runs_into(near, p, v) if not near.is_empty() else null
			if met:
				if not blows.has(met):
					blows[met] = PackedVector3Array()
			elif clear > 0.0:
				band.slack = minf(band.slack, clear)
				continue
			var n: int = _shatter(band, k, xf)
			_spread = AABB(p, Vector3.ZERO) if _down == 0 else _spread.expand(p)
			_at += p * n
			_down += n
			_crushed += n
			for one: int in (n if met else 0):
				blows[met].append(building.to_global(p + v.normalized() * high))
			if met == null and c >= 0 and _tops[c] >= 0 and floors > 1:
				_hits[c] += crush * n
				while _hits[c] >= 1.0 and _tops[c] >= 0:
					_hits[c] -= 1.0
					var under: int = g.idx(x, _tops[c], z)
					if building.stubs.has(under):
						break
					g.kill(under)
					killed.append(under)
					last = p
					while _tops[c] >= 0 and not g.is_alive(g.idx(x, _tops[c], z)):
						_tops[c] -= 1
			if WorkScheduler.enabled and Time.get_ticks_usec() - t0 > SLICE:
				band.slack = 0.0
				break
		for met: Building in blows:
			var all: float = bands.reduce(func(sum: float, b: Band) -> float: return sum + b.left, float(blows[met].size()))
			var v: Vector3 = vel + (axis * spin).cross(xf * band.box.get_center() - pivot)
			var behind: float = clampf(all / float(blows[met].size()), 1.0, DEPTH)
			var spent: float = met.rammed(blows[met], building.global_basis * v, building.cell_mass() * behind)
			var slowed: float = sqrt(maxf(1.0 - spent / maxf(0.5 * all * building.cell_mass() * v.length_squared(), 1.0), 0.25))
			vel *= slowed
			spin *= slowed
		WorkScheduler.charge(&"wreck", Time.get_ticks_usec() - t0)
		if band.left == 0:
			band.node.queue_free()
	if _crushed * 2 >= g.nx * g.nz and not bands.is_empty():  # what was in the rooms is pressed out on all sides
		_crushed = 0
		var front: Vector3 = transform * (bands[0].node.transform * bands[0].box.get_center())
		if not building._dust_pulsed:
			building._enter_collapse_stage(&"dust_pulse")
		_puffs += 1
		for side: int in [_puffs % 4, (_puffs + 2) % 4]:
			var out := Vector3(BuildingGrid.DIRS[side].x, 0.0, BuildingGrid.DIRS[side].y)
			var from: Vector3 = Vector3(front.x, maxf(front.y - bands[0].box.size.y * 0.5, 2.0), front.z) + out * Vector3(bands[0].box.size.x, 0.0, bands[0].box.size.z) * 0.5
			VfxManager.spawn(&"dust_cloud", building.to_global(from), building.global_basis * (out + Vector3.UP * 0.3), 0.8)
	if not killed.is_empty():
		vel.y *= 1.0 - 0.15 * minf(float(killed.size()) / float(g.nx * g.nz), 1.0)
		building._on_cells_destroyed(killed, building.to_global(last), g.cell.x)
	bands = bands.filter(func(b: Band) -> bool: return b.left > 0)
	if _down >= (maxi(g.nx * g.nz * building.layout.section_floors, 24) if _landed else 12) or (_down >= 6 and bands.is_empty()):
		_landed = true
		var mid: Vector3 = _at / float(_down)
		building._land(Vector3(mid.x, maxf(mid.y - high.y, 0.0), mid.z), Vector2(_spread.size.x + g.cell.x, _spread.size.z + g.cell.z) * 0.5, _down, -vel.y)
		_at = Vector3.ZERO
		_down = 0


## Cell `k` of a band breaks where it is, its walls and floors often in one
## with those of the cells beside it and above. How many cells that empties.
func _shatter(band: Band, k: int, xf: Transform3D) -> int:
	var was: int = band.left
	var hard: float = clampf((absf(vel.y) + spin * _long) * 0.05, 0.4, 1.6)
	var rng: RandomNumberGenerator = building._rng
	var out: Vector3 = (xf * band.at[k] - xf * band.box.get_center()) * Vector3(1.0, 0.0, 1.0)
	while not band.held[k].is_empty():
		var h: Array = band.held[k][-1]
		var piece: String = building._piece_name(h[0] as int)
		var flat: bool = piece in Wreckage.SLABS
		# Of its floors every third shows: the others are the heap, and would never be seen.
		if not bool(h[4]) and rng.randf() > 0.34:
			_take(band, k, h)
			continue
		var v: Vector3 = (out.normalized() * rng.randf_range(1.5, 9.0) + Vector3.UP * rng.randf_range(0.0, 4.0)) * hard + vel * Vector3(0.6, 0.0, 0.6)
		var n := Vector2i.ZERO
		if (flat or piece in Wreckage.WALLS) and rng.randf() > BROKEN:
			n = Vector2i(1 + int(rng.randf() < 0.55), 1 + int(rng.randf() < 0.4))
		if h[0] >= Building.Part.EAVE:
			v -= out.normalized() * 6.0 * hard  # a roof folds in
		elif flat and building.structure.racks and building.structure.ductility > 0.0:
			v.y += rng.randf_range(1.0, 8.0) * hard  # sheet metal sails
		if not others.is_empty():
			v = _short_of(xf * band.at[k], v)
		var turn: Basis = (h[2] as Transform3D).basis
		var along: Vector3 = turn.x * building.grid.cell.x
		var up: Vector3 = turn.z * building.grid.cell.z if flat else Vector3.UP * building.grid.cell.y
		for a: int in maxi(n.x, 1):
			for b: int in maxi(n.y, 1):
				var j: int = k if a + b == 0 else _cell_at(band, band.at[k] + along * a + up * b)
				if j < 0:
					continue
				for g: Array in band.held[j]:
					if g[0] != h[0] and not (piece in Wreckage.WALLS and building._piece_name(g[0] as int) in Wreckage.WALLS) or not (g[2] as Transform3D).basis.is_equal_approx(turn):
						continue
					_take(band, j, g)
					var at: Transform3D = xf * (g[2] as Transform3D)
					at.basis = (xf.basis * turn).orthonormalized()
					building._wreckage().burst(building._piece_name(g[0] as int), at, h[3] as float, building.global_basis * v, 0.0,
						Vector2i(n.x - 1 - 2 * a, n.y - 1 - 2 * b) if n != Vector2i.ZERO else Wreckage.ALONE)
					break
	return was - band.left


## What flies from `p` lands before the houses across the street, not in them.
func _short_of(p: Vector3, v: Vector3) -> Vector3:
	var flat := Vector3(v.x, 0.0, v.z) * (v.y + sqrt(v.y * v.y + 2.0 * Wreckage.PULL * maxf(p.y, 0.0))) / Wreckage.PULL
	flat *= 1.61  # the quickest of its fragments, and how far they slide (wreck.gdshaderinc)
	var part: float = 1.0
	var room := Vector3(3.0, 1000.0, 3.0)
	for k: int in others.size():
		var box := AABB(_boxes[k].position - room, _boxes[k].size + room * 2.0)
		var from: Vector3 = _into[k] * p
		var hit: Variant = null if box.has_point(from) else box.intersects_segment(from, _into[k] * (p + flat))
		if hit != null and is_instance_valid(others[k]) and others[k].grid.alive_count > 0:
			part = minf(part, from.distance_to(hit as Vector3) / maxf(flat.length(), 0.01))
	return Vector3(v.x * part, v.y, v.z * part)


## The live cell of a band whose middle is at `p`, or -1.
func _cell_at(band: Band, p: Vector3) -> int:
	for j: int in band.at.size():
		if not band.held[j].is_empty() and band.at[j].distance_squared_to(p) < 0.25:
			return j
	return -1


## One that still holds something beside, over or under cell `k`, or -1.
func _cell_near(band: Band, k: int) -> int:
	for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var j: int = _cell_at(band, band.at[k] + d * building.grid.cell)
		if j >= 0:
			return j
	return -1


func _take(band: Band, k: int, h: Array) -> void:
	(band.meshes[h[0]] as MultiMesh).set_instance_transform(h[1] as int, Building.HIDDEN)
	band.held[k].erase(h)
	if not band.held[k].is_empty():
		return
	band.left -= 1
	if k == band.prop_on:
		building.break_prop(band.prop, vel)


## Someone's limb is in its way (a ball in the building's space): what it meets
## goes to bits. How many cells.
func touch(p: Vector3, r: float) -> int:
	var n: int = 0
	if not reaches(p, r):
		return n
	r += vel.length() * 0.02 + spin * _long * 0.02
	var mine: Vector3 = transform.affine_inverse() * p
	for band: Band in bands:
		if band.left == 0:
			continue
		var q: Vector3 = band.node.transform.affine_inverse() * mine
		if not band.box.grow(r).has_point(q):
			continue
		var xf: Transform3D = transform * band.node.transform
		for k: int in band.at.size():
			if not band.held[k].is_empty() and ((q - band.at[k]).abs() - building.grid.cell * 0.5).max(Vector3.ZERO).length_squared() < r * r:
				n += _shatter(band, k, xf)
	return n


## Whether that ball may.
func reaches(p: Vector3, r: float) -> bool:
	return p.distance_to(position) < _round + r + (vel.length() + spin * _long) * 0.02


## The buildings it can reach.
func _look_round() -> void:
	var far: float = building.footprint_size().length() * 0.5 + building.height()
	for b: Building in building.city.buildings:
		if b != building and is_instance_valid(b) and b.global_position.distance_to(building.global_position) < far + b.footprint_size().length() * 0.5:
			others.append(b)
			_into.append(b.global_transform.affine_inverse() * building.global_transform)
			var foot := Vector3(b.footprint_size().x, 0.0, b.footprint_size().y)
			_boxes.append(AABB(foot * -0.5, foot + Vector3.UP * b.height()))


## Those of them a band is at: [building, from this one's space into its].
## The band's slack ends where the next one begins.
func _beside(band: Band, xf: Transform3D) -> Array[Array]:
	var out: Array[Array] = []
	var cell: Vector3 = building.grid.cell * 0.5
	var mine := AABB(band.box.position - cell, band.box.size + cell * 2.0)
	for k: int in others.size():
		var at: AABB = (_into[k] * xf) * mine
		var d: float = (at.position - _boxes[k].end).max(_boxes[k].position - at.end).max(Vector3.ZERO).length()
		if d >= band.slack:
			continue
		var b: Building = others[k] if is_instance_valid(others[k]) else null
		if b == null or b.grid.alive_count == 0:
			continue
		if d <= 0.0:
			out.append([b, _into[k]])
		band.slack = minf(band.slack, maxf(d, 0.7))
	return out


## Whom of `near` the cell at `p`, on its way at `v`, runs into.
func _runs_into(near: Array[Array], p: Vector3, v: Vector3) -> Building:
	var way: Vector3 = v.normalized() * building.grid.cell * 0.5
	var side := Vector3(v.x, 0.0, v.z).normalized() * building.grid.cell.x * (0.5 if Vector2(v.x, v.z).length() > 1.0 else 0.0)
	for n: Array in near:
		var b: Building = n[0]
		for at: Vector3 in [p, p + way, p + side]:
			var c: Vector3i = b.grid.cell_of((n[1] as Transform3D) * at)
			if b.grid.inside(c.x, c.y, c.z) and b.grid.is_alive(b.grid.idx(c.x, c.y, c.z)):
				return b
	return null


## The upper half goes its own way, a little behind; the break sheds what was in it.
func _split() -> void:
	var cut: int = clampi(roundi(float(bands.size()) * building._rng.randf_range(0.4, 0.6)), 1, bands.size() - 1)
	while cut > 1 and bands[cut].box.position.y == bands[cut - 1].box.position.y:  # between floors
		cut -= 1
	var upper := FallingPart.new()
	upper.name = "FallingPart"
	upper.building = building
	upper.pull = pull
	upper.axis = axis
	upper.lean = lean
	breaks += building._rng.randf_range(0.12, 0.3)
	upper.breaks = lean + building._rng.randf_range(0.12, 0.3)
	upper._long = _long * 0.5
	upper._columns()
	upper.others = others
	upper._into = _into
	upper._boxes = _boxes
	building.add_child(upper)
	building.falling.append(upper)
	var mine: Array[Band] = bands.slice(0, cut)
	upper.bands = bands.slice(cut)
	bands = mine
	var about: Vector3 = _middle(upper.bands)
	upper.transform = transform.translated_local(about)
	upper.vel = vel + (axis * spin).cross(basis * about) if hinge.is_empty() else (axis * spin).cross(upper.position - (hinge["hinge"] as Vector3))
	upper.spin = spin * building._rng.randf_range(0.55, 0.85)
	for b: Band in upper.bands:
		b.node.reparent(upper)
	upper.floors = roundi(floors * float(upper.bands.size()) / float(upper.bands.size() + bands.size()))
	floors -= upper.floors
	_long *= 0.5
	var torn: Band = upper.bands[0]
	var xf: Transform3D = upper.transform * torn.node.transform
	for k: int in torn.at.size():
		if torn.at[k].y < torn.box.position.y + building.grid.cell.y and building._rng.randf() < 0.6:
			upper._shatter(torn, k, xf)
	VfxManager.spawn(&"dust_cloud", building.global_transform * (xf * torn.box.get_center()), Vector3.UP, 1.4)
	AudioManager.play_world_delayed(building.structure.break_sound, global_position, 60.0)


func _middle(of: Array[Band]) -> Vector3:
	var box: AABB = of[0].node.transform * of[0].box
	for b: Band in of:
		box = box.merge(b.node.transform * b.box)
	return box.get_center()
