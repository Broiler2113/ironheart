class_name GlassFilm
extends RefCounted
## What sticks to the windows (spec v2.9 5): blood, acid, mud and oil, as drops that
## hit the glass where they cross it. A drop flattens; what the glass cannot
## hold gathers into beads, which run the way gravity and the airflow push
## them, take in the drops they meet, leave a trail and stop once too small.
## The blade takes the fresh, smears some of it, and gets nothing dry off
## unless the washer runs. How much lies where is kept here, on a grid of CELL
## m; shaders/glass_film.glsl paints the picture, a layer a pane, from the same
## drops, runs and strokes. All in metres from a pane's top left, y down.

enum Fluid { BLOOD, ACID, MUD, OIL }
enum Arms { LEFT = 1, RIGHT = 2, BOTH = 3 }  ## the wipers a pane has (shaders/wiper.gdshaderinc)
enum Stamp { DROP, RUN }

const SIZE := Vector2i(1024, 640)  ## texels a pane
const TILE: int = 64
const FLOATS: int = 12  ## a stamp's
const STAMPS_A_FRAME: int = 4096
const CELL: float = 0.05
const HOLD: float = 0.0012  ## m of it a cell holds before the rest gathers
const LEAVES: float = 0.4  ## of what is too much, the rest splashes off
const CRIT: float = 0.0085  ## m half width of the smallest bead that runs down
const WIDEST: float = 0.042
const TRAIL: float = 0.0004  ## m thick a run leaves behind
const SPEED: float = 0.5  ## m/s of one twice as wide as that
const FASTEST: float = 2.4
const BEADS: int = 72
const AIR: float = 0.0007  ## g of push per (m/s)2 of wind
const DRIES := Vector2(18.0, 40.0)  ## s: from then on the dry blade gets less and less off (glass_film.glsl)
const MOST: float = 0.65  ## share of a window blood may cover (spec max_world_obscuration)


class Pane:
	var size: Vector2
	var nx: int
	var ny: int
	var held := PackedFloat32Array()  ## m3
	var cover := PackedFloat32Array()  ## share of the cell it covers
	var born := PackedFloat32Array()
	var fluid := PackedByteArray()
	var under := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])  ## cells covered by each fluid
	var arms: int
	var turns: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]  ## how far round each arm is over a cell, or -1
	var push := Vector2(0.0, 1.0)  ## what runs is pushed so hard (g)
	var wind := Vector3.ZERO  ## m/s, z straight on

	func _init(p_size: Vector2, p_arms: int) -> void:
		size = p_size
		arms = p_arms
		nx = maxi(ceili(size.x / CELL), 1)
		ny = maxi(ceili(size.y / CELL), 1)
		held.resize(nx * ny)
		cover.resize(nx * ny)
		born.resize(nx * ny)
		fluid.resize(nx * ny)
		for y: int in ny:
			for x: int in nx:
				for i: int in 2:
					var q: Vector2 = round_at(Vector2((x + 0.5) / nx, (y + 0.5) / ny), i)
					turns[i].append(q.x if q.x <= 1.0 and q.y <= reach() else -1.0)

	## Where arm `i` stands beside the pane, how long it is and how far it turns (wiper.gdshaderinc).
	func side() -> float:
		return size.x / size.y * (0.12 if arms == Arms.BOTH else 0.06)

	func reach() -> float:
		return Vector2(size.x / size.y * (0.5 if arms == Arms.BOTH else 1.0) - side(), 1.02).length()

	func most() -> float:
		return acos(-side() / reach())

	## Of a place on the pane: how far round arm `i` it is (0 to 1), and how far out (pane heights).
	func round_at(uv: Vector2, i: int) -> Vector2:
		var q := Vector2((1.0 - uv.x if i == 1 else uv.x) * size.x / size.y - side(), 1.08 - uv.y)
		return Vector2(q.angle() / most() if arms >> i & 1 else 2.0, q.length())

	## Whether a blade on its way from `a` to `b` comes over cell `c`.
	func under_blade(c: int, a: float, b: float) -> bool:
		return (turns[0][c] >= minf(a, b) and turns[0][c] <= maxf(a, b)) or (turns[1][c] >= minf(a, b) and turns[1][c] <= maxf(a, b))

	func lay(c: int, much: float, what: int) -> void:
		under[fluid[c]] -= cover[c]
		cover[c] = clampf(much, 0.0, 1.0)
		fluid[c] = what
		under[what] += cover[c]

	## Whether more may land in cell `c`: enough must stay to see through.
	func takes(c: int) -> bool:
		return cover[c] > 0.6 or not full()

	func full() -> bool:
		return under[0] + under[1] + under[2] + under[3] > MOST * cover.size()

	func cell(at: Vector2) -> int:
		if at.x < 0.0 or at.y < 0.0 or at.x >= size.x or at.y >= size.y:
			return -1
		return mini(int(at.y / CELL), ny - 1) * nx + mini(int(at.x / CELL), nx - 1)


