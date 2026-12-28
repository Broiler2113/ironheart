class_name DebrisPool
extends Node3D
## Debris (spec v2.3 5.2-5.5): `cap` rigid bodies made up front (from the
## quality preset) are the Active pieces. A piece that slows under
## RubbleConfig's settle thresholds for settle_time (or sleeps) becomes a
## DebrisRegistry record for the rest of the mission: drawn by its 32 m
## cell's MultiMesh (pieces under big_piece, to small_range) or its 128 m
## block's (bigger ones, to big_range), with a static collider of its own
## (Frozen, big ones) or raising the cell's rubble heightfield (Baked) near
## the mech. Spawns past the cap wait in a queue (a piece still moving is
## never frozen; a resting one may be, to make room), and one that waited
## queue_age is laid straight onto the surface below. Blasts and footsteps
## wake records back into bodies. Cells in streamed-out chunks are packed
## and come back as they were. A piece that falls out of the world is put
## back on the surface. A piece on a building falls once the floor under it is
## gone (`undermine`), and none freezes in mid-air. Big fast chunks hurt the
## mech or monster they hit. What a piece is and looks like is its Look: 0 is
## rubble, others (a kaiju's torn flesh) are added with `add_look`.

const CONFIG_PATH: String = "res://data/city/rubble.tres"
## Rigid bodies the monster can shed outside the pool (two arms, the tail,
## four back plates): the pool takes the quality cap minus these, so the
## total stays within the spec's budget.
const PART_RESERVE: int = 8
## Cells per side of a big-piece render block.
const BLOCK: int = 4
const BODY_WAIT: int = 20  ## physics frames a cell's collider waits for more pieces to settle
const LOOKS: int = 60  ## pieces a job looks at when a floor has gone
const ALL: int = 1 << 30

## What pieces of one kind look like: a mesh fitted to the unit cube, which
## each piece's box scales.
class Look:
	var mesh: Mesh = null
	var mat: Material = null
	var soft: bool = false  ## flesh: flies without a body (ShredFlight), never breaks, hurts nobody


var cap: int = 0
var layout: CityLayout = null
var cfg: RubbleConfig = null
var registry := DebrisRegistry.new()
## Pieces put back after falling out of the world (spec 5.9).
var recovered: int = 0
## Static colliders the rubble holds now (heightfields and boxes).
var colliders: int = 0
## Map chunk size when streaming (ChunkStreamer.setup); 0: every cell is in.
var chunk_size: float = 0.0
## Half width of the map (x/z, pool space) for recovery; 0: no bound.
var bounds_half: float = 0.0

var _bodies: Array[RigidBody3D] = []
var _life := PackedFloat32Array()  ## seconds left; <= 0 = free
var _slow := PackedFloat32Array()  ## seconds under the settle thresholds
var _size := PackedFloat32Array()
var _look := PackedInt32Array()
var _color: Array[Color] = []
var looks: Array[Look] = []
var shreds := ShredFlight.new()  ## the soft pieces in the air
var _vel: Array[Vector3] = []  ## last frame's velocity (for impact damage)
var _hurt: Dictionary = {}  ## mech -> when (s) a chunk or section last hurt it
var _shed: Array[Node] = []  ## what shed each chunk (it does not hurt them)
var _order: Array[int] = []  ## active bodies, oldest first
var _queue: Array[Dictionary] = []  ## spawns waiting for a body
## Broken concrete (tools/fracture_bake.py: several lumps in one mesh, of which
## shaders/chunk.gdshader draws one) and a threaded bolt as the rebar
## (tools/derive_city_kit.py), fitted to the unit cube, scaled to each box.
const CHUNK_PATH: String = "res://assets/models/city/broken_rubble.glb"
const RUBBLE_PATH: String = "res://assets/models/city/rubble.glb"
## The bolt's texture mean albedo: its tint divides by it.
const BOLT_ALBEDO := Color(0.47, 0.45, 0.42)
## What a loose lump is a lump of: the looks of these numbers.
enum Of { CONCRETE, TIMBER, STEEL }
const LUMPS: Array[String] = ["chunk", "timber", "steel"]

var _rubble_mat: ShaderMaterial = null
var _cell_mmi: Dictionary = {}  ## cell -> MultiMeshInstance3D (small pieces)
var _block_mmi: Dictionary = {}  ## block -> {what: MultiMeshInstance3D}: twice the look, and one more for big pieces
var _cell_body: Dictionary = {}  ## cell -> body RID
var _body_due: Dictionary = {}  ## cell -> physics frame its collider rebuilds at (pieces settling meanwhile share it)
var _cell_shapes: Dictionary = {}  ## cell -> Array of shape RIDs
var _dirty: Dictionary = {}  ## cells to rebuild
var _dirty_blocks: Dictionary = {}
var _loaded: Dictionary = {}  ## chunk -> true while streamed in
var _focus := Vector3(INF, 0.0, INF)  ## pool space, last collider ring centre
var _woken: int = 0  ## records woken this physics frame
var _woken_frame: int = -1
## What debris breaks as (spec v2.3 6.3; RubbleConfig.material).
var material: MaterialDef = null
## Pieces split into their next fracture level.
var fractured: int = 0
## Craters left by blasts.
var craters: int = 0
var holes := CraterField.new()
## Body slots held by awake hero shards (HeroShatter): the cap counts them.
var reserved: int = 0
## Rebar hangs that snapped.
var rebar_snaps: int = 0
var _gen := PackedInt32Array()  ## per body: bumped on every start (stale entries)
var _breaks: Array[Vector2i] = []  ## (body, gen) waiting to fracture
var _hangs: Array[Dictionary] = []  ## {"i", "gen", "joint", "at" (body local), "t"}
var _hanging := PackedByteArray()  ## per body: 1 while it hangs
var _undermined: Dictionary = {}  ## cells where floors were lost -> (physics frame from which to look, records left to look at, did any fall)
var _rebar: MultiMeshInstance3D = null


