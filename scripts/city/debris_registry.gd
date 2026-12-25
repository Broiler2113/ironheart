class_name DebrisRegistry
extends RefCounted
## Every debris piece a mission makes (spec v2.3 5.1-5.5), kept for good.
## A piece is Active (a rigid body in DebrisPool), Frozen (a resting piece
## at least `big` m across: a record drawn by MultiMesh with its own static
## collider) or Baked (a smaller resting piece: a record drawn by MultiMesh
## that raises its cell's rubble heightfield). Nothing leaves:
## created == active + frozen + baked at all times; waking a record turns it
## back into an Active body. Records live per 32 m cell in the MultiMesh
## buffer layout (3x4 transform rows, then RGBA: 64 bytes a piece), in the
## pool's space (map coordinates). Alpha 0 marks a piece that lies up on a
## floor or a crag: it raises no heightfield (that would be a hill as high as
## its floor) and falls when the floor goes (`take_held`). A cell whose chunk streams out is
## packed (compressed) and comes back byte for byte.

const CELL: float = 32.0
const STRIDE: int = 16  ## floats per record
## Heightfield samples per cell side, 1 m apart (the shape's own spacing).
const HF: int = 33


class Cell:
	var key := Vector2i.ZERO
	var small := PackedFloat32Array()  ## Baked records
	var big := PackedFloat32Array()  ## Frozen records
	var heights := PackedFloat32Array()  ## HF x HF metres above y = 0; empty: flat
	var packed := PackedByteArray()  ## compressed small + big while streamed out
	var packed_counts := Vector2i.ZERO  ## (small, big) records in `packed`
	var held: int = 0  ## records that lie up on something


var big: float = 1.5  ## m: largest side from which a piece is Frozen, not Baked
var slope: float = 1.0  ## heightfield: most rise per metre around a heap
var created: int = 0
var active: int = 0
var frozen: int = 0
var baked: int = 0
var cells: Dictionary = {}  ## Vector2i -> Cell
var land: BiomeSim = null  ## whose ponds' beds lie below 0 (BiomeWorld)


static func key_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


## A new piece in flight.
func spawned() -> void:
	created += 1
	active += 1


## A piece in flight broke into its next fracture level: its children are
## counted as they are made (spawned / put_new), so it is taken off.
func replaced() -> void:
	created -= 1
	active -= 1


## A resting piece becomes a record; its cell's key.
func add(xf: Transform3D, color: Color) -> Vector2i:
	active -= 1
	return put(xf, color)


## Stores a record without touching `active` (a woken piece's way back is
## add(); this is for records that never had a body).
func put(xf: Transform3D, color: Color) -> Vector2i:
	var k: Vector2i = key_of(xf.origin)
	var c: Cell = cell(k)
	var b: Basis = xf.basis
	var r := PackedFloat32Array([b.x.x, b.y.x, b.z.x, xf.origin.x, b.x.y, b.y.y, b.z.y, xf.origin.y,
		b.x.z, b.y.z, b.z.z, xf.origin.z, color.r, color.g, color.b, color.a])
	c.held += int(color.a < 0.5)
	if size_of(xf.basis) >= big:
		c.big.append_array(r)
		frozen += 1
	else:
		c.small.append_array(r)
		baked += 1
		c.heights = PackedFloat32Array()  # stale: heights() rebuilds it
	return k


## Records made without a body (a test fill, a perf load): counts as created.
func put_new(xf: Transform3D, color: Color) -> Vector2i:
	created += 1
	return put(xf, color)


func cell(k: Vector2i) -> Cell:
	if not cells.has(k):
		var c := Cell.new()
		c.key = k
		cells[k] = c
	var out: Cell = cells[k]
	if not out.packed.is_empty():
		unpack(k)
	return out


## Records in a packed array.
static func count(a: PackedFloat32Array) -> int:
	@warning_ignore("integer_division")
	return a.size() / STRIDE


static func size_of(b: Basis) -> float:
	return maxf(b.x.length(), maxf(b.y.length(), b.z.length()))