class Bead:
	var pane: int
	var at: Vector2
	var volume: float
	var fluid: int
	var own: int
	var gone: float = 0.0  ## m


var panes: Array[Pane] = []
var time: float = 0.0
var flows: bool = true  ## Gore Reduced: it stays where it lands
var jolt: float = 0.0  ## 0..1: jets shake the runs from side to side
## For the ear, until the Cockpit has played it: how hard drops of each fluid came down (m2 x (m/s)2),
## and how much ran off the lower edge (m3).
var struck := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var dripped: float = 0.0
var _beads: Array[Bead] = []
var _due: Array[PackedFloat32Array] = []  ## drops on their way: when, pane, at, way, drawn, radius, fierce, own, fluid
var _stamps: Dictionary[int, PackedFloat32Array] = {}  ## pane * 256 + tile -> what is painted there next
var _strokes: Array[PackedFloat32Array] = []  ## from, to, washer
var _rng := RandomNumberGenerator.new()

var _rd: RenderingDevice = null
var _rids: Array[RID] = []  ## film, was, sampler, buffer, shader; the set and the pipeline go with them
var _set := RID()
var _pipeline := RID()
var shown: Texture2DArrayRD = null


func _init(p_seed: int = 1) -> void:
	_rng.seed = p_seed


## `drawn`: with a picture (`shown`), not only the numbers. `arms`: each pane's
## wipers; a window's two where it does not say.
func use(sizes: Array[Vector2], drawn: bool, arms: Array[int] = []) -> void:
	_forget()
	panes.clear()
	_beads.clear()
	_due.clear()
	_stamps.clear()
	_strokes.clear()
	for i: int in sizes.size():
		panes.append(Pane.new(sizes[i], arms[i] if i < arms.size() else int(Arms.BOTH)))
	_rd = RenderingServer.get_rendering_device() if drawn else null
	if _rd:
		shown = Texture2DArrayRD.new()
		RenderingServer.call_on_render_thread(_make.bind(maxi(panes.size(), 2)))


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not _rids.is_empty():  # its own functions are gone by now
		RenderingServer.call_on_render_thread(GlassFilm._give_back.bind(_rids, shown))


func _forget() -> void:
	if not _rids.is_empty():
		RenderingServer.call_on_render_thread(GlassFilm._give_back.bind(_rids.duplicate(), shown))
		_rids.clear()
	_set = RID()


# --- what lands ---------------------------------------------------------------------