func setup(p_cap: int, p_layout: CityLayout) -> void:
	cap = maxi(p_cap, 1)
	layout = p_layout
	cfg = load(CONFIG_PATH) as RubbleConfig
	registry.big = cfg.big_piece
	registry.slope = cfg.heap_slope
	set_meta(&"rubble", true)  # what the mech's slide collisions read
	set_notify_transform(true)
	_rubble_mat = ShaderMaterial.new()
	_rubble_mat.shader = load("res://shaders/chunk.gdshader") as Shader
	for map: String in ["albedo", "normal", "orm"]:
		_rubble_mat.set_shader_parameter(map + "_tex", load("res://assets/models/city/wreck_%s.jpg" % map))
	for lump: String in LUMPS:
		add_look(MeshUtil.from_scene(CHUNK_PATH, lump), _rubble_mat, false)
	shreds.landed = _shred_landed
	add_child(shreds)
	_life.resize(cap)
	_life.fill(0.0)
	_slow.resize(cap)
	_size.resize(cap)
	_look.resize(cap)
	_gen.resize(cap)
	_gen.fill(0)
	_hanging.resize(cap)
	_hanging.fill(0)
	for i: int in cap:
		var b := RigidBody3D.new()
		b.name = "Debris%d" % i
		b.collision_layer = Layers.DEBRIS
		b.collision_mask = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.MECH_BODY | Layers.MONSTER_BODY | Layers.DEBRIS | Layers.RUBBLE
		b.contact_monitor = true
		b.max_contacts_reported = 2
		b.gravity_scale = Wreckage.PULL / 9.8
		b.continuous_cd = true  # spec 5.9: fast chunks do not tunnel
		b.body_entered.connect(_on_body_entered.bind(i))
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		b.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.material_override = _rubble_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # up to debris_cap casters per cascade
		b.add_child(mi)
		add_child(b)
		_bodies.append(b)
		_vel.append(Vector3.ZERO)
		_shed.append(null)
		_color.append(Color.WHITE)
		_release(i)
	Events.explosion.connect(_on_explosion)
	Events.monster_footstep.connect(_on_monster_step)
	Events.mech_footstep.connect(_on_mech_step)
	material = MaterialDef.get_def(cfg.material)
	add_child(holes)
	_rebar = MultiMeshInstance3D.new()
	_rebar.name = "Rebar"
	_rebar.multimesh = MultiMesh.new()
	_rebar.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_rebar.multimesh.mesh = MeshUtil.from_scene(RUBBLE_PATH, "rebar")
	_rebar.material_override = _tinted(_rebar.multimesh.mesh, cfg.rebar_color, BOLT_ALBEDO)
	_rebar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rebar)


func _exit_tree() -> void:
	for k: Vector2i in _cell_body.keys():
		_drop_body(k)


## A new kind of piece; its number.
func add_look(mesh: Mesh, mat: Material, soft: bool) -> int:
	var l := Look.new()
	l.mesh = mesh
	l.mat = mat
	l.soft = soft
	looks.append(l)
	if soft:
		shreds.add_look(looks.size() - 1, mesh, mat as ShaderMaterial)
	return looks.size() - 1


## Throws a chunk of `size` (m) from `pos` (global). With every body busy
## the resting piece that has rested longest is frozen to make room; with
## none resting the spawn waits in the queue. A chunk never hurts `shed_by`
## (a mech's own armor plate).
func spawn(pos: Vector3, size: Vector3, vel: Vector3, color: Color = Color(0.5, 0.48, 0.45), shed_by: Node = null, look: int = Of.CONCRETE) -> int:
	var r: RandomNumberGenerator = RunRng.stream(&"fx")  # the debris count depends on the quality tier
	var rot := Basis.from_euler(Vector3(r.randf() * TAU, r.randf() * TAU, r.randf() * TAU))
	return launch(Transform3D(rot, pos), size, vel, color, shed_by, look)


## A piece of kind `look` at a global pose; its body, or -1 when it had to
## queue or needs none.
func launch(xf: Transform3D, size: Vector3, vel: Vector3, color: Color, shed_by: Node = null, look: int = 0) -> int:
	if looks[look].soft:
		registry.spawned()
		_toss(xf, size, vel, look)
		return -1
	var i: int = _free_body()
	if i < 0:
		_queue.append({"xf": xf, "size": size, "vel": vel, "color": color, "shed": shed_by, "look": look, "t": 0.0})
		set_physics_process(true)
		return -1
	registry.spawned()
	_start(i, xf, size, vel, color, shed_by, look)
	return i


## A soft piece takes to the air. It comes down flat, whichever way it faces.
func _toss(xf: Transform3D, size: Vector3, vel: Vector3, look: int) -> void:
	shreds.throw(look, to_local(xf.origin), Basis(Vector3.UP, RunRng.stream(&"fx").randf() * TAU) * Basis.from_scale(size), global_basis.inverse() * vel)


## It lies; `held`: on something, else it is put on what is below.
func _shred_landed(look: int, xf: Transform3D, held: bool) -> void:
	if not held:
		xf = _on_surface(xf)
	var up: bool = xf.origin.y - DebrisRegistry.half_height(xf.basis) > 0.5  # as `_noted` finds out for what comes to rest by itself
	_mark(registry.add(xf, Color(1.0, 1.0, 1.0, float(not up)), look))


## Spec 6.1 rebar: body `i` hangs from `anchor` (global) on a pin for
## `hold` seconds, swinging, then snaps and falls.
func hang(i: int, anchor: Vector3, hold: float) -> void:
	if i < 0 or _life[i] <= 0.0:
		return
	var b: RigidBody3D = _bodies[i]
	var j := PinJoint3D.new()
	j.name = "Rebar%d" % i
	add_child(j)
	j.global_position = anchor
	j.node_a = j.get_path_to(b)
	_hanging[i] = 1
	_hangs.append({"i": i, "gen": _gen[i], "joint": j, "at": b.to_local(anchor), "t": hold})
	set_physics_process(true)