static func record_xf(a: PackedFloat32Array, i: int) -> Transform3D:
	var o: int = i * STRIDE
	return Transform3D(Vector3(a[o], a[o + 4], a[o + 8]), Vector3(a[o + 1], a[o + 5], a[o + 9]),
		Vector3(a[o + 2], a[o + 6], a[o + 10]), Vector3(a[o + 3], a[o + 7], a[o + 11]))


static func record_color(a: PackedFloat32Array, i: int) -> Color:
	var o: int = i * STRIDE + 12
	return Color(a[o], a[o + 1], a[o + 2], a[o + 3])


## Takes up to `n` records whose centres are within `radius` of `center`,
## largest first (only those under `big` when `small_only`), out of the
## loaded cells; they count as Active again. Each: {"xf", "color"}.
func take(center: Vector3, radius: float, n: int, small_only: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if n <= 0:
		return out
	# Candidates as (cell, which, index) with their largest side squared.
	var found_c: Array[Cell] = []
	var found_w := PackedInt32Array()
	var found_i := PackedInt32Array()
	var found_s := PackedFloat32Array()
	var lo: Vector2i = key_of(center - Vector3(radius, 0.0, radius))
	var hi: Vector2i = key_of(center + Vector3(radius, 0.0, radius))
	var r2: float = radius * radius
	for x: int in range(lo.x, hi.x + 1):
		for z: int in range(lo.y, hi.y + 1):
			var c: Cell = cells.get(Vector2i(x, z)) as Cell
			if c == null or not c.packed.is_empty():
				continue
			for which: int in (1 if small_only else 2):
				var a: PackedFloat32Array = c.small if which == 0 else c.big
				for i: int in count(a):
					var o: int = i * STRIDE
					var dx: float = a[o + 3] - center.x
					var dy: float = a[o + 7] - center.y
					var dz: float = a[o + 11] - center.z
					if dx * dx + dy * dy + dz * dz > r2:
						continue
					found_c.append(c)
					found_w.append(which)
					found_i.append(i)
					found_s.append(maxf(a[o] * a[o] + a[o + 4] * a[o + 4] + a[o + 8] * a[o + 8], maxf(
						a[o + 1] * a[o + 1] + a[o + 5] * a[o + 5] + a[o + 9] * a[o + 9], a[o + 2] * a[o + 2] + a[o + 6] * a[o + 6] + a[o + 10] * a[o + 10])))
	if found_s.is_empty():
		return out
	# The n largest: a native sort for the cut-off, then a pass (ties may
	# give a few more than n; they are trimmed).
	var cut: float = -1.0
	if found_s.size() > n:
		var sorted: PackedFloat32Array = found_s.duplicate()
		sorted.sort()
		cut = sorted[sorted.size() - n]
	var picks: Array[int] = []
	for j: int in found_s.size():
		if found_s[j] >= cut:
			picks.append(j)
	picks.sort_custom(func(p: int, q: int) -> bool: return found_s[p] > found_s[q])
	picks.resize(mini(picks.size(), n))
	var drop: Dictionary = {}  # Cell -> [small indices, big indices]
	for j: int in picks:
		var c: Cell = found_c[j]
		var which: int = found_w[j]
		var i: int = found_i[j]
		var a: PackedFloat32Array = c.small if which == 0 else c.big
		out.append({"xf": record_xf(a, i), "color": record_color(a, i)})
		c.held -= int(a[i * STRIDE + 15] < 0.5)
		if not drop.has(c):
			drop[c] = [PackedInt32Array(), PackedInt32Array()]
		(drop[c][which] as PackedInt32Array).append(i)
		if which == 0:
			baked -= 1
		else:
			frozen -= 1
		active += 1
	for c: Cell in drop:
		c.small = _without(c.small, drop[c][0] as PackedInt32Array)
		c.big = _without(c.big, drop[c][1] as PackedInt32Array)
		if not (drop[c][0] as PackedInt32Array).is_empty():
			c.heights = PackedFloat32Array()
	return out


## Looks at up to `n` of loaded cell k's pieces that lie up on something, from
## record `from` down (the small ones count first, then the big ones): those
## for which `falls` (centre, half height) is true go into `out` and count as
## Active again. Returns the record it got down to; 0: all of them seen.
func take_held(k: Vector2i, from: int, n: int, falls: Callable, out: Array[Dictionary]) -> int:
	var c: Cell = cells.get(k) as Cell
	if c == null or c.held == 0 or not c.packed.is_empty():
		return 0
	var smalls: int = count(c.small)
	var at: int = mini(from, smalls + count(c.big))
	var gone_small := PackedInt32Array()
	var gone_big := PackedInt32Array()
	while at > 0 and n > 0:
		at -= 1
		var a: PackedFloat32Array = c.small if at < smalls else c.big
		var i: int = at if at < smalls else at - smalls
		if a[i * STRIDE + 15] > 0.5:
			continue
		n -= 1
		var xf: Transform3D = record_xf(a, i)
		if falls.call(xf.origin, half_height(xf.basis)):
			out.append({"xf": xf, "color": record_color(a, i)})
			if at < smalls:
				gone_small.append(i)
			else:
				gone_big.append(i)
	c.held -= gone_small.size() + gone_big.size()
	active += gone_small.size() + gone_big.size()
	baked -= gone_small.size()
	frozen -= gone_big.size()
	# The last record moves into each hole: one seen already.
	c.small = _without(c.small, gone_small)
	c.big = _without(c.big, gone_big)
	return at


## Half the height of a unit cube under `b`.
static func half_height(b: Basis) -> float:
	return 0.5 * (absf(b.x.y) + absf(b.y.y) + absf(b.z.y))


## Removes records by index: the last record moves into each hole, highest
## index first (order is not kept; the records are).
static func _without(a: PackedFloat32Array, gone: PackedInt32Array) -> PackedFloat32Array:
	if gone.is_empty():
		return a
	gone.sort()
	var last: int = count(a) - 1
	for g: int in range(gone.size() - 1, -1, -1):
		var i: int = gone[g]
		if i != last:
			for f: int in STRIDE:
				a[i * STRIDE + f] = a[last * STRIDE + f]
		last -= 1
	a.resize((last + 1) * STRIDE)
	return a


## The cell's rubble heightfield (HF x HF, 1 m apart from the cell's corner),
## built from its Baked pieces' tops and ramped down at `slope` around each
## heap so a mech walks up it. Empty when the cell has no Baked pieces on the
## ground.
func heights(c: Cell) -> PackedFloat32Array:
	if not c.heights.is_empty() or c.small.is_empty():
		return c.heights
	var h: PackedFloat32Array = land.beds(c.key * int(CELL), Vector2i(HF, HF)) if land else PackedFloat32Array()
	h.resize(HF * HF)
	var origin := Vector2(c.key) * CELL
	var a: PackedFloat32Array = c.small
	var any: bool = false
	for i: int in count(a):
		var o: int = i * STRIDE
		if a[o + 15] < 0.5:
			continue
		any = true
		# The rotated box's half extents on x, z and up (its columns' spans).
		var hx: float = 0.5 * (absf(a[o]) + absf(a[o + 1]) + absf(a[o + 2]))
		var hy: float = 0.5 * (absf(a[o + 4]) + absf(a[o + 5]) + absf(a[o + 6]))
		var hz: float = 0.5 * (absf(a[o + 8]) + absf(a[o + 9]) + absf(a[o + 10]))
		var top: float = a[o + 7] + hy
		var x0: int = clampi(ceili(a[o + 3] - hx - origin.x), 0, HF - 1)
		var x1: int = clampi(floori(a[o + 3] + hx - origin.x), 0, HF - 1)
		var z0: int = clampi(ceili(a[o + 11] - hz - origin.y), 0, HF - 1)
		var z1: int = clampi(floori(a[o + 11] + hz - origin.y), 0, HF - 1)
		if x1 < x0 or z1 < z0:  # smaller than the grid: its nearest sample
			x0 = clampi(roundi(a[o + 3] - origin.x), 0, HF - 1)
			z0 = clampi(roundi(a[o + 11] - origin.y), 0, HF - 1)
			x1 = x0
			z1 = z0
		for z: int in range(z0, z1 + 1):
			for x: int in range(x0, x1 + 1):
				h[z * HF + x] = maxf(h[z * HF + x], top)
	if not any:
		return PackedFloat32Array()
	# Ramps: a forward and a backward chamfer sweep (rise <= slope per metre).
	var diag: float = slope * sqrt(2.0)
	for pass_i: int in 2:
		var step: int = 1 if pass_i == 0 else -1
		var zs: Array = range(HF) if step == 1 else range(HF - 1, -1, -1)
		var xs: Array = range(HF) if step == 1 else range(HF - 1, -1, -1)
		for z: int in zs:
			for x: int in xs:
				var v: float = h[z * HF + x]
				var px: int = x - step
				var pz: int = z - step
				if px >= 0 and px < HF:
					v = maxf(v, h[z * HF + px] - slope)
				if pz >= 0 and pz < HF:
					v = maxf(v, h[pz * HF + x] - slope)
					if px >= 0 and px < HF:
						v = maxf(v, h[pz * HF + px] - diag)
				h[z * HF + x] = v
	c.heights = h
	return h


## Rubble depth (m) at a point: the heightfield sample under it.
func depth_at(p: Vector3) -> float:
	var c: Cell = cells.get(key_of(p)) as Cell
	if c == null or not c.packed.is_empty() or c.small.is_empty():
		return 0.0
	var h: PackedFloat32Array = heights(c)
	if h.is_empty():
		return 0.0
	var x: int = clampi(roundi(p.x - float(c.key.x) * CELL), 0, HF - 1)
	var z: int = clampi(roundi(p.z - float(c.key.y) * CELL), 0, HF - 1)
	return h[z * HF + x] - (land.bed(Vector2(c.key) * CELL + Vector2(x, z)) if land else 0.0)


## Packs a cell for a streamed-out chunk (spec 5.5). Counts stay.
func pack(k: Vector2i) -> void:
	var c: Cell = cells.get(k) as Cell
	if c == null or not c.packed.is_empty() or (c.small.is_empty() and c.big.is_empty()):
		return
	c.packed_counts = Vector2i(count(c.small), count(c.big))
	var raw: PackedByteArray = c.small.to_byte_array()
	raw.append_array(c.big.to_byte_array())
	c.packed = raw.compress(FileAccess.COMPRESSION_ZSTD)
	c.small = PackedFloat32Array()
	c.big = PackedFloat32Array()
	c.heights = PackedFloat32Array()


func unpack(k: Vector2i) -> void:
	var c: Cell = cells.get(k) as Cell
	if c == null or c.packed.is_empty():
		return
	var n_small: int = c.packed_counts.x * STRIDE * 4
	var raw: PackedByteArray = c.packed.decompress(n_small + c.packed_counts.y * STRIDE * 4, FileAccess.COMPRESSION_ZSTD)
	c.small = raw.slice(0, n_small).to_float32_array()
	c.big = raw.slice(n_small).to_float32_array()
	c.packed = PackedByteArray()


## A hash of the records in the cells of `rect` (map x/z), packed or not.
func hash_area(rect: Rect2) -> int:
	var lo: Vector2i = key_of(Vector3(rect.position.x, 0.0, rect.position.y))
	var hi: Vector2i = key_of(Vector3(rect.end.x, 0.0, rect.end.y))
	var h: int = 0
	for x: int in range(lo.x, hi.x + 1):
		for z: int in range(lo.y, hi.y + 1):
			var c: Cell = cells.get(Vector2i(x, z)) as Cell
			if c == null:
				continue
			var raw: PackedByteArray = c.packed.decompress(c.packed_counts.x * STRIDE * 4 + c.packed_counts.y * STRIDE * 4, FileAccess.COMPRESSION_ZSTD) if not c.packed.is_empty() \
				else c.small.to_byte_array() + c.big.to_byte_array()
			h = hash([h, x, z, raw.size(), hash(raw)])
	return h


## Records in RAM, packed cells at their compressed size.
func bytes() -> int:
	var n: int = 0
	for c: Cell in cells.values():
		n += c.small.size() * 4 + c.big.size() * 4 + c.heights.size() * 4 + c.packed.size()
	return n


func records() -> int:
	return frozen + baked