## A parcel's drops (BloodGouts.pattern) reach pane `k`, their middle at `at`,
## `way` its speed (pane space: x right, y up, z in), `turn`: the world's axes
## to the pane's. Those beside the pane hit the frame.
func land(k: int, at: Vector2, way: Vector3, size: float, spread: float, seed_of: int, turn: Basis, fluid: Fluid = Fluid.BLOOD) -> void:
	var drops: PackedVector4Array = BloodGouts.pattern(seed_of)
	way.z = maxf(way.z, 0.3)
	var flat := Vector2(way.x, -way.y)
	var slant: float = way.length() / way.z
	for i: int in drops.size():
		var d: Vector4 = drops[i]
		var o: Vector3 = turn * Vector3(d.x, d.y, d.z) * spread
		var lag: float = -o.z / way.z
		var to: Vector2 = at + Vector2(o.x + way.x * lag, -o.y - way.y * lag)
		if panes[k].cell(to) >= 0:
			_due.append(PackedFloat32Array([time + clampf(lag, -0.06, 0.12) + 0.06, k, to.x, to.y, flat.x, flat.y, slant, size * d.w,
				clampf(sqrt(size * d.w) * way.z / 5.0, 0.0, 1.0), BloodField.scramble(seed_of * 64 + i + 7) & 0xFFFFFF, fluid]))


func _drop(k: int, at: Vector2, flat: Vector2, slant: float, r: float, fierce: float, own: int, fluid: int) -> void:
	var pane: Pane = panes[k]
	struck[fluid] += r * fierce * fierce * 25.0
	var drawn: float = minf(slant, 5.0)
	var wide: float = r * (1.3 + 0.9 * fierce) * pow(drawn, -0.25)
	var c: int = pane.cell(at)
	if c < 0 or not pane.takes(c):
		return  # it runs off what is there already
	if pane.full():
		wide = minf(wide, CELL * 0.4)
	var way: Vector2 = flat.normalized() if flat.length_squared() > 0.0001 else Vector2.DOWN
	var long: float = wide * drawn
	_stamp(k, at, long * 2.8, [at.x, at.y, Stamp.DROP, fluid, way.x, way.y, drawn, wide, fierce * clampf(r / 0.03, 0.12, 0.7), own, clampf(r * 45.0, 0.05, 1.1), time])
	var volume: float = 4.18879 * r * r * r
	var area: float = PI * wide * long * 1.35  # its rays too
	var kept: float = minf(volume, area * HOLD)
	var rest: float = (volume - kept) * LEAVES
	# Spread over the cells it covers.
	var n: int = ceili(minf(wide, 0.5) / CELL - 0.5)
	var each: float = 1.0 / ((2 * n + 1) * (2 * n + 1))
	for y: int in range(-n, n + 1):
		for x: int in range(-n, n + 1):
			_wet(pane, pane.cell(at + Vector2(x, y) * CELL), kept * each, area * each, fluid)
	if pane.held[c] > CELL * CELL * HOLD:  # neighbours that touch become one, more than the glass can hold
		rest += pane.held[c] * 0.7
		pane.held[c] *= 0.3
	if fluid == Fluid.MUD or not flows:
		return
	var many: int = clampi(ceili(wide / 0.045), 1, 3)
	for i: int in many:
		_gather(k, at + Vector2((float(i) + 0.5) / many - 0.5, 0.4) * wide * 1.5, rest / many, fluid)


func _wet(pane: Pane, c: int, volume: float, area: float, fluid: int) -> void:
	if c >= 0:
		pane.held[c] += volume
		pane.lay(c, pane.cover[c] + area / (CELL * CELL), fluid)
		pane.born[c] = time


static func width(volume: float) -> float:
	return minf(0.9 * pow(volume, 1.0 / 3.0), WIDEST)


## `volume` m3 more in a bead there: a new one, if none is.
func _gather(k: int, at: Vector2, volume: float, fluid: int) -> void:
	if width(volume) < CRIT * 0.6:
		_wet(panes[k], panes[k].cell(at), volume, 0.0, fluid)
		return
	for b: Bead in _beads:
		if b.pane == k and b.at.distance_to(at) < width(b.volume) + width(volume):
			b.volume += volume
			return
	if _beads.size() >= BEADS:
		_beads[_rng.randi() % BEADS].volume += volume
		return
	var b := Bead.new()
	b.pane = k
	b.at = at
	b.volume = volume
	b.fluid = fluid
	b.own = _rng.randi() & 0xFFFF
	_beads.append(b)