## Energy per cubic metre that breaks body i: L1 pieces are l1_toughness
## times tougher than L0 ones.
func _toughness(i: int) -> float:
	return material.fracture_energy * (1.0 if _size[i] >= cfg.l0_size else cfg.l1_toughness)


func hanging_count() -> int:
	return _hangs.size()


## Spec 6.3: body i breaks into its next level where it is. An L0 piece
## (l0_size and up) becomes L1 bodies thrown a little apart; an L1 piece
## becomes L2 pebbles laid as records under it (drawn and raising the
## heightfield, no bodies). The pieces fill the parent's volume exactly
## (FracturePatterns.split). Counts: the parent is replaced by its children.
func fracture(i: int) -> void:
	if _life[i] <= 0.0 or _size[i] < cfg.l1_size:
		return
	var b: RigidBody3D = _bodies[i]
	var box: Vector3 = (b.get_child(1) as MeshInstance3D).scale
	var xf: Transform3D = b.global_transform
	var v: Vector3 = b.linear_velocity
	var color: Color = _color[i]
	var look: int = _look[i]
	var l0: bool = _size[i] >= cfg.l0_size
	var f: FracturePatterns = layout.fracture
	var pat: int = RunRng.stream(&"fx").randi() % f.patterns.size()
	_unhang(i)
	_order.erase(i)
	_release(i)
	registry.replaced()
	fractured += 1
	for a: AABB in f.split(pat, box):
		var at: Vector3 = xf * a.get_center()
		if l0:
			var out: Vector3 = (xf.basis * a.get_center()).normalized() * cfg.fracture_spread
			launch(Transform3D(xf.basis, at), a.size, v + out, color, null, look)
		else:
			var local := Transform3D((global_basis.inverse() * xf.basis) * Basis.from_scale(a.size), to_local(at))
			_lay(local, color, look)


func active_count() -> int:
	return _order.size()


func queued_count() -> int:
	return _queue.size()


## Rubble depth (m) under a global point.
func depth_at(world: Vector3) -> float:
	return registry.depth_at(to_local(world))


## Wakes up to `n` records within `radius` of `center` (global), largest
## first, into bodies thrown out at up to `speed` m/s (spec 5.4), within the
## free bodies and wake_per_frame. Returns how many woke.
func wake(center: Vector3, radius: float, speed: float, n: int, small_only: bool = false) -> int:
	var probe_t0: int = PerfProbe.start()
	var woke: int = _wake(center, radius, speed, n, small_only)
	PerfProbe.stop(&"debris_pool.wake", probe_t0)
	return woke


func _wake(center: Vector3, radius: float, speed: float, n: int, small_only: bool) -> int:
	var f: int = Engine.get_physics_frames()
	if f != _woken_frame:
		_woken_frame = f
		_woken = 0
	n = mini(n, mini(cap - _order.size() - reserved, cfg.wake_per_frame - _woken))
	if n <= 0 or speed <= 0.0:
		return 0
	var c: Vector3 = to_local(center)
	var recs: Array[Dictionary] = registry.take(c, radius, n, small_only)
	for rec: Dictionary in recs:
		var xf: Transform3D = rec["xf"]
		var size := Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length())
		_mark(DebrisRegistry.key_of(xf.origin))
		var away: Vector3 = xf.origin - c
		var fall: float = clampf(1.0 - away.length() / maxf(radius, 0.01), 0.2, 1.0)
		var dir: Vector3 = (Vector3(away.x, 0.0, away.z).normalized() + Vector3.UP).normalized()
		var v: Vector3 = dir * speed * fall / maxf(sqrt(maxf(size.x, maxf(size.y, size.z))), 1.0)
		var g := Transform3D(global_basis * xf.basis.orthonormalized(), to_global(xf.origin))
		if looks[int(rec["look"])].soft:
			_toss(g, size, v, int(rec["look"]))
		else:
			_start(_free_body(), g, size, v, rec["color"] as Color, null, int(rec["look"]))
	_woken += recs.size()
	return recs.size()


## Displaces active small debris inside the passing shockwave ring [r_inner, r_outer] (spec v2.1 4.5).
func apply_shockwave(origin: Vector3, r_inner: float, r_outer: float, energy: float) -> int:
	var moved: int = 0
	var r0_sq: float = r_inner * r_inner
	var r1_sq: float = r_outer * r_outer
	var push_scale: float = clampf(energy / 1200.0, 0.5, 2.5)
	for i: int in _order:
		var b: RigidBody3D = _bodies[i]
		if b.freeze or not b.visible:
			continue
		var diff: Vector3 = b.global_position - origin
		var d_sq: float = diff.x * diff.x + diff.z * diff.z
		if d_sq < r0_sq or d_sq > r1_sq:
			continue
		var flat := Vector3(diff.x, 0.0, diff.z)
		var dir: Vector3 = flat.normalized() if flat.length_squared() > 0.01 else Vector3.FORWARD
		# Brought up to the wave's speed, not thrown on by every wave of a long collapse; big ones less.
		var spd: float = clampf(9.0 * push_scale, 4.0, 14.0) / maxf(sqrt(_size[i]), 1.0)
		var way: Vector3 = (dir + Vector3.UP * 0.35).normalized()
		b.sleeping = false
		b.linear_velocity += way * maxf(spd - b.linear_velocity.dot(way), 0.0)
		moved += 1
	return moved


# --- streaming (spec 5.5) ------------------------------------------------------------

## A chunk (map key at chunk_size) streamed in: its cells unpack and rebuild.
func stream_in(chunk: Vector2i) -> void:
	_loaded[chunk] = true
	for k: Vector2i in _cells_of(chunk):
		registry.unpack(k)
		_mark(k)


## A chunk streamed out: its cells pack, their nodes and colliders go.
func stream_out(chunk: Vector2i) -> void:
	_loaded.erase(chunk)
	for k: Vector2i in _cells_of(chunk):
		registry.pack(k)
		_clear_cell(k)
		_dirty.erase(k)
		_dirty_blocks[_block_of(k)] = true


func _cells_of(chunk: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var o: Vector2 = Vector2(chunk) * chunk_size
	for k: Vector2i in registry.cells:
		var p := Vector2(k) * DebrisRegistry.CELL
		if p.x >= o.x and p.y >= o.y and p.x < o.x + chunk_size and p.y < o.y + chunk_size:
			out.append(k)
	return out


func _away(k: Vector2i) -> bool:
	if chunk_size <= 0.0:
		return false
	var p := Vector2(k) * DebrisRegistry.CELL
	return not _loaded.has(Vector2i(floori(p.x / chunk_size), floori(p.y / chunk_size)))


# --- lifecycle --------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"debris_pool.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	for k: int in range(_order.size() - 1, -1, -1):
		var i: int = _order[k]
		var b: RigidBody3D = _bodies[i]
		_life[i] -= delta
		if b.global_position.y < cfg.recover_below or _outside(b.global_position):
			_recover(i)
		var v: float = b.linear_velocity.length()
		var slow: bool = b.sleeping or (v < cfg.settle_speed and b.angular_velocity.length() < cfg.settle_spin)
		_slow[i] = _slow[i] + delta if slow else 0.0
		if _hanging[i] == 0 and (b.sleeping or _slow[i] >= cfg.settle_time or (_life[i] <= 0.0 and v < 2.0)):
			_order.remove_at(k)
			_settle(i)
			_release(i)
			continue
		if _size[i] >= cfg.l1_size:
			var dv: float = (_vel[i] - b.linear_velocity).length()
			if 0.5 * material.density * dv * dv >= _toughness(i):
				_breaks.append(Vector2i(i, _gen[i]))
		_vel[i] = b.linear_velocity
	var probe_f: int = PerfProbe.start()
	var broke: int = 0
	while not _breaks.is_empty() and broke < cfg.fracture_per_frame:
		var e: Vector2i = _breaks.pop_front()
		if _gen[e.x] == e.y and _life[e.x] > 0.0:
			fracture(e.x)
			broke += 1
	PerfProbe.stop(&"debris_pool.fracture", probe_f)
	_step_hangs(delta)
	var started: int = 0
	while not _queue.is_empty() and started < cfg.spawn_per_frame:
		var i: int = _free_body()
		if i < 0:
			break
		var q: Dictionary = _queue.pop_front()
		registry.spawned()
		_start(i, q["xf"] as Transform3D, q["size"] as Vector3, q["vel"] as Vector3, q["color"] as Color, q["shed"] as Node, int(q["look"]))
		started += 1
	for q: Dictionary in _queue:
		q["t"] = float(q["t"]) + delta
	while not _queue.is_empty() and float(_queue[0]["t"]) >= cfg.queue_age:
		var q: Dictionary = _queue.pop_front()
		var size: Vector3 = q["size"]
		var xf: Transform3D = q["xf"]
		_lay(Transform3D(xf.basis * Basis.from_scale(size), xf.origin), q["color"] as Color, int(q["look"]))
	var probe_t0: int = PerfProbe.start()
	_rebuild()
	PerfProbe.stop(&"debris_pool.rebuild", probe_t0)
	if Engine.get_physics_frames() % 30 == 0:
		probe_t0 = PerfProbe.start()
		_update_ring()
		PerfProbe.stop(&"debris_pool.ring", probe_t0)


## Holds up to `n` body slots for hero shards (spec 6.3), freezing the
## pieces that have rested longest to make room, then laying down the oldest
## in the air (a landmark's own dust hides that); returns how many it holds
## (HeroShatter hands each back as its shard freezes).
func reserve(n: int) -> int:
	var got: int = 0
	while got < n:
		if _order.size() + reserved >= cap:
			var best: int = -1
			for j: int in _order:
				if _hanging[j] == 0 and (best < 0 or _slow[j] > _slow[best]):
					best = j
			if best < 0:
				break
			_order.erase(best)
			_settle(best)
			_release(best)
		reserved += 1
		got += 1
	return got


func _free_body() -> int:
	var i: int = _life.find(0.0) if _order.size() + reserved < cap else -1
	if i >= 0:
		return i
	# Every body busy: freeze the piece that has rested longest, if any.
	var best: int = -1
	for j: int in _order:
		if _slow[j] > 0.0 and (best < 0 or _slow[j] > _slow[best]):
			best = j
	if best < 0:
		return -1
	_order.erase(best)
	_settle(best)
	_release(best)
	return best


func _start(i: int, xf: Transform3D, size: Vector3, vel: Vector3, color: Color, shed_by: Node, look: int) -> void:
	var b: RigidBody3D = _bodies[i]
	var s: float = maxf(size.x, maxf(size.y, size.z))
	color.a = 1.0  # a woken record's may say it lay on a building
	_size[i] = s
	_look[i] = look
	_slow[i] = 0.0
	_life[i] = layout.debris_life + s * layout.debris_life_per_m
	_color[i] = color
	_order.erase(i)
	_order.append(i)
	((b.get_child(0) as CollisionShape3D).shape as BoxShape3D).size = size
	var mi: MeshInstance3D = b.get_child(1) as MeshInstance3D
	mi.mesh = looks[look].mesh
	mi.scale = size
	mi.set_instance_shader_parameter(&"tint", color)
	b.process_mode = Node.PROCESS_MODE_INHERIT
	b.freeze = false
	b.sleeping = false
	b.mass = maxf(size.x * size.y * size.z * 0.4, 0.5)
	b.global_transform = xf
	b.linear_velocity = vel
	var r: RandomNumberGenerator = RunRng.stream(&"fx")
	b.angular_velocity = Vector3(r.randf_range(-3.0, 3.0), r.randf_range(-3.0, 3.0), r.randf_range(-3.0, 3.0))
	_vel[i] = vel
	_shed[i] = shed_by
	_gen[i] += 1
	b.visible = true
	set_physics_process(true)


## Body i becomes a record where it rests. Returns the record's cell.
func _settle(i: int) -> Vector2i:
	var b: RigidBody3D = _bodies[i]
	var mi: MeshInstance3D = b.get_child(1) as MeshInstance3D
	var local: Transform3D = global_transform.affine_inverse() * b.global_transform
	var xf := Transform3D(local.basis.orthonormalized() * Basis.from_scale(mi.scale), local.origin)
	# It may have come to rest on the mech or the monster, or be frozen at the
	# top of its flight: down it goes. (Its centre may be over a gap it spans.)
	if not lies(b.global_position, DebrisRegistry.half_height(xf.basis) + _size[i], [b.get_rid()]):
		xf = _on_surface(xf)
	var k: Vector2i = registry.add(xf, _noted(xf, _color[i]), _look[i])
	_mark(k)
	return k


## Records a new piece on the surface below `xf` (pool space).
func _lay(xf: Transform3D, color: Color, look: int = Of.CONCRETE) -> void:
	xf = _on_surface(xf)
	_mark(registry.put_new(xf, _noted(xf, color), look))


## `color` as the record of a piece at `xf` keeps it: alpha 0 when it lies up
## on something (a floor, a roof, a crag), not on the ground or on a heap there.
func _noted(xf: Transform3D, color: Color) -> Color:
	var g: Vector3 = to_global(xf.origin)
	var q := PhysicsRayQueryParameters3D.create(g, g + Vector3.DOWN * (maxf(xf.origin.y, 0.0) + 1.0), Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	return Color(color, 0.0 if not hit.is_empty() and to_local(hit["position"] as Vector3).y > 0.5 else 1.0)


## Is there anything that stays under a piece whose centre is `high` m above
## its lowest point (`at` global)?
func lies(at: Vector3, high: float, but: Array[RID] = []) -> bool:
	var q := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * (high + 0.8),
		Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE | Layers.DEBRIS, but)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Floors within `r` of `at` (global) are gone: what lay on them falls once
## their colliders have gone too.
func undermine(at: Vector3, r: float) -> void:
	var p: Vector3 = to_local(at)
	for k: Vector2i in _cells(p - Vector3(r, 0.0, r), p + Vector3(r, 0.0, r)):
		_undermined[k] = Vector3i(Engine.get_physics_frames() + 1, ALL, 0)
	set_physics_process(true)


## The rubble cells from corner to corner (pool space).
static func _cells(from: Vector3, to: Vector3) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var hi: Vector2i = DebrisRegistry.key_of(to)
	for x: int in range(DebrisRegistry.key_of(from).x, hi.x + 1):
		for z: int in range(DebrisRegistry.key_of(from).y, hi.y + 1):
			out.append(Vector2i(x, z))
	return out


## Of the next LOOKS pieces of undermined cell k, those that lie on nothing
## any more fall: as bodies while there are free ones, the rest through the
## queue. When all are seen and some fell, what lay on those has its turn,
## in the next cell too.
func _drop_from(k: Vector2i) -> void:
	var u: Vector3i = _undermined[k]
	var again := Vector3i(Engine.get_physics_frames() + BODY_WAIT * 2, ALL, 0)
	var recs: Array[Dictionary] = []
	u.y = registry.take_held(k, u.y, LOOKS, func(p: Vector3, high: float) -> bool: return not lies(to_global(p), high), recs)
	for rec: Dictionary in recs:
		var xf: Transform3D = rec["xf"]
		_mark(DebrisRegistry.key_of(xf.origin))
		registry.replaced()  # launch counts it again
		launch(Transform3D(global_basis * xf.basis.orthonormalized(), to_global(xf.origin)),
			Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length()), Vector3.DOWN, rec["color"] as Color, null, int(rec["look"]))
		var r: Vector3 = Vector3(0.5, 0.0, 0.5) * xf.basis.get_scale().length()
		for n: Vector2i in _cells(xf.origin - r, xf.origin + r):
			if n != k:
				_undermined[n] = (_undermined.get(n, again) as Vector3i).max(Vector3i(0, 0, 1))
	var fell: bool = u.z > 0 or not recs.is_empty()
	if u.y > 0:
		_undermined[k] = Vector3i(u.x, u.y, int(fell))
		return
	var mid := Vector3(float(k.x) + 0.5, 0.0, float(k.y) + 0.5) * DebrisRegistry.CELL
	for hs: Node in get_tree().get_nodes_in_group(&"hero_shatter"):
		fell = (hs as HeroShatter).undermine(to_global(mid), DebrisRegistry.CELL * 0.75) or fell
	if fell or _cells(mid - Vector3.ONE * DebrisRegistry.CELL, mid + Vector3.ONE * DebrisRegistry.CELL).any(
			func(n: Vector2i) -> bool: return _dirty.has(n) or _body_due.has(n)):  # some lie on colliders not rebuilt yet
		_undermined[k] = again
	else:
		_undermined.erase(k)