# --- what runs ----------------------------------------------------------------------

func tick(delta: float) -> void:
	time += delta
	for i: int in range(_due.size() - 1, -1, -1):
		var d: PackedFloat32Array = _due[i]
		if d[0] <= time:
			_due.remove_at(i)
			_drop(int(d[1]), Vector2(d[2], d[3]), Vector2(d[4], d[5]), d[6], d[7], d[8], int(d[9]), int(d[10]))
	for i: int in range(_beads.size() - 1, -1, -1):
		if not _run(_beads[i], delta):
			_beads.remove_at(i)
	_paint()


## False once it has come to rest or left the pane.
func _run(b: Bead, delta: float) -> bool:
	var pane: Pane = panes[b.pane]
	# The wind parts in the middle of the window and drags along it.
	var c: Vector2 = b.at / pane.size * 2.0 - Vector2.ONE
	var push: Vector2 = pane.push + (Vector2(pane.wind.x, pane.wind.y) + (c + Vector2(0.0, -0.4)) * maxf(pane.wind.z, 0.0)) * pane.wind.length() * AIR
	var hard: float = push.length()
	var w: float = width(b.volume)
	var big: float = w / CRIT * sqrt(hard)
	if big < 1.0:
		_stamp(b.pane, b.at, w * 1.5, [b.at.x, b.at.y, Stamp.DROP, b.fluid, 0.0, 1.0, 1.15, w, 0.0, b.own, 0.7, time])
		_wet(pane, pane.cell(b.at), b.volume, PI * w * w, b.fluid)
		return false
	var fast: float = minf(SPEED * hard * (big * big - 1.0) / 3.0, FASTEST) * lerpf(0.12, 1.7, _noise(b.own, b.gone * 17.0))
	var turn: float = (_noise(b.own + 7, b.gone * 11.0) - 0.5) * (1.1 + 2.5 * jolt)
	var step: Vector2 = push.normalized().rotated(turn) * minf(fast * delta, b.volume / (2.0 * w * TRAIL) + 0.002)
	var to: Vector2 = b.at + step
	_stamp(b.pane, (b.at + to) * 0.5, step.length() * 0.5 + w * 1.3, [b.at.x, b.at.y, Stamp.RUN, b.fluid, to.x, to.y, w, 0.0, 0.0, b.own, clampf(w * 40.0, 0.4, 1.4), time])
	b.volume -= 2.0 * w * TRAIL * step.length()
	b.gone += step.length()
	var was: int = pane.cell(b.at)
	b.at = to
	var now: int = pane.cell(to)
	if now < 0 and to.y > pane.size.y:
		dripped += maxf(b.volume, 0.0)
	if now < 0 or b.volume <= 0.0 or not pane.takes(now):
		return false
	if now != was:  # it takes in the drops it comes over
		if time - pane.born[now] < DRIES.x and pane.fluid[now] == b.fluid:
			b.volume += pane.held[now] * 0.7
			pane.held[now] *= 0.3
		for o: Bead in _beads:
			if o != b and o.pane == b.pane and o.volume > 0.0 and o.at.distance_to(to) < w * 1.4:
				b.volume += o.volume
				o.volume = 0.0
	_wet(pane, now, 0.0, 1.2 * w * step.length(), b.fluid)
	return true


static func _noise(own: int, x: float) -> float:
	var i: int = floori(x)
	return lerpf(float(BloodField.scramble(own * 977 + i) & 0xFFFF), float(BloodField.scramble(own * 977 + i + 1) & 0xFFFF), smoothstep(0.0, 1.0, x - i)) / 65535.0


# --- the wiper ------------------------------------------------------------------------