## A pool-space box transform laid onto the surface below it.
func _on_surface(xf: Transform3D) -> Transform3D:
	var g: Vector3 = to_global(xf.origin)
	var from := Vector3(g.x, maxf(g.y, 0.0) + 2.0, g.z)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 600.0, Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	var ground: Vector3 = to_local(hit["position"] as Vector3) if not hit.is_empty() else Vector3(xf.origin.x, 0.0, xf.origin.z)
	xf.origin = ground + Vector3.UP * DebrisRegistry.half_height(xf.basis)
	return xf


func _outside(g: Vector3) -> bool:
	if bounds_half <= 0.0:
		return false
	var p: Vector3 = to_local(g)
	return absf(p.x) > bounds_half or absf(p.z) > bounds_half


## Spec 5.9: back onto the surface nearest where it left, still moving down.
func _recover(i: int) -> void:
	var b: RigidBody3D = _bodies[i]
	var p: Vector3 = to_local(b.global_position)
	if bounds_half > 0.0:
		p.x = clampf(p.x, -bounds_half + 4.0, bounds_half - 4.0)
		p.z = clampf(p.z, -bounds_half + 4.0, bounds_half - 4.0)
	var xf: Transform3D = _on_surface(Transform3D(Basis.from_scale(Vector3.ONE * _size[i]), p))
	b.global_position = to_global(xf.origin + Vector3.UP * 0.5)
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	recovered += 1


func _release(i: int) -> void:
	_unhang(i)
	_life[i] = 0.0
	var b: RigidBody3D = _bodies[i]
	b.visible = false
	b.freeze = true
	b.process_mode = Node.PROCESS_MODE_DISABLED
	b.global_position = Vector3(0.0, -500.0 - float(i) * 10.0, 0.0)


## Spec 6.5 roads: a crater where a big blast met the ground: a scorch and
## cracks in the stain layer and a rim of rubble records (they raise the
## heightfield; the ground itself stays flat).
## A hole `r` m across its half in the ground at `pos`, `burnt` by what made it or stamped (0).
func crater(pos: Vector3, r: float, burnt: float = 1.0) -> void:
	if GameState.biome and GameState.biome.surface(Vector2(pos.x, pos.z)) > -INF:
		return  # water closes over it
	holes.dig(to_local(Vector3(pos.x, 0.0, pos.z)), r, burnt)
	if burnt > 0.0:
		VfxManager.ground_stain(&"scorch", pos, r * 2.6, Color(0.1, 0.09, 0.08, 0.8))
	VfxManager.ground_stain(&"crack", pos, r * 3.4, Color(0.3, 0.29, 0.28, 0.6))
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var s: float = cfg.crater_piece_size
	for k: int in cfg.crater_pieces:
		var a: float = TAU * (float(k) + rng.randf() * 0.6) / float(cfg.crater_pieces)
		var at: Vector3 = to_local(pos + Vector3(cos(a), 0.0, sin(a)) * r * rng.randf_range(0.85, 1.15))
		var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s * rng.randf_range(0.8, 1.6), s * rng.randf_range(0.5, 0.9), s * rng.randf_range(0.8, 1.4)))
		_lay(Transform3D(b, at), cfg.crater_color)
	craters += 1