## The blades go over every pane from so far round to so far (0 at rest, 1 upright).
func sweep(from: float, to: float, washer: bool) -> void:
	_strokes.append(PackedFloat32Array([from, to, 1.0 if washer else 0.0]))
	for pane: Pane in panes:
		if pane.under[0] + pane.under[1] + pane.under[2] + pane.under[3] <= 0.0:
			continue
		for c: int in pane.cover.size():
			if pane.cover[c] <= 0.0 or not pane.under_blade(c, from, to):
				continue
			var stays: float = 0.0 if washer else smoothstep(DRIES.x, DRIES.y, time - pane.born[c])
			pane.held[c] *= stays
			pane.lay(c, pane.cover[c] * stays, pane.fluid[c])
	for i: int in range(_beads.size() - 1, -1, -1):
		var pane: Pane = panes[_beads[i].pane]
		var c: int = pane.cell(_beads[i].at)
		if c < 0 or pane.under_blade(c, from, to):
			_beads.remove_at(i)


## All of it off, out of the blades' reach too, and what is just about to land.
func clear() -> void:
	_due.clear()
	_beads.clear()
	_stamps.clear()
	_strokes.clear()
	for pane: Pane in panes:
		pane.held.fill(0.0)
		pane.cover.fill(0.0)
		pane.under.fill(0.0)
	if _rd:
		RenderingServer.call_on_render_thread(_blank.bind(maxi(panes.size(), 2)))


## How much of pane `k` it covers (0 to 1); of all of them with -1.
func covered(k: int = -1, fluid: Fluid = Fluid.BLOOD) -> float:
	var sum: float = 0.0
	var cells: int = 0
	for i: int in panes.size():
		if k >= 0 and i != k:
			continue
		cells += panes[i].cover.size()
		sum += panes[i].under[fluid]
	return sum / maxi(cells, 1)


func running() -> int:
	return _beads.size()


func on_the_way() -> int:
	return _due.size()


# --- the picture ------------------------------------------------------------------------

func _stamp(k: int, at: Vector2, wide: float, row: Array) -> void:
	if _rd == null:
		return
	var texel: Vector2 = panes[k].size / Vector2(SIZE)
	wide += maxf(texel.x, texel.y) * 2.0
	var lo := Vector2i(((at - Vector2.ONE * wide) / texel / TILE).floor()).maxi(0)
	var hi := Vector2i(((at + Vector2.ONE * wide) / texel / TILE).floor())
	@warning_ignore("integer_division")
	hi = hi.min(SIZE / TILE - Vector2i.ONE)
	for y: int in range(lo.y, hi.y + 1):
		for x: int in range(lo.x, hi.x + 1):
			var key: int = k * 256 + y * 16 + x
			var there: PackedFloat32Array = _stamps.get(key, PackedFloat32Array())
			there.append_array(PackedFloat32Array(row))
			_stamps[key] = there


func _paint() -> void:
	if _rd == null or (_stamps.is_empty() and _strokes.is_empty()):
		_strokes.clear()
		return
	var data := PackedFloat32Array()
	var jobs: Array[PackedByteArray] = []
	for key: int in _stamps.keys():
		var rows: PackedFloat32Array = _stamps[key]
		@warning_ignore("integer_division")
		var room: int = STAMPS_A_FRAME - data.size() / FLOATS
		if room <= 0:
			break
		@warning_ignore("integer_division")
		var n: int = mini(rows.size() / FLOATS, room)
		@warning_ignore("integer_division")
		jobs.append(_job(key >> 8, Vector2i(key & 15, (key & 255) >> 4) * TILE, n, data.size() / FLOATS, PackedFloat32Array()))
		data.append_array(rows.slice(0, n * FLOATS))
		if n * FLOATS < rows.size():
			_stamps[key] = rows.slice(n * FLOATS)
		else:
			_stamps.erase(key)
	var sweeps: Array[PackedByteArray] = []
	for s: PackedFloat32Array in _strokes:
		for k: int in panes.size():
			sweeps.append(_job(k, Vector2i.ZERO, 0, 0, s))
	_strokes.clear()
	RenderingServer.call_on_render_thread(_go.bind(jobs, data.to_byte_array(), sweeps, panes.size()))