## Rebar: hangs count down, then snap; the bars draw from anchor to piece.
func _step_hangs(delta: float) -> void:
	if _hangs.is_empty() and _rebar.multimesh.instance_count == 0:
		return
	for k: int in range(_hangs.size() - 1, -1, -1):
		var h: Dictionary = _hangs[k]
		h["t"] = float(h["t"]) - delta
		if float(h["t"]) <= 0.0 or _gen[int(h["i"])] != int(h["gen"]):
			_snap(k)
	var mm: MultiMesh = _rebar.multimesh
	mm.instance_count = _hangs.size() * cfg.rebar_bars
	for k: int in _hangs.size():
		var h: Dictionary = _hangs[k]
		var b: RigidBody3D = _bodies[int(h["i"])]
		var anchor: Vector3 = to_local((h["joint"] as Node3D).global_position)
		var end: Vector3 = to_local(b.to_global(h["at"] as Vector3))
		for n: int in cfg.rebar_bars:
			var side: Vector3 = b.global_basis.x.normalized() * (float(n) - float(cfg.rebar_bars - 1) * 0.5) * 0.35
			var a: Vector3 = anchor + side
			var e: Vector3 = end + side + Vector3.DOWN * 0.4
			var along: Vector3 = e - a
			var y: Vector3 = along if along.length() > 0.01 else Vector3.DOWN * 0.01
			var x: Vector3 = y.cross(Vector3.FORWARD if absf(y.normalized().dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized() * 0.07
			var z: Vector3 = x.cross(y).normalized() * 0.07
			mm.set_instance_transform(k * cfg.rebar_bars + n, Transform3D(Basis(x, y, z), (a + e) * 0.5))


## Hang k's bars give way.
func _snap(k: int) -> void:
	var h: Dictionary = _hangs[k]
	var i: int = h["i"]
	var j: PinJoint3D = h["joint"]
	if _gen[i] == int(h["gen"]):
		_hanging[i] = 0
		AudioManager.play_3d(&"debris_small", j.global_position)
	j.queue_free()
	_hangs.remove_at(k)
	rebar_snaps += 1


func _unhang(i: int) -> void:
	if _hanging[i] == 0:
		return
	for k: int in range(_hangs.size() - 1, -1, -1):
		if int(_hangs[k]["i"]) == i:
			_snap(k)
	_hanging[i] = 0


# --- the rubble layer ------------------------------------------------------------------

func _mark(k: Vector2i) -> void:
	if _away(k):
		registry.pack(k)  # settled into a streamed-out chunk: it waits there
		return
	_dirty[k] = true
	_dirty_blocks[_block_of(k)] = true


static func _block_of(k: Vector2i) -> Vector2i:
	return Vector2i(floori(float(k.x) / BLOCK), floori(float(k.y) / BLOCK))


func _rebuild() -> void:
	while not _dirty.is_empty() and WorkScheduler.allow(&"rubble"):
		var t0: int = Time.get_ticks_usec()
		var k: Vector2i = _dirty.keys()[0]
		_dirty.erase(k)
		_build_cell(k)
		WorkScheduler.charge(&"rubble", Time.get_ticks_usec() - t0)
	while not _dirty_blocks.is_empty() and WorkScheduler.allow(&"rubble"):
		var t0: int = Time.get_ticks_usec()
		var bk: Vector2i = _dirty_blocks.keys()[0]
		_dirty_blocks.erase(bk)
		_build_block(bk)
		WorkScheduler.charge(&"rubble", Time.get_ticks_usec() - t0)
	var now: int = Engine.get_physics_frames()
	for k: Vector2i in _undermined.keys():
		if (_undermined[k] as Vector3i).x > now:
			continue
		if not WorkScheduler.allow(&"rubble"):
			break
		var t0: int = Time.get_ticks_usec()
		_drop_from(k)
		WorkScheduler.charge(&"rubble", Time.get_ticks_usec() - t0)
	for k: Vector2i in _body_due.keys():
		if int(_body_due[k]) > now:
			continue
		if not WorkScheduler.allow(&"rubble"):
			break
		var t0: int = Time.get_ticks_usec()
		_body_due.erase(k)
		_settle_body(k)
		WorkScheduler.charge(&"rubble", Time.get_ticks_usec() - t0)


## Builds every dirty cell, block and collider now (a load, a test).
func flush() -> void:
	for k: Vector2i in _dirty.keys():
		_build_cell(k)
	_dirty.clear()
	for bk: Vector2i in _dirty_blocks.keys():
		_build_block(bk)
	_dirty_blocks.clear()
	for k: Vector2i in _body_due.keys():
		_settle_body(k)
	_body_due.clear()


## Cell k's collider as its records stand now (none out of the ring).
func _settle_body(k: Vector2i) -> void:
	var c: DebrisRegistry.Cell = registry.cells.get(k) as DebrisRegistry.Cell
	if c != null and _in_ring(k) and not _away(k):
		_build_body(k, c)
	else:
		_drop_body(k)


func _build_cell(k: Vector2i) -> void:
	var c: DebrisRegistry.Cell = registry.cells.get(k) as DebrisRegistry.Cell
	if c == null or _away(k):
		_clear_cell(k)
		return
	var small: PackedFloat32Array = c.lot(0).small
	var n: int = DebrisRegistry.count(small)
	var mmi: MultiMeshInstance3D = _cell_mmi.get(k) as MultiMeshInstance3D
	if n == 0:
		if mmi:
			mmi.queue_free()
			_cell_mmi.erase(k)
	else:
		if mmi == null:
			mmi = _new_mmi("Cell_%d_%d" % [k.x, k.y], cfg.small_range)
			_cell_mmi[k] = mmi
		mmi.multimesh.instance_count = n
		mmi.multimesh.buffer = small
	if not _in_ring(k):
		_drop_body(k)
	elif not _body_due.has(k):
		_body_due[k] = Engine.get_physics_frames() + BODY_WAIT


## The big rubble of a block, and all there is of every other look.
func _build_block(bk: Vector2i) -> void:
	var bufs: Dictionary = {}  # what (_block_mmi) -> records
	for x: int in BLOCK:
		for z: int in BLOCK:
			var k := Vector2i(bk.x * BLOCK + x, bk.y * BLOCK + z)
			var c: DebrisRegistry.Cell = registry.cells.get(k) as DebrisRegistry.Cell
			if c == null or not c.packed.is_empty() or _away(k):
				continue
			for l: DebrisRegistry.Lot in c.lots:
				for big: int in 2:
					var from: PackedFloat32Array = l.big if big == 1 else l.small
					if from.is_empty() or (l.look == 0 and big == 0):
						continue
					var buf: PackedFloat32Array = bufs.get(l.look * 2 + big, PackedFloat32Array())
					buf.append_array(from)
					bufs[l.look * 2 + big] = buf
	var shown: Dictionary = _block_mmi.get_or_add(bk, {})
	for what: int in shown.keys():
		if not bufs.has(what):
			(shown[what] as Node).queue_free()
			shown.erase(what)
	for what: int in bufs:
		if not shown.has(what):
			# A block's middle may lie 90 m off a piece at one's feet.
			@warning_ignore("integer_division")
			shown[what] = _new_mmi("Block_%d_%d_%d" % [bk.x, bk.y, what], cfg.big_range if what % 2 == 1 else cfg.small_range, what / 2)
		var mm: MultiMesh = (shown[what] as MultiMeshInstance3D).multimesh
		mm.instance_count = DebrisRegistry.count(bufs[what] as PackedFloat32Array)
		mm.buffer = bufs[what]


func _new_mmi(label: String, range_end: float, look: int = 0) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = looks[look].mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.name = label
	mmi.multimesh = mm
	mmi.material_override = looks[look].mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = range_end  # spec 5.3: distance hides, the records stay
	mmi.visibility_range_end_margin = 30.0
	add_child(mmi)
	return mmi


func _clear_cell(k: Vector2i) -> void:
	var mmi: MultiMeshInstance3D = _cell_mmi.get(k) as MultiMeshInstance3D
	if mmi:
		mmi.queue_free()
		_cell_mmi.erase(k)
	_drop_body(k)


func _in_ring(k: Vector2i) -> bool:
	if _focus.x == INF:
		return true
	var centre := (Vector2(k) + Vector2(0.5, 0.5)) * DebrisRegistry.CELL
	return centre.distance_to(Vector2(_focus.x, _focus.z)) <= cfg.collider_ring


## Colliders follow the mech: cells entering or leaving the ring rebuild.
func _update_ring() -> void:
	var m: Node3D = GameState.mech as Node3D
	if m == null or not is_instance_valid(m) or not m.is_inside_tree():
		return
	var p: Vector3 = to_local(m.global_position)
	if _focus.x != INF and Vector2(p.x, p.z).distance_to(Vector2(_focus.x, _focus.z)) < DebrisRegistry.CELL:
		return
	_focus = p
	for k: Vector2i in registry.cells:
		if _in_ring(k) != _cell_body.has(k) and not _away(k):
			_dirty[k] = true


## One static server body per cell: the heightfield of its Baked pieces and
## a box per Frozen one, on WORLD, reporting the pool as the collider.
func _build_body(k: Vector2i, c: DebrisRegistry.Cell) -> void:
	_drop_body(k)
	var h: PackedFloat32Array = registry.heights(c)
	var big := PackedFloat32Array()
	for l: DebrisRegistry.Lot in c.lots:
		big.append_array(l.big)
	if h.is_empty() and big.is_empty():
		return
	var body: RID = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(body, Layers.RUBBLE)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_attach_object_instance_id(body, get_instance_id())
	var shapes: Array[RID] = []
	if not h.is_empty():
		var low: float = 0.0
		var top: float = 0.0
		for v: float in h:
			low = minf(low, v)
			top = maxf(top, v)
		var hs: RID = PhysicsServer3D.heightmap_shape_create()
		PhysicsServer3D.shape_set_data(hs, {"width": DebrisRegistry.HF, "depth": DebrisRegistry.HF, "heights": h, "min_height": low, "max_height": top})
		var half: float = float(DebrisRegistry.HF - 1) * 0.5
		PhysicsServer3D.body_add_shape(body, hs, Transform3D(Basis.IDENTITY, Vector3(float(k.x) * DebrisRegistry.CELL + half, 0.0, float(k.y) * DebrisRegistry.CELL + half)))
		shapes.append(hs)
	for i: int in DebrisRegistry.count(big):
		var xf: Transform3D = DebrisRegistry.record_xf(big, i)
		var bs: RID = PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(bs, Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length()) * 0.5)
		PhysicsServer3D.body_add_shape(body, bs, Transform3D(xf.basis.orthonormalized(), xf.origin))
		shapes.append(bs)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	PhysicsServer3D.body_set_space(body, get_world_3d().space)
	_cell_body[k] = body
	_cell_shapes[k] = shapes
	colliders += shapes.size()


func _drop_body(k: Vector2i) -> void:
	if not _cell_body.has(k):
		return
	PhysicsServer3D.free_rid(_cell_body[k] as RID)
	for s: RID in _cell_shapes[k]:
		PhysicsServer3D.free_rid(s)
	colliders -= (_cell_shapes[k] as Array).size()
	_cell_body.erase(k)
	_cell_shapes.erase(k)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:  # an origin shift moves the map
		for body: RID in _cell_body.values():
			PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)


# --- wake hookups -------------------------------------------------------------------------

func _on_explosion(pos: Vector3, radius: float, damage: float) -> void:
	if cfg.crater_damage > 0.0 and damage >= cfg.crater_damage and pos.y < minf(radius * 0.5, 5.0):
		crater(pos, clampf(radius * 0.45, 2.0, 12.0))
	# Spec 6.4: the blast's energy per cubic metre falls off over its radius;
	# pieces it gives more than their fracture energy break (queued).
	var c: Vector3 = to_local(pos)
	for i: int in _order:
		var d: float = to_local(_bodies[i].global_position).distance_to(c)
		if d < radius and _size[i] >= cfg.l1_size and damage * cfg.blast_fracture * (1.0 - d / radius) >= _toughness(i):
			_breaks.append(Vector2i(i, _gen[i]))
	wake(pos, radius * 1.3, minf(damage * cfg.blast_wake, cfg.blast_wake_max), cfg.wake_per_frame)


func _on_monster_step(pos: Vector3, strength: float) -> void:
	wake(pos, 10.0, cfg.footstep_wake * maxf(strength, 0.5), cfg.footstep_pieces, true)


func _on_mech_step(pos: Vector3, _side: int) -> void:
	wake(pos, 6.0, cfg.footstep_wake, cfg.footstep_pieces, true)


## Big fast chunks hurt the mech or monster: a small blast at the chunk
## so the hit lands on the nearest hitbox.
func _on_body_entered(other: Node, i: int) -> void:
	if other is Building:
		_hit_building(other as Building, i)
		return
	if not (other is Mech or other is Monster) or other == _shed[i]:
		return
	var speed: float = _vel[i].length()
	if _size[i] < layout.debris_damage_size or speed < layout.debris_damage_speed:
		return
	var b: RigidBody3D = _bodies[i]
	AudioManager.play_3d(&"debris_small", b.global_position, _size[i])
	if other is Mech and not may_hurt(other):
		return
	var info := DamageInfo.make(minf(_size[i] * speed * 0.1 * layout.debris_damage, layout.debris_damage_max), DamageInfo.Type.KINETIC, b.global_position, _vel[i].normalized(), self)
	info.poise = _size[i] * 2.0
	Combat.explode(get_world_3d().direct_space_state, b.global_position, _size[i] + 3.0, info, Layers.MECH_HITBOX | Layers.MONSTER_HITBOX, false)
	_vel[i] = Vector3.ZERO  # one hit per impact


## A shower of chunks and falling sections hurts a mech like one piece, every
## debris_damage_every seconds. (A kaiju takes them all: drop towers on it.)
func may_hurt(unit: Node) -> bool:
	var now: float = float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)
	if now - float(_hurt.get(unit, -INF)) < layout.debris_damage_every:
		return false
	_hurt[unit] = now
	return true


## Spec 6.4: a chunk's kinetic energy over what the building's structure
## takes per point of damage.
func _hit_building(b: Building, i: int) -> void:
	var speed: float = _vel[i].length()
	if speed < layout.debris_damage_speed or b.structure == null:
		return
	var box: Vector3 = (_bodies[i].get_child(1) as MeshInstance3D).scale
	var energy: float = 0.5 * box.x * box.y * box.z * material.density * speed * speed
	var at: Vector3 = _bodies[i].global_position
	Combat.hit(b, DamageInfo.make(energy / b.structure.energy_per_hp, DamageInfo.Type.KINETIC, at, _vel[i].normalized(), self))
	_vel[i] = Vector3.ZERO  # one hit per impact


## The mesh's own material, its texture tinted to average `color`.
static func _tinted(mesh: Mesh, color: Color, mean: Color) -> StandardMaterial3D:
	var m := (mesh.surface_get_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
	m.albedo_color = Color(color.r / mean.r, color.g / mean.g, color.b / mean.b)
	return m