func _job(k: int, place: Vector2i, count: int, first: int, stroke: PackedFloat32Array) -> PackedByteArray:
	var size: Vector2 = panes[k].size
	var push: PackedByteArray = PackedInt32Array([place.x, place.y, k, count, first, 0 if stroke.is_empty() else 1, panes[k].arms, 0]).to_byte_array()
	push.append_array(PackedFloat32Array([size.x / SIZE.x, size.y / SIZE.y, time, 0.0 if stroke.is_empty() else stroke[2],
		0.0 if stroke.is_empty() else stroke[0], 0.0 if stroke.is_empty() else stroke[1], size.x / size.y, size.y]).to_byte_array())
	return push


# --- on the render thread -----------------------------------------------------------------

func _make(layers: int) -> void:
	var f := RDTextureFormat.new()
	f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	f.width = SIZE.x
	f.height = SIZE.y
	f.array_layers = layers
	f.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var film: RID = _rd.texture_create(f, RDTextureView.new())
	var was: RID = _rd.texture_create(f, RDTextureView.new())
	_rd.texture_clear(film, Color(0.0, 0.0, 0.0, 0.0), 0, 1, 0, layers)
	var smooth := RDSamplerState.new()
	smooth.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	smooth.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	var sampler: RID = _rd.sampler_create(smooth)
	var buffer: RID = _rd.storage_buffer_create(STAMPS_A_FRAME * FLOATS * 4)
	var shader: RID = _rd.shader_create_from_spirv((load("res://shaders/glass_film.glsl") as RDShaderFile).get_spirv())
	_rids = [film, was, sampler, buffer, shader]
	_pipeline = _rd.compute_pipeline_create(shader)
	var uniforms: Array[RDUniform] = []
	for b: int in 3:
		var u := RDUniform.new()
		u.binding = b
		u.uniform_type = [RenderingDevice.UNIFORM_TYPE_IMAGE, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER][b]
		for rid: RID in [[film], [sampler, was], [buffer]][b] as Array:
			u.add_id(rid)
		uniforms.append(u)
	_set = _rd.uniform_set_create(uniforms, shader, 0)
	shown.texture_rd_rid = film


func _blank(layers: int) -> void:
	if _set.is_valid():
		_rd.texture_clear(_rids[0], Color(0.0, 0.0, 0.0, 0.0), 0, 1, 0, layers)


func _go(jobs: Array[PackedByteArray], data: PackedByteArray, sweeps: Array[PackedByteArray], layers: int) -> void:
	if not _set.is_valid():
		return
	if not jobs.is_empty():
		_rd.buffer_update(_rids[3], 0, data.size(), data)
		_dispatch(jobs, TILE >> 3, TILE >> 3)
	for i: int in range(0, sweeps.size(), layers):  # each stroke sees what the one before left
		for k: int in layers:
			_rd.texture_copy(_rids[0], _rids[1], Vector3.ZERO, Vector3.ZERO, Vector3(SIZE.x, SIZE.y, 1.0), 0, 0, k, k)
		_dispatch(sweeps.slice(i, i + layers), SIZE.x >> 3, SIZE.y >> 3)


func _dispatch(jobs: Array[PackedByteArray], x: int, y: int) -> void:
	var list: int = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _set, 0)
	for push: PackedByteArray in jobs:  # each has texels of its own
		_rd.compute_list_set_push_constant(list, push, push.size())
		_rd.compute_list_dispatch(list, x, y, 1)
	_rd.compute_list_end()


static func _give_back(rids: Array[RID], tex: Texture2DArrayRD) -> void:
	if tex:
		tex.texture_rd_rid = RID()
	for rid: RID in rids:
		RenderingServer.get_rendering_device().free_rid(rid)
