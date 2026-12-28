class_name Building
extends StaticBody3D
## A destructible building (spec 9.2). Its BuildingGrid cells are drawn with
## one MultiMesh per part (piers and road deck, window panels, pillars, floor
## plates and roofs, ground-floor doors), each a piece of the archetype's
## facade kit (real modular walls, spec v2.4 R7); its collision is the grid's merged boxes, rebuilt at
## most every few frames. Hits damage cells in cell space. Cells that lose
## their support break off in sections of a few floors, bottom first; a
## section falls, then crumbles on landing into debris, dust and a growing
## rubble pile, hurting whatever stands underneath. A building counts as
## destroyed once its live cells drop to destroyed_ratio of the start.

enum Part { BLOCK, PANEL, PILLAR, PILLAR_FLOOR, PLATE, DOOR, EAVE, SLOPE, RIDGE }

const PART_COUNT: int = 9
const LIT: Array[int] = [Part.PANEL, Part.DOOR, Part.BLOCK]  ## the parts with windows
const PLATE_T: float = 0.7
const DETACH_CELLS: int = 48  ## that break off in one job
const LANE_SLOPE: float = 0.4  ## rise to run of the heap beside it (wreck.gdshaderinc has it too)
const FLOOR_HOLDS: float = 0.65  ## share of a tall building's floor that must stand, or all above it comes down
const MOST_ROOMS: int = 72  ## of a building that are laid open with all that stands in them
const EMPTY: float = 80.0  ## s after the alarm the last have left by the stairs (room.gdshaderinc)
const MOST_LEAKS: int = 4  ## of its torn cables, pipes and gas lines at work at once
const LOW: int = 4  ## floors: no taller, a frame racks and a brick house loses wall after wall
const RUBBLE_MARGIN: float = 4.0
## The kit piece per Part (PANEL without windows: "wall"), cut for KIT_CELL
## (width, height) and scaled to the grid's cells.
const KIT_PIECES: Array[String] = ["block", "panel", "pillar", "pillar_floor", "plate", "door", "eave", "slope", "ridge"]
const KIT_CELL := Vector2(5.0, 3.0)
const KIT_PATH: String = "res://assets/models/city/kit_%s.glb"
const ROOF_PATH: String = "res://assets/models/city/%s.glb"
const FLAT_LOD: float = 0.15  ## m: the error at which a tower's relief goes (Viewport.mesh_lod_threshold)
const CONCRETE := Color(0.62, 0.6, 0.57)
const TURNS: Array[float] = [0.0, -PI * 0.5, PI, PI * 0.5]  ## to face each of BuildingGrid.DIRS
const VERGE: float = 1.1  ## a pitched roof's end cells are this much longer (derive_city_kit.py)
const BUCKLED := Color(0.5, 0.38, 0.32)  ## the colour of a column that gives way
## Effects spawned per hit at most (a big blast kills many cells at once).
const FX_PER_HIT: int = 4
## Ordered staged collapse timeline (spec v2.1 4.5).
const COLLAPSE_STAGES: Array[StringName] = [&"crack", &"groan", &"shed", &"fall", &"dust_pulse", &"settle"]

static var _meshes: Dictionary = {}  ## "kit:piece:w:h" -> ArrayMesh
static var _kit_mats: Dictionary = {}  ## kit -> its kit_facade ShaderMaterial
static var HIDDEN := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
static var _facade_mat: ShaderMaterial = null
static var _rubble_mat: StandardMaterial3D = null
static var _roof_props: Dictionary = {}  ## Vector2i(roof, antenna height) -> PackedScene
## Collider rebuild time in the current physics frame, all buildings (µs),
## and the highest seen: spec budget 2 ms per frame (perf_budget scenario).
static var rebuild_usec: int = 0
static var rebuild_usec_peak: int = 0
static var _rebuild_frame: int = -1

var grid: BuildingGrid = null
var archetype: BuildingArchetype = null
var layout: CityLayout = null
var city: City = null
var destroyed: bool = false
var lights: bool = true
## GameState.shader_time when it was first hit: whoever is inside runs (room.gdshaderinc).
var alarmed_at: float = 1.0e9
var mirrored: bool = false  ## shown in water and wet streets as it is: no chunk's boxes stand in for it
var rubble_height: float = 0.0
var base_color: Color = Color.WHITE
var worn := Vector2.ZERO  ## its look()
## Current collapse stage and ordered history of stages reached during collapse.
var collapse_stage: StringName = &""
var collapse_history: Array[StringName] = []

var _mmi: Array[MultiMeshInstance3D] = []  ## per Part (null when unused)
var _part: PackedByteArray = PackedByteArray()  ## per cell: Part of its main instance
var _main: PackedInt32Array = PackedInt32Array()  ## per cell: index in its part (-1 none)
var _stage: PackedByteArray = PackedByteArray()  ## per cell: damage stage shown
var _roof: PackedInt32Array = PackedInt32Array()  ## per cell: roof piece index in its _roof_on() part (-1 none)
var _gone: PackedByteArray = PackedByteArray()  ## per slot (cell; + grid size: its roof): 1 once its whole piece is no longer drawn
var block: int = 0  ## the StreetPlan.Block it stands on (0: none)
var _props: Dictionary = {}  ## cell -> Node3D standing on its roof
var _queue: Array[Array] = []  ## [FallingPart, its next band of cells]: waiting to break off, lowest first
var falling: Array[FallingPart] = []
var _struck := Vector3.INF  ## the last blow (building space): what falls leans that way
var _stage_time: float = 2.0  ## s the running collapse takes in all
var _collision_dirty: bool = false
var _collision_wait: int = 0
var _rubble: StaticBody3D = null
var _rubble_volume: float = 0.0
var _lane: Rect2 = Rect2()  ## what lies beside it, along the street: its place (building space, x z) ...
var _lane_volume: float = 0.0  ## ... and m3 of it
var _heap_seen: float = 0.0  ## how much of rubble_height shows so far
var _lane_seen: Rect2 = Rect2()
var _heap_grows: Tween
var _initial: int = 0
var _fuse: float = INF  ## s until what a breached tank holds goes off (BuildingArchetype.contents)
var _spent: bool = false  ## it did
var _razed: bool = false  ## a low one came down
var stubs: Dictionary[int, bool] = {}  ## cells of a fallen brick house that stay
var _rng := RandomNumberGenerator.new()
var _bufs: Array[PackedFloat32Array] = []  ## per Part: instance data from prepare(), until drawn
var _boxes: Array[AABB] = []  ## first collision boxes from prepare()
var _owners: Dictionary = {}  ## collision box (AABB) -> its shape owner
var _hurt := PackedInt32Array()  ## damaged cells of a restored record
var _burst_windows: Dictionary = {}  ## cell index -> true once its panes are broken
var _occluder: OccluderInstance3D = null
var solved: bool = false  ## its solve is done; the results wait for the next integrity job
var _burn_at := Vector3.INF  ## where it stood when _burn_xz was found
var _burn_cells := PackedInt32Array()  ## its columns within the fire floors
var _burn_xz := PackedVector2Array()  ## and where they stand
var _outline := PackedVector2Array()
var _outline_at := Vector3.INF
var _walls := PackedInt32Array()  ## WALL cells and their local ground spots, for window bursts
var _wall_xz := PackedVector2Array()
var _next_wave: float = 0.0
var _timeline_active: bool = false
var _timeline_t: float = 0.0
var _collapse_origin: Vector3 = Vector3.ZERO
var _collapse_mass: float = 0.0
var _dust_pulsed: bool = false
## Spec v2.3 6.1-6.2: what it is built of and its load paths.
var structure: MaterialDef = null
var facade: MaterialDef = null
var stress: StressGraph = null
var wreck: Wreckage = null  ## what is broken of it (made at the first blow)
var _rooms: Dictionary[int, bool] = {}  ## cells whose room was laid open: it is there for real, or was
var _leaks: Dictionary[int, Node3D] = {}  ## cell -> what runs out of its walls
var _open: Dictionary[int, bool] = {}  ## cells whose window somebody opened
var _left: Dictionary[int, bool] = {}  ## cells whose people are gone
var _bites: Array[Array] = []  ## [cell, the blow's place, its radius, the push (, the least it loses)]: fragments still to come off
## Columns that failed under load, sections that toppled (tests, F3).
var failed_columns: int = 0
var toppled: int = 0
var _stress_frame: int = -1
var _pass_dt: float = 0.0  ## seconds the running structural pass adds to buckling
var _pass_failures: int = 0  ## columns failed in the running pass
var _restress: float = 0.0  ## seconds to the next structural pass (progressive collapse)
var _cascade: Array[Vector2] = []  ## (wall cell, seconds left): glass bursting in a cascade
var _buckled: Dictionary = {}  ## column -> true once shown bent


## spec: {archetype, pos, nx, ny, nz, seed, rot, block} from CityGenerator.
func setup(spec: Dictionary, p_layout: CityLayout, p_city: City) -> void:
	layout = p_layout
	city = p_city
	block = int(spec.get("block", 0))
	if grid == null:
		prepare(spec, layout.cell_size)
	position = spec["pos"] as Vector3
	rotation.y = float(spec.get("rot", 0.0))
	collision_layer = Layers.LOW_BUILDINGS if grid.height() < city.low_height else Layers.BUILDINGS
	collision_mask = 0
	set_meta(&"damage_target", self)
	set_meta(&"is_building", true)
	_build_visuals()
	if not _hurt.is_empty():
		_show_stages(_hurt, false)
		_hurt = PackedInt32Array()
	for i: int in _burst_windows:  # a restored record's
		_shatter(i)
	if (spec.get("record", {}) as Dictionary).has("wreck"):
		_restore_wreck(spec["record"] as Dictionary)
	_build_props(int((spec.get("record", {}) as Dictionary).get("prop", ANY)))
	_rebuild_collision()
	_add_occluder()
	set_physics_process(false)


## An intact building hides what is behind it from the renderer (spec v2.3
## 2.7 occlusion culling): a box a little inside its walls (up to its first
## step), dropped at the first lost cell so a hole never hides anything.
func _add_occluder() -> void:
	if grid.alive_count < _initial:
		return
	var fp: Vector2 = footprint_size()
	var floors: PackedInt32Array = BuildingGrid.steps(archetype, grid.nx, grid.ny, grid.nz)
	var tall: float = float(floors[0] if not floors.is_empty() else grid.ny) * grid.cell.y
	var box := BoxOccluder3D.new()
	box.size = Vector3(fp.x * 0.9, tall * 0.95, fp.y * 0.9)
	_occluder = OccluderInstance3D.new()
	_occluder.occluder = box
	_occluder.position.y = tall * 0.475
	add_child(_occluder)


func _drop_occluder() -> void:
	if _occluder:
		_occluder.queue_free()
		_occluder = null


## The data half of setup (grid, colour, instance buffers, collision boxes,
## a spec "record" put back). It touches no node or server, so the
## ChunkStreamer runs it on a worker thread before the building is added.
func prepare(spec: Dictionary, width: float) -> void:
	archetype = spec["archetype"] as BuildingArchetype
	_rng.seed = int(spec["seed"])
	var nx: int = spec["nx"]
	var ny: int = spec["ny"]
	var nz: int = spec["nz"]
	if archetype.kind == BuildingArchetype.Kind.ELEVATED:
		grid = BuildingGrid.elevated(archetype, width, nx, ny, nz, int(spec["seed"]))
	else:
		grid = BuildingGrid.tower(archetype, width, nx, ny, nz, int(spec["seed"]))
	base_color = tint(archetype, _rng)
	worn = look(int(spec["seed"]))
	_initial = grid.alive_count
	_build_stress()  # design loads from the intact grid, before any saved damage
	if spec.has("record"):
		grid.restore(spec["record"] as Dictionary)
		_spent = grid.alive_count < _initial
		_razed = grid.alive_count * 2 <= _initial
		for i: int in grid.size():
			if grid.is_alive(i) and grid.hp[i] < grid.max_hp[i]:
				_hurt.append(i)
		for i: int in spec["record"].get("windows", []) as Array:
			_burst_windows[i] = true
		for i: int in spec["record"].get("left", []) as Array:
			_left[i] = true
		for i: int in spec["record"].get("open", []) as Array:
			_open[i] = true
		if spec["record"].has("left"):
			alarmed_at = 0.0
	for k: int in grid.size() if archetype.windows_per_cell > 0 else 0:
		var i: int = k * 7919 % grid.size()  # a prime's stride: panes burst all over a facade, not floor by floor
		if grid.type[i] == BuildingGrid.Cell.WALL:
			var c: Vector3 = grid.center(i)
			_walls.append(i)
			_wall_xz.append(Vector2(c.x, c.z))
	_visual_data()
	_boxes = grid.boxes()


## What a building's facade is painted: the first draws of its seed's `r`.
static func tint(arch: BuildingArchetype, r: RandomNumberGenerator) -> Color:
	var j: float = arch.color_jitter
	var paint: Color = arch.facade_color if arch.facade_paints.is_empty() else arch.facade_paints[r.randi() % arch.facade_paints.size()]
	return paint * Color(1.0 + r.randf_range(-j, j), 1.0 + r.randf_range(-j, j), 1.0 + r.randf_range(-j, j))


## Which of a house's walls (x) and roofs (y) it has, as shares of the kit's.
static func look(of: int) -> Vector2:
	var h: int = absi(hash(of))
	return Vector2(float(h % 3) + 0.5, float(floori(h / 3.0) % BuildingArchetype.ROOFS) + 0.5) / Vector2(3.0, float(BuildingArchetype.ROOFS))


func _build_stress() -> void:
	if stress != null or archetype == null:
		return
	structure = archetype.structure
	facade = archetype.facade
	stress = StressGraph.build(grid, structure, facade)
	stress.residual = layout.damaged_strength if layout else 0.0  # unit tests build without one


func height() -> float:
	return grid.height()


func footprint_size() -> Vector2:
	return Vector2(float(grid.nx) * grid.cell.x, float(grid.nz) * grid.cell.z)


## Its footprint's closed outline on the ground (world x, z), for the radar;
## built again only if it moved (an origin shift).
func outline() -> PackedVector2Array:
	if _outline.is_empty() or not global_position.is_equal_approx(_outline_at):
		_outline_at = global_position
		_outline.clear()
		var h: Vector2 = footprint_size() * 0.5
		for corner: Vector2 in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y), Vector2(-h.x, -h.y)]:
			var w: Vector3 = to_global(Vector3(corner.x, 0.0, corner.y))
			_outline.append(Vector2(w.x, w.z))
	return _outline


## Sections still waiting or falling, or collision still to rebuild.
func is_busy() -> bool:
	return not _queue.is_empty() or not falling.is_empty() or _collision_dirty or not _bites.is_empty()


# --- damage -----------------------------------------------------------------------

## Damage entry point (Combat.hit / Combat.explode). Area hits carry their
## radius and falloff is applied per cell.
func take_hit(info: DamageInfo, _collider: Object) -> int:
	if grid.alive_count == 0 or info.source == self:
		return DamageInfo.Hit.BUILDING
	var p: Vector3 = to_local(info.position)
	if info.radius <= 0.0 and info.direction.length_squared() > 0.0:
		p += (global_basis.inverse() * info.direction).normalized() * 0.3
	_struck = p
	alarm()
	var killed: PackedInt32Array = grid.damage(p, info.radius, info.amount * info.building_mult * archetype.weakness, layout.blast_core)
	_show_stages(grid.hurt)
	for i: int in grid.hurt:
		if _stage[i] > 0:
			_bites.append([i, p, info.radius, Vector3.ZERO])
	if not grid.hurt.is_empty():
		set_physics_process(true)
	if not killed.is_empty():
		_on_cells_destroyed(killed, info.position, info.radius)
	if not grid.torn.is_empty():  # the rim of a big blast comes down in one piece per few floors
		VfxManager.spawn(&"debris_dust", info.position, Vector3.UP, info.radius / 10.0)
		collapse(grid.torn)
		city.queue_integrity(self)
	return DamageInfo.Hit.BUILDING


## Damage stages: a cracked cell loses its panes, then fragments (_bite),
## with a puff of dust as it gets worse.
func _show_stages(cells: PackedInt32Array, puff: bool = true) -> void:
	for i: int in cells:
		var s: int = grid.stage(i, layout.stage_cracked_below, layout.stage_rebar_below)
		if s <= _stage[i] or _main[i] < 0 or _mmi[_part[i]] == null:
			continue
		_stage[i] = s
		if grid.type[i] == BuildingGrid.Cell.WALL and not _burst_windows.has(i):
			_shatter(i)
		if s == 2 and puff:
			VfxManager.spawn(&"rubble_puff", to_global(grid.center(i)), Vector3.UP, 0.8)


## Share of the starting cells still standing.
func intact_fraction() -> float:
	return float(grid.alive_count) / float(maxi(_initial, 1))


## Plowing (PlowRule): smashes the cells in a path `radius` wide from the
## ground at `at` up to `top` along `dir`, and rebuilds collision at once so
## the mech carries on. Returns the cells smashed.
func plow(at: Vector3, dir: Vector3, radius: float, top: float) -> int:
	var killed := PackedInt32Array()
	var h: float = radius * 0.5
	while h < top + radius * 0.5:
		for ahead: float in [0.0, radius]:
			killed.append_array(grid.damage(to_local(at + dir * ahead + Vector3(0.0, h, 0.0)), radius, 1.0e9))
		h += radius
	if killed.is_empty():
		return 0
	_struck = to_local(at)
	_on_cells_destroyed(killed, at)
	_rebuild_collision()
	return killed.size()


## Whether a ball (its space) reaches the room it stands or stood in.
func _within(p: Vector3, r: float) -> bool:
	var half := Vector3(footprint_size().x, height(), footprint_size().y) * 0.5
	return ((p - Vector3(0.0, half.y, 0.0)).abs() - half).max(Vector3.ZERO).length_squared() < r * r


## Whether a ball (world) may touch anything of it, standing or falling.
func reaches(at: Vector3, r: float) -> bool:
	var p: Vector3 = to_local(at)
	return _within(p, r) or falling.any(func(part: FallingPart) -> bool: return part.reaches(p, r))


## A limb pushes into it at `push` m/s (Contact): every cell its ball (world)
## reaches is gone, every stump there falls, what falls bursts on it. Rows that
## end below `floor_y` (world) hold.
func touch(at: Vector3, r: float, floor_y: float, push: Vector3) -> int:
	var p: Vector3 = to_local(at)
	var n: int = 0
	for part: FallingPart in falling:
		n += part.touch(p, r)
	if not _within(p, r):
		return n
	var row: int = maxi(grid.cell_of(Vector3(0.0, floor_y - global_position.y, 0.0)).y, 0) if floor_y > global_position.y else 0
	var killed: PackedInt32Array = grid.damage(p, r, 1.0e9, INF, row)
	if wreck != null and wreck.standing_count() > 0:
		var lo: Vector3i = grid.cell_of(p - Vector3.ONE * r)
		var hi: Vector3i = grid.cell_of(p + Vector3.ONE * r)
		for y: int in range(maxi(lo.y, row), mini(hi.y, grid.ny - 1) + 1):
			for z: int in range(maxi(lo.z, 0), mini(hi.z, grid.nz - 1) + 1):
				for x: int in range(maxi(lo.x, 0), mini(hi.x, grid.nx - 1) + 1):
					var i: int = grid.idx(x, y, z)
					for slot: int in [i, i + grid.size(), i + 2 * grid.size()]:
						if wreck.stands(slot) and not grid.is_alive(i):
							wreck.fell(slot, _blown(i, p, r, push), 0.0)
	if not killed.is_empty():
		_struck = p
		_on_cells_destroyed(killed, at, r * 2.0, push)  # nothing hangs on within its reach
		_collision_wait = mini(_collision_wait, 3)
	return n + killed.size()


## Another building falls on it: a lump of `mass` kg strikes at each of `at`
## (world), all at `push` m/s. Each spends its energy cell by cell as it goes
## in: a slow or light one leaves a crack, a section in full fall goes through
## several rooms. It gives the way it was pushed. Returns the J spent.
func rammed(at: PackedVector3Array, push: Vector3, mass: float) -> float:
	var per_hp: float = (structure.energy_per_hp if structure != null else 12000.0) / archetype.weakness
	var spent: float = 0.0
	var killed := PackedInt32Array()
	var hurt := PackedInt32Array()
	var way: Vector3 = (global_basis.inverse() * push).normalized() * grid.cell.x * 0.5
	var mid := Vector3.ZERO
	for from: Vector3 in at:
		mid += from / float(at.size())
		var p: Vector3 = to_local(from)
		var left: float = 0.5 * mass * push.length_squared() / per_hp
		for step: int in 16:
			var c: Vector3i = grid.cell_of(p)
			p += way
			if not grid.inside(c.x, c.y, c.z) or not grid.is_alive(grid.idx(c.x, c.y, c.z)):
				continue
			var takes: float = grid.hp[grid.idx(c.x, c.y, c.z)]
			killed.append_array(grid.damage(grid.center(grid.idx(c.x, c.y, c.z)), 0.0, left))
			hurt.append_array(grid.hurt)
			spent += minf(takes, left) * per_hp
			left -= takes
			if left <= 0.0:
				break
	_struck = global_basis.inverse() * Vector3(push.x, 0.0, push.z).normalized() * 20.0
	_show_stages(hurt)
	if not killed.is_empty():
		_on_cells_destroyed(killed, mid, grid.cell.x, push)
		AudioManager.play_world_delayed(structure.break_sound, mid, 60.0)
	return spent


## kg of one of its cells.
func cell_mass() -> float:
	return grid.cell.x * grid.cell.y * grid.cell.z * (structure.density * structure.fill if structure != null else 400.0)


## Loose lumps are mostly small, a few of them huge.
func _sized(size: Vector3) -> Vector3:
	return (size * (0.4 + 2.0 * pow(_rng.randf(), 3.0))).min(Vector3.ONE * 4.0)


## What a storage tank holds goes off (spec v2.8 5): the shell tears open and
## flies in sheets; most of its foot is left standing.
func _burst() -> void:
	_fuse = INF
	var mid: Vector3 = to_global(Vector3.UP * height() * 0.4)
	var torn := PackedInt32Array()
	var mouth: int = -1
	for i: int in grid.nx * grid.nz:  # the foot tears where it was hit
		if grid.is_alive(i) and (mouth < 0 or grid.center(i).distance_squared_to(_struck) < grid.center(mouth).distance_squared_to(_struck)):
			mouth = i
	for i: int in grid.size():
		if grid.is_alive(i) and (i == mouth or grid.coords(i).y > 0):
			grid.kill(i)
			torn.append(i)
	city.blow_up(archetype.contents, global_position, self)
	_on_cells_destroyed(torn, mid, maxf(footprint_size().x, height()))


func _on_cells_destroyed(killed: PackedInt32Array, from: Vector3, radius: float = 0.0, push: Vector3 = Vector3.ZERO) -> void:
	alarm()
	_drop_occluder()
	_drop_roof_dressing(killed)
	if archetype.contents != null and not _spent:
		_spent = true
		_fuse = archetype.contents.blast_delay
		set_physics_process(true)
	var blow: Vector3 = to_local(from)
	var fx: int = 0
	var gas: bool = false
	for i: int in killed:
		_bites.append([i, blow, radius, push])
		var at: Vector3 = to_global(grid.center(i))
		var m: MaterialDef = _material_of(i)
		if fx < FX_PER_HIT and m != null:
			fx += 1
			VfxManager.spawn(m.break_effect, at, (at - from).normalized(), m.break_scale)
			if m.dust_amount >= 1.0:
				VfxManager.spawn(&"rubble_puff", at, Vector3.UP, m.dust_amount)
		if grid.type[i] == BuildingGrid.Cell.WALL and facade != null and facade.cascade:
			_start_cascade(i)
		if _rng.randf() < layout.debris_per_cell:
			var out: Vector3 = (at - from).normalized() if at.distance_squared_to(from) > 1.0 else Vector3.UP
			var vel: Vector3 = out * _rng.randf_range(4.0, 12.0) + Vector3.UP * _rng.randf_range(2.0, 7.0)
			var f: FracturePatterns = layout.fracture
			var pat: int = _rng.randi() % f.patterns.size()
			var shard: int = _rng.randi() % f.shard_count(pat)
			var size: Vector3 = _sized((f.half_size(pat, shard) * 2.0 * grid.cell).clamp(Vector3.ONE, Vector3.ONE * 2.0))
			var anchor: Vector3 = _rebar_anchor(i)
			if anchor.is_finite():
				# Spec 6.1: the chunk hangs from the rebar of the cell it tore from.
				var b: int = city.debris.spawn(anchor + Vector3.DOWN * (size.y * 0.5 + 0.6), size, out * 1.5, _debris_color(), null, _lump())
				city.debris.hang(b, anchor, _rng.randf_range(layout.rebar_hold_min, layout.rebar_hold_max))
			else:
				city.debris.spawn(at + f.center(pat, shard) * grid.cell, size, vel, _debris_color(), null, _lump())
		_drop_prop(i)
		if not gas and grid.coords(i).y == 0 and _rng.randf() < layout.gas_line_chance:
			gas = true
			city.start_fire(at, grid.cell.x, layout.gas_line_fire_time)
	_let_go(killed)
	Events.building_damaged.emit(self, killed.size())
	_collision_dirty = true
	city.queue_integrity(self)
	set_physics_process(true)


# --- what is broken of it (spec v2.8 2-4) ------------------------------------------

func _wreckage() -> Wreckage:
	if wreck == null:
		wreck = Wreckage.new()
		wreck.name = "Wreckage"
		var fp: Vector2 = footprint_size()
		wreck.setup(archetype.kit, grid.cell, AABB(Vector3(-fp.x * 0.5, 0.0, -fp.y * 0.5), Vector3(fp.x, height() + grid.cell.y * 2.0, fp.y)), {
			&"look": Vector4(worn.x, worn.y, 1.0 if _spent else 0.0, 0.0), &"paint": Vector4(base_color.r, base_color.g, base_color.b, base_color.a),
			&"heap": _heap(), &"lane": Vector4.ZERO, &"lit_chance": archetype.lit_chance if lights else 0.0} as Dictionary[StringName, Variant])
		add_child(wreck)
	return wreck


## The rubble heap as the wreckage's shaders know it.
func _heap() -> Vector4:
	var f: Vector2 = footprint_size() * 0.5
	return Vector4(f.x + RUBBLE_MARGIN, f.y + RUBBLE_MARGIN, _heap_seen, global_rotation.y)


## The kit's piece that part `p` is drawn with.
func _piece_name(p: int) -> String:
	return KIT_PIECES[p] if p != Part.PANEL or archetype.windows_per_cell > 0 else "wall"


## A cell's piece (slot: the cell; + the grid's size: its roof) changes over
## to its fragments, all of them still there. False: there is none.
func _stand(slot: int) -> bool:
	if _wreckage().stands(slot):
		return true
	var n: int = grid.size()
	var i: int = slot % n
	var p: int = _roof_on(i).x if slot >= n else _part[i]
	var k: int = _roof[i] if slot >= n else _main[i]
	if k < 0 or _mmi[p] == null:
		return false
	if _is_gone(slot):
		return false
	var custom: Color = _mmi[p].multimesh.get_instance_custom_data(k)
	_hide_slot(slot)
	wreck.stand(slot, _piece_name(p), _part_transform(i, p) if slot < n else _roof_transform(i, _roof_on(i)), fposmod(custom.r, 1.0), custom.a > 0.5)
	return true


## What a blow at `at` takes off cell `i`: as much as it lost of its strength,
## the nearest fragments first. Of a cell that is gone, stumps still hang on
## to its neighbours.
func _bite(i: int, at: Vector3, r: float, push: Vector3 = Vector3.ZERO, least: float = 0.0) -> void:
	var n: int = grid.size()
	var dead: bool = not grid.is_alive(i)
	var share: float = 2.0 if dead else clampf(0.95 - grid.hp[i] / grid.max_hp[i], least, 0.7)
	var c: Vector3 = grid.center(i)
	var holds: Array[Vector3] = _live_sides(i)
	if not dead and c.y < grid.cell.y:
		holds.append(Vector3.DOWN)
	var stump := func(p: Vector3) -> bool:
		if p.distance_to(at) < r * 0.5:
			return false
		for d: Vector3 in holds:
			if absf(d.dot(grid.cell)) * 0.5 - (p - c).dot(d) < 0.7 + 0.6 * sin(p.x * 3.1 + p.y * 2.3 + p.z * 4.7):
				return true
		return false
	var vel: Vector3 = _blown(i, at, r, push)
	if _stand(i):
		if dead:
			wreck.strip(i, at, share, vel, 0.0, stump if not holds.is_empty() else Callable())
		else:
			wreck.strip(i, at, share, vel, 0.0, Callable(), holds)
		wreck.loosen(i, holds, _loose(i), 0.0)
	if (dead or share > 0.5) and _stand(i + n):
		wreck.strip(i + n, at, share, vel, 0.0)
	_lay_open(i, at, share, vel)


## Who looks through the hole in cell `i` sees its room (its slot in the
## Wreckage: the cell + twice the grid's size), and that of a cell which is
## gone the rooms beside it. What stood there comes down with the floor.
func _lay_open(i: int, at: Vector3, share: float, vel: Vector3) -> void:
	if archetype.rooms.is_empty():
		return
	var n: int = 2 * grid.size()
	var c: Vector3i = grid.coords(i)
	if grid.is_alive(i):
		if share > 0.25 and grid.type[i] == BuildingGrid.Cell.WALL:
			_furnish(i, _outward(i).x)
		wreck.strip(i + n, at, share, vel, 0.0)
		wreck.unseat(i + n, i, false, _loose(i), 0.0)
	else:
		if city.occupants:
			city.occupants.blown(self, i, vel)
		if not _rooms.has(i) and _part[i] != Part.PILLAR_FLOOR and _rooms.size() < MOST_ROOMS and _rng.randf() < 0.5:
			var room: int = room_of(i) & 127
			_rooms[i] = true
			wreck.burst(BuildingArchetype.ROOMS[floori(room / 8.0)], Transform3D(Basis(Vector3.UP, TURNS[maxi(_outward(i).x, 0)]), grid.center(i)), (room % 8 + _lamp(i)) / 8.0, vel, 0.0,
				Wreckage.ALONE, room % FractureSet.VARIANTS)
		wreck.fell(i + n, vel, 0.0)
		_seal(i)
		for k: int in 4:
			var q: Vector2i = Vector2i(c.x, c.z) + BuildingGrid.DIRS[k]
			if grid.inside(q.x, c.y, q.y):
				var j: int = grid.idx(q.x, c.y, q.y)
				_furnish(j, (k + 2) % 4)
				wreck.open_side(j + n, -Vector3(BuildingGrid.DIRS[k].x, 0.0, BuildingGrid.DIRS[k].y), false, _loose(j), 0.0)
	if c.y > 0:
		wreck.unseat(i + n - grid.nx * grid.nz, i, true, _loose(i), 0.0, not grid.is_alive(i))
	if _roof[i] >= 0:
		wreck.unseat(i + n, i + grid.size(), true, _loose(i), 0.0)


## The room of cell `i` stands there for real from now on, open towards its
## windows or, deeper in, `side` (of BuildingGrid.DIRS). Not round a pillar.
## ponytail: MOST_ROOMS a building (150,000 triangles), the rest stays bare; by distance if that shows.
func _furnish(i: int, side: int) -> void:
	if not grid.is_alive(i) or _rooms.has(i) or side < 0 or _part[i] == Part.PILLAR_FLOOR or _rooms.size() >= MOST_ROOMS:
		return
	_rooms[i] = true
	if city.occupants:
		city.occupants.expose(self, i, side)
	var room: int = room_of(i) & 127
	var out: int = _outward(i).x
	side = out if out >= 0 else side
	wreck.stand(i + 2 * grid.size(), BuildingArchetype.ROOMS[floori(room / 8.0)], Transform3D(Basis(Vector3.UP, TURNS[side]), grid.center(i)),
		(room % 8 + _lamp(i)) / 8.0, false, room % FractureSet.VARIANTS)
	var c: Vector3i = grid.coords(i)
	for d: Vector2i in BuildingGrid.DIRS:  # a corner's other window
		if d != BuildingGrid.DIRS[side] and grid.type_at(c.x + d.x, c.y, c.z + d.y) == BuildingGrid.Cell.EMPTY:
			wreck.open_side(i + 2 * grid.size(), Vector3(d.x, 0.0, d.y), true, Vector3.ZERO, 0.0)
	if _leaks.size() < MOST_LEAKS and _rng.randf() < 0.3:
		_leak(i, BuildingGrid.DIRS[side], floori(room / 8.0))


## What ran through the walls of a room just torn open (spec v2.8 6.2): gas
## burns in a kitchen or a plant room, elsewhere a cable spits sparks or a pipe sprays.
## ponytail: a picture, it hurts and heats nothing; City.start_fire if it should.
func _leak(i: int, way: Vector2i, room: int) -> void:
	var out := Vector3(way.x, 0.0, way.y)
	var time: float = _rng.randf_range(14.0, 45.0)
	var at := Node3D.new()
	add_child(at)
	_leaks[i] = at
	if room in [4, 7]:
		at.position = grid.center(i) + out * _rng.randf_range(-1.5, 0.5) + Vector3.DOWN * grid.cell.y * 0.28
		for e: StringName in [&"fire", &"fire_tongues"]:
			var flame: GPUParticles3D = VfxManager.attach(e, at, Vector3.ZERO, Vector3.UP, time)
			if flame:
				EffectLibrary.set_layer_scale(flame, 0.4)
		var light: OmniLight3D = EffectLibrary.lamp(Color(1.0, 0.55, 0.2), 14.0)
		light.light_volumetric_fog_energy = 0.0
		light.light_energy = 2.5
		at.add_child(light)
		light.position = Vector3.UP * 1.2
		VfxManager.lights.add(light, 0.4)
	else:
		var sparks: bool = _rng.randf() < 0.6
		at.position = grid.center(i) + out * _rng.randf_range(0.0, 1.8) + Vector3(out.z, 0.0, out.x) * _rng.randf_range(-1.8, 1.8) + Vector3.UP * grid.cell.y * 0.27
		var p: GPUParticles3D = VfxManager.attach(&"spark_fountain" if sparks else &"coolant_spray", at, Vector3.ZERO, global_basis * (out * 0.7 + Vector3.DOWN), time)
		if p:
			EffectLibrary.set_layer_scale(p, 0.4)
	get_tree().create_timer(time + 2.0, false).timeout.connect(_seal.bind(i))


## Nothing runs there any more: spent, or the room is gone.
func _seal(i: int) -> void:
	if _leaks.has(i):
		_leaks[i].queue_free()
		_leaks.erase(i)


## The sides on which cell `i` has a neighbour that stands.
func _live_sides(i: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var c: Vector3i = grid.coords(i)
	for d: Vector3i in [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
		var q: Vector3i = c + d
		if grid.inside(q.x, q.y, q.z) and grid.is_alive(grid.idx(q.x, q.y, q.z)):
			out.append(Vector3(d))
	return out


## Stumps that hung on to one of `cells` come down once nothing holds them.
func _let_go(cells: PackedInt32Array) -> void:
	if wreck == null:
		return
	for i: int in cells:
		var c: Vector3i = grid.coords(i)
		for d: Vector3i in [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
			var q: Vector3i = c + d
			if not grid.inside(q.x, q.y, q.z):
				continue
			var j: int = grid.idx(q.x, q.y, q.z)
			if wreck.stands(j) and not grid.is_alive(j):
				var holds: Array[Vector3] = _live_sides(j)
				if holds.is_empty():
					wreck.fell(j, _loose(j), 0.0)
					wreck.fell(j + 2 * grid.size(), _loose(j), 0.0)
				else:
					wreck.loosen(j, holds, _loose(j), 0.0)


## How fragments fly from a blow at `at` (building space): out of the wall
## they were in, away from it, up; or before whoever pushes. World axes.
func _blown(i: int, at: Vector3, r: float, push: Vector3 = Vector3.ZERO) -> Vector3:
	var hard: float = 0.6 + r / 14.0
	var v: Vector3 = (grid.center(i) - at).normalized() * _rng.randf_range(0.0, 5.0) + Vector3.UP * _rng.randf_range(0.5, 5.0)
	var side: int = _outward(i).x
	if push != Vector3.ZERO:
		return global_basis * v + push.limit_length(18.0) * _rng.randf_range(0.5, 1.15)
	if side >= 0:
		var d: Vector2i = BuildingGrid.DIRS[side]
		v += Vector3(d.x, 0.0, d.y) * _rng.randf_range(2.0, 9.0)
	return global_basis * v * hard


## And those that only lost their hold.
func _loose(i: int) -> Vector3:
	var v := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.5, 0.5), _rng.randf_range(-1.0, 1.0))
	var side: int = _outward(i).x
	if side >= 0:
		v += Vector3(BuildingGrid.DIRS[side].x, 0.0, BuildingGrid.DIRS[side].y) * _rng.randf_range(0.3, 2.5)
	return global_basis * v


func _restore_wreck(from: Dictionary) -> void:
	_rubble_volume = float(from["rubble"])
	rubble_height = float(from["heap"])
	_lane = from.get("lane", Rect2())
	_wreckage().restore(from["wreck"] as Dictionary)
	_rebuild_rubble()
	for i: int in from.get("rooms", []):
		_rooms[i] = true
	for slot: int in wreck._standing:
		if slot < 2 * grid.size():
			_hide_slot(slot)


func _material_of(i: int) -> MaterialDef:
	_build_stress()
	return facade if grid.type[i] == BuildingGrid.Cell.WALL else structure


## Where a broken cell's chunk hangs from rebar: the face it shares with a
## live neighbour above or beside it (rebar_chance of reinforced cells), else
## INF.
func _rebar_anchor(i: int) -> Vector3:
	if structure == null or not structure.rebar or _rng.randf() >= layout.rebar_chance:
		return Vector3.INF
	var c: Vector3i = grid.coords(i)
	for d: Vector3i in [Vector3i(0, 1, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		var q: Vector3i = c + d
		if grid.inside(q.x, q.y, q.z) and grid.is_alive(grid.idx(q.x, q.y, q.z)):
			var face: Vector3 = grid.center(i) + Vector3(d) * grid.cell * 0.5
			if d.y == 0:
				face.y += grid.cell.y * 0.4  # bars along the slab edge
			return to_global(face)
	return Vector3.INF


## Spec 6.1 glass: a curtain wall bursts outward from a broken panel, the
## nearest panels first.
func _start_cascade(i: int) -> void:
	var c: Vector3i = grid.coords(i)
	var r: int = layout.cascade_reach
	for y: int in range(maxi(c.y - r, 0), mini(c.y + r, grid.ny - 1) + 1):
		for z: int in range(maxi(c.z - r, 0), mini(c.z + r, grid.nz - 1) + 1):
			for x: int in range(maxi(c.x - r, 0), mini(c.x + r, grid.nx - 1) + 1):
				var j: int = grid.idx(x, y, z)
				if j == i or grid.type[j] != BuildingGrid.Cell.WALL or not grid.is_alive(j) or _burst_windows.has(j):
					continue
				var d: float = Vector3(x - c.x, y - c.y, z - c.z).length()
				if d <= float(r):
					_burst_windows[j] = true
					_cascade.append(Vector2(j, d * layout.cascade_step))
	if not _cascade.is_empty():
		set_physics_process(true)


func _step_cascade(delta: float) -> void:
	var sound := Vector3.INF
	var n: int = 0
	for k: int in range(_cascade.size() - 1, -1, -1):
		var e: Vector2 = _cascade[k]
		e.y -= delta
		_cascade[k] = e
		if e.y > 0.0:
			continue
		_cascade.remove_at(k)
		var j: int = int(e.x)
		_shatter(j)
		var wp: Vector3 = to_global(grid.center(j))
		var away: Vector3 = (global_basis * Vector3(grid.center(j).x, 0.0, grid.center(j).z)).normalized() + Vector3.UP * 0.2
		VfxManager.spawn(&"glass_shards", wp + away * 1.2, away.normalized(), facade.break_scale)
		sound = wp
		n += 1
	if n > 0:
		AudioManager.play_world_delayed(&"glass_burst", sound, float(n))


## The panes of cell `i` are broken from now on: a seed (INSTANCE_CUSTOM.r) of 1 or more says so to the facade shaders.
func _shatter(i: int) -> void:
	_burst_windows[i] = true
	if archetype.windows_per_cell <= 0 or _main[i] < 0 or _mmi[_part[i]] == null:
		return
	var mm: MultiMesh = _mmi[_part[i]].multimesh
	var c: Color = mm.get_instance_custom_data(_main[i])
	if c.r < 1.0:
		c.r += 1.0
		mm.set_instance_custom_data(_main[i], c)


## Panels burst so far by cascades, shockwaves and hits.
func burst_count() -> int:
	return _burst_windows.size()


## The damage to keep while the chunk is unloaded (BuildingGrid.record and the broken windows).
func record() -> Dictionary:
	var r: Dictionary = grid.record()
	r["windows"] = _burst_windows.keys()
	r["prop"] = _props.keys()[0] if not _props.is_empty() else -1
	if wreck != null:
		r["wreck"] = wreck.record()
		r["rooms"] = _rooms.keys()
	if alarmed_at < 1.0e9:
		r["left"] = _left.keys()
		r["open"] = _open.keys()
		r["rubble"] = _rubble_volume
		r["heap"] = rubble_height
		r["lane"] = _lane
	return r


# --- structural integrity and collapse ----------------------------------------------

## City's time-sliced pass: cells that lost support start to collapse.
func run_integrity() -> void:
	_build_stress()
	if grid.alive_count > 0 and _gives_way(0):
		collapse(PackedInt32Array())
		return
	if solved:
		solved = false
		_apply_solve()
		return
	var f: int = Engine.get_physics_frames()
	if not stress.solving():
		var dt: float = float(f - _stress_frame) / float(Engine.physics_ticks_per_second)
		if _stress_frame >= 0 and dt < layout.stress_step_time:
			# Between passes: the support pass alone.
			_wait_restress(layout.stress_step_time - dt)
			var probe_t1: int = PerfProbe.start()
			var gone: PackedInt32Array = grid.unsupported()
			PerfProbe.stop(&"building.support_pass", probe_t1)
			if not gone.is_empty():
				probe_t1 = PerfProbe.start()
				collapse(_with_it(gone))
				PerfProbe.stop(&"building.support_collapse", probe_t1)
			return
		_pass_dt = 0.0 if _stress_frame < 0 else minf(dt, 1.0)
		_pass_failures = 0
		_stress_frame = f
		stress.begin()
	var probe_t0: int = PerfProbe.start()
	var done: bool = stress.step(layout.stress_cells_per_job)
	PerfProbe.stop(&"building.stress_step", probe_t0)
	solved = done
	city.queue_integrity(self)  # the solve goes on, or its results take a job of their own (a collapse costs as much)


## A finished solve's results: the sections it left unsupported fall, then
## the worst overloaded column fails (and the solve runs again) or buckles.
func _apply_solve() -> void:
	var probe_t0: int
	var lost: PackedInt32Array = stress.unsupported()
	if not lost.is_empty():
		probe_t0 = PerfProbe.start()
		collapse(_with_it(lost))
		PerfProbe.stop(&"building.stress_collapse", probe_t0)
	var worst: int = stress.worst_column(_pass_dt)
	_pass_dt = 0.0
	_show_buckling()
	if worst >= 0 and grid.is_alive(worst):
		grid.kill(worst)
		failed_columns += 1
		_pass_failures += 1
		var at: Vector3 = to_global(grid.center(worst))
		AudioManager.play_world_delayed(structure.break_sound, at, 40.0)
		_on_cells_destroyed(PackedInt32Array([worst]), at)
		if _pass_failures < layout.stress_failures_per_pass:
			stress.begin()  # its load moves to the neighbours: solve again
			city.queue_integrity(self)
		else:
			_wait_restress(layout.stress_step_time)
		return
	if not _buckled.is_empty():
		_wait_restress(layout.stress_step_time)


func _wait_restress(t: float) -> void:
	if _restress <= 0.0:
		_restress = maxf(t, 0.01)
		set_physics_process(true)


## Buckling columns (ductile, overloaded) show bent: dark, a puff of dust.
func _show_buckling() -> void:
	var fx: bool = false
	for i: int in stress.buckled():
		if _buckled.has(i):
			continue
		_buckled[i] = true
		if _main[i] >= 0 and _mmi[_part[i]] != null:
			_mmi[_part[i]].multimesh.set_instance_color(_main[i], _cell_color(i) * BUCKLED)
		if not fx:  # one puff a pass, after the slice: effects cost more than the solve
			fx = true
			VfxManager.spawn.call_deferred(structure.break_effect, to_global(grid.center(i)), Vector3.UP, structure.break_scale * 0.6)
	for i: int in _buckled.keys():
		if not grid.is_alive(i):
			_buckled.erase(i)


## Spec 6.2 secondary collapse: fire at `at` (global) within `r` heats the
## lower floors' columns; a structure that WEAKENS loses strength there.
func burn(at: Vector3, r: float, dt: float) -> void:
	if stress == null or structure.fire != MaterialDef.Burn.WEAKENS or grid.alive_count == 0:
		return
	var p: Vector3 = to_local(at)
	var warmed: bool = false
	for y: int in mini(layout.fire_floors, grid.ny):
		for z: int in grid.nz:
			for x: int in grid.nx:
				var i: int = grid.idx(x, y, z)
				if grid.type[i] == BuildingGrid.Cell.COLUMN and grid.is_alive(i):
					var c: Vector3 = grid.center(i)
					if Vector2(c.x - p.x, c.z - p.z).length() <= r:
						stress.warm(i, dt)
						warmed = true
	if warmed:
		city.queue_integrity(self)


## The city's fire grid burning under the lower floors' columns heats them
## (City's fire step; only structures that weaken in fire).
func burn_from(fire: FireGrid, dt: float) -> void:
	if stress == null or structure.fire != MaterialDef.Burn.WEAKENS or grid.alive_count == 0:
		return
	if _burn_at != global_position:  # where its low columns stand, kept (an origin shift moves them)
		_burn_at = global_position
		_burn_cells.clear()
		_burn_xz.clear()
		var top: int = mini(layout.fire_floors, grid.ny) * grid.nx * grid.nz
		var xf: Transform3D = global_transform
		for i: int in stress.columns():
			if i < top:
				var p: Vector3 = xf * grid.center(i)
				_burn_cells.append(i)
				_burn_xz.append(Vector2(p.x, p.z))
	var warmed: bool = false
	for j: int in _burn_cells.size():
		var i: int = _burn_cells[j]
		if grid.is_alive(i) and fire.is_burning(_burn_xz[j]):
			stress.warm(i, dt)
			warmed = true
	if warmed:
		city.queue_integrity(self)


## Shatters intact perimeter window cells whose horizontal distance from `origin`
## lies inside [r_inner, r_outer] (spec v2.1 4.5 shockwave window cascade).
func burst_windows_in_band(origin: Vector3, r_inner: float, r_outer: float, max_bursts: int = 6) -> int:
	if destroyed or grid == null or archetype == null or archetype.windows_per_cell <= 0:
		return 0
	var count: int = 0
	var r0_sq: float = r_inner * r_inner
	var r1_sq: float = r_outer * r_outer
	# A building only turns about Y: ground distances match in its own space.
	var lo: Vector3 = to_local(origin)
	var o2 := Vector2(lo.x, lo.z)
	var sound_pos := Vector3.ZERO
	for k: int in _walls.size():
		if count >= max_bursts:
			break
		var d_sq: float = _wall_xz[k].distance_squared_to(o2)
		if d_sq < r0_sq or d_sq > r1_sq:
			continue
		var i: int = _walls[k]
		if _burst_windows.has(i) or not grid.is_alive(i):
			continue
		_shatter(i)
		count += 1
		var wp: Vector3 = to_global(grid.center(i))
		sound_pos = wp
		var away := Vector3(wp.x - origin.x, 0.25, wp.z - origin.z).normalized()
		VfxManager.spawn(&"glass_shards", wp + away * 1.2, away, 1.0)
	if count > 0:
		AudioManager.play_world_delayed(&"glass_burst", sound_pos, float(count))
	return count


## Where a tall building's foot is gone on one side: the way to it, or zero.
func _cut_side(falls: PackedInt32Array, lowest: int) -> Vector3:
	if archetype.kind != BuildingArchetype.Kind.TOWER or height() < 1.6 * minf(footprint_size().x, footprint_size().y):
		return Vector3.ZERO
	var now: Dictionary[int, bool] = {}
	for i: int in falls:
		now[i] = true
	var off := Vector3.ZERO
	var n: int = 0
	for i: int in grid.nx * grid.nz * mini(maxi(lowest, 3), grid.ny):
		if grid.max_hp[i] > 0.0 and not grid.is_alive(i) and not now.has(i):
			off += grid.center(i) * Vector3(1.0, 0.0, 1.0)
			n += 1
	off /= maxf(float(n), 1.0)
	return off.normalized() if off.length() > 0.15 * minf(footprint_size().x, footprint_size().y) else Vector3.ZERO


## A tall building that has lost too much of the floor under what falls
## (`lost`, lowest first) comes down whole from there, not in slices.
func _with_it(lost: PackedInt32Array) -> PackedInt32Array:
	if archetype.kind != BuildingArchetype.Kind.TOWER or grid.ny <= LOW:
		return lost
	var n: int = grid.nx * grid.nz
	var low: int = grid.coords(lost[0]).y
	for y: int in range(maxi(low - 1, 0), low + 1):
		var had: int = 0
		var has: int = 0
		for i: int in range(y * n, y * n + n):
			had += int(grid.max_hp[i] > 0.0)
			has += int(grid.is_alive(i) and not lost.has(i))
		if float(has) < float(had) * FLOOR_HOLDS:
			var all := PackedInt32Array()
			for i: int in range((y + 1) * n if y < low else low * n, grid.size()):
				if grid.is_alive(i) and (i >= (y + 1) * n or lost.has(i)):
					all.append(i)
			return all
	return lost


func _row_stands(y: int) -> bool:
	for i: int in grid.nx * grid.nz:
		if grid.is_alive(i + y * grid.nx * grid.nz):
			return true
	return false


## Breaks `cells` off in bands of section_floors floors, bottom first, driving
## the staged collapse timeline: crack -> groan -> shed -> fall -> dust_pulse -> settle.
## A low building goes as one (spec v2.8 5.1): a frame (MaterialDef.racks) shears
## over sideways, one of bricks loses the wall that was hit first (this very
## function, with the `side` it topples to), and stubs of the others stay.
func collapse(cells: PackedInt32Array, side: Vector3 = Vector3.ZERO) -> void:
	var low: bool = side == Vector3.ZERO and _gives_way(cells.size())
	if low:
		_razed = true
		side = _side_hit()
		cells = PackedInt32Array(range(grid.size()))
		if not structure.racks:
			var wall := PackedInt32Array()
			cells = _wall_by_wall(side, wall)
			collapse(wall, side)
	alarm()
	if city.occupants:
		city.occupants.bail(self, cells)
	_drop_occluder()
	_drop_roof_dressing(cells)
	var bands: Dictionary[int, PackedInt32Array] = {}
	var lo := Vector3i(grid.nx, grid.ny, grid.nz)
	var hi := Vector3i.ZERO
	var gone := PackedInt32Array()
	for i: int in cells:
		if not grid.is_alive(i):
			continue
		grid.kill(i)
		gone.append(i)
		var q: Vector3i = grid.coords(i)
		lo = lo.min(q)
		hi = hi.max(q)
		var band: int = floori(float(q.y) / float(maxi(layout.section_floors, 1)))
		if not bands.has(band):
			bands[band] = PackedInt32Array()
		bands[band].append(i)
	if gone.is_empty():
		return
	var lowest: int = lo.y
	var half: Vector3 = grid.cell * 0.5
	var box := AABB(grid.center(grid.idx(lo.x, lo.y, lo.z)) - half, Vector3(hi - lo + Vector3i.ONE) * grid.cell)
	if not _timeline_active:
		_stage_time = _duration(box.size.y)
	var fall: float = _duration(box.end.y) * 0.55
	var toward: Vector3 = (_struck - box.get_center()) * Vector3(1.0, 0.0, 1.0)
	if _struck == Vector3.INF or toward.length() < 1.0:
		toward = Vector3.RIGHT.rotated(Vector3.UP, _rng.randf_range(0.0, TAU))
	var body := FallingPart.new()
	body.name = "FallingPart"
	add_child(body)
	var tip: Dictionary = StressGraph.topple(grid, gone if archetype.kind == BuildingArchetype.Kind.TOWER else bands[bands.keys().max()])  # a span turns where its deck tore
	var stack: bool = grid.nx * grid.nz == 1
	var cut: Vector3 = toward.normalized() if stack else _cut_side(gone, lowest)
	if tip.is_empty() and cut != Vector3.ZERO:  # it goes over the side it was cut from
		var out: Vector3 = cut * (0.4 * grid.cell.x if stack else 0.25 * minf(box.size.x, box.size.z))
		tip = {"hinge": Vector3(out.x, box.position.y, out.z), "axis": Vector3.UP.cross(cut), "dir": cut, "held": [] as Array[int], "rest": box.position.y}
		while tip["rest"] > 0.01 and not _row_stands(roundi(float(tip["rest"]) / grid.cell.y) - 1):  # onto its stump, or the ground
			tip["rest"] -= grid.cell.y
	if side != Vector3.ZERO:
		tip = {} if low else {"hinge": side * footprint_size().x * 0.5 if side.x != 0.0 else side * footprint_size().y * 0.5, "axis": Vector3.UP.cross(side), "dir": side, "held": [] as Array[int]}
	var soon: float = 0.02 if stack or structure.racks or not low else 0.6
	body.setup(self, box, soon if stack or side != Vector3.ZERO else maxf(_stage_time * 0.35 - (_timeline_t if _timeline_active else 0.0), 0.02), clampf(2.0 * box.end.y / (fall * fall), 5.0, Wreckage.PULL),
		tip, toward.normalized())
	body.racks = side if low and structure.racks else Vector3.ZERO
	body.stands = side != Vector3.ZERO and (structure.racks or not low)
	if not tip.is_empty():
		toppled += 1
	falling.append(body)
	var keys: Array[int] = bands.keys()
	keys.sort()
	for k: int in keys:
		for from: int in range(0, bands[k].size(), DETACH_CELLS):
			_queue.append([body, bands[k].slice(from, from + DETACH_CELLS)])
			body.waiting += 1
	var mass: float = float(cells.size()) * grid.cell.x * grid.cell.y * grid.cell.z
	var origin: Vector3 = to_global(Vector3(0.0, float(lowest) * grid.cell.y, 0.0))
	_collapse_origin = origin
	_collapse_mass += mass
	if not _timeline_active:
		_timeline_active = true
		_timeline_t = 0.0
		_next_wave = 0.0
		_dust_pulsed = false
		_enter_collapse_stage(&"crack")
	Events.building_collapse_started.emit(self, origin, mass)
	AudioManager.play_world_delayed(structure.fall_sound, origin, mass)
	_collision_dirty = true
	set_physics_process(true)


## A low building that has lost too much to stand, `more` cells included.
func _gives_way(more: int) -> bool:
	return not _razed and not structure.rebar and grid.ny <= LOW and mini(grid.nx, grid.nz) > 2 \
		and _initial - grid.alive_count + more >= _initial * (0.35 if structure.racks else 0.5)


## The side (of its four) that was hit last.
func _side_hit() -> Vector3:
	var at: Vector3 = _struck if _struck != Vector3.INF else Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
	var x: float = at.x / footprint_size().x
	var z: float = at.z / footprint_size().y
	return Vector3(signf(x), 0.0, 0.0) if absf(x) > absf(z) else Vector3(0.0, 0.0, 1.0 if z >= 0.0 else -1.0)


## A brick house's cells: its `wall` on `side`, and what falls after it. Stubs
## of the other walls, higher at the corners, are left out: they stand, torn off above.
func _wall_by_wall(side: Vector3, wall: PackedInt32Array) -> PackedInt32Array:
	var rest := PackedInt32Array()
	for i: int in grid.size():
		if not grid.is_alive(i):
			continue
		var c: Vector3i = grid.coords(i)
		var ex: bool = c.x == 0 or c.x == grid.nx - 1
		var ez: bool = c.z == 0 or c.z == grid.nz - 1
		if grid.center(i).dot(side) > absf((grid.center(grid.size() - 1) * side).dot(Vector3.ONE)) - 0.1:
			wall.append(i)
		elif (ex or ez) and (_rng.randf() < (0.8 if ex and ez else 0.5) if c.y == 0 else ex and ez and stubs.has(i - grid.nx * grid.nz) and _rng.randf() < 0.4):
			stubs[i] = true
			grid.hp[i] = minf(grid.hp[i], grid.max_hp[i] * 0.4)
			_bites.append([i, grid.center(i) + Vector3(0.0, grid.cell.y * 0.5, 0.0) - side, grid.cell.y * 0.8, side])
		else:
			rest.append(i)
	return rest


## Deepest sag (m) of a span still hanging before it drops.
func max_sag() -> float:
	var m: float = 0.0
	for f: FallingPart in falling:
		m = maxf(m, f.sag)
	return m


## Spec v2.8 5.2: how long `high` metres take to come down, from the first
## crack to the last stone (s): 8 % cracks, 12 % groans, 15 % sheds, 55 % falls.
## A little less than the spec's middle, within its 20 %.
static func _duration(high: float) -> float:
	return clampf(1.5 + 0.12 * high, 2.0, 14.0) * 0.85


func _enter_collapse_stage(stage: StringName) -> void:
	if collapse_stage == stage:
		return
	collapse_stage = stage
	if not collapse_history.has(stage):
		collapse_history.append(stage)
	match stage:
		&"crack":
			VfxManager.spawn(&"rubble_puff", _collapse_origin, Vector3.UP, 1.4)
			AudioManager.play_world_delayed(structure.break_sound, _collapse_origin, _collapse_mass)
		&"groan":
			AudioManager.play_world_delayed(structure.break_sound if grid.ny <= LOW else &"building_groan", _collapse_origin, _collapse_mass)
		&"shed":
			var fp: Vector2 = footprint_size() * 0.5
			if archetype.windows_per_cell > 0:
				VfxManager.spawn(&"glass_shards", _collapse_origin + Vector3(fp.x, 4.0, 0.0), Vector3.RIGHT, 1.4)
				VfxManager.spawn(&"glass_shards", _collapse_origin + Vector3(-fp.x, 4.0, 0.0), Vector3.LEFT, 1.4)
				AudioManager.play_world_delayed(&"glass_burst", _collapse_origin, 6.0)
			VfxManager.spawn(&"debris_dust", _collapse_origin, Vector3.UP, 1.6)
		&"dust_pulse":
			_dust_pulsed = true
			var plume_scale: float = clampf(sqrt(maxf(_collapse_mass, 200.0)) / 24.0, 1.0, 2.8) * (0.5 if grid.ny > LOW else 1.0)  # a tall one's big waves come as it strikes: _land
			if grid.ny <= LOW:
				_dust_column(plume_scale)
			# Spec v2.3 7.4: a ground-hugging wave rolls out, and surges down the streets on each side.
			var ground := Vector3(_collapse_origin.x, global_position.y + 2.0, _collapse_origin.z)
			VfxManager.spawn(&"dust_wave", ground, Vector3.UP, plume_scale)
			var half: Vector2 = footprint_size() * 0.5
			for d: Vector3 in [global_basis.x, -global_basis.x, global_basis.z, -global_basis.z]:
				var reach: float = half.x if absf(d.dot(global_basis.x)) > 0.5 else half.y
				VfxManager.spawn(&"dust_surge", ground + Vector3(d.x, 0.0, d.z).normalized() * (reach + 2.0), Vector3(d.x, 0.0, d.z).normalized(), plume_scale)


func _dust_column(k: float) -> void:
	if city and city.shockwaves:
		city.shockwaves.spawn_dust_column(_collapse_origin, k)
	else:
		VfxManager.spawn(&"dust_column", _collapse_origin, Vector3.UP, k)


func _step_timeline(delta: float) -> void:
	if not _timeline_active:
		return
	_timeline_t += delta
	if collapse_stage == &"crack" and _timeline_t >= _stage_time * 0.08:
		_enter_collapse_stage(&"groan")
	if collapse_stage == &"groan" and _timeline_t >= _stage_time * 0.2:
		_enter_collapse_stage(&"shed")
	if collapse_stage == &"shed" and _timeline_t >= _stage_time * 0.35:
		_enter_collapse_stage(&"fall")


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"building.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	_step_timeline(delta)
	_fuse -= delta
	if _fuse <= 0.0:
		_burst()
	if not _cascade.is_empty():
		_step_cascade(delta)
	if _restress > 0.0:
		_restress -= delta
		if _restress <= 0.0:
			_restress = 0.0
			city.queue_integrity(self)
	if not _queue.is_empty() and WorkScheduler.allow(&"detach"):
		var t0: int = Time.get_ticks_usec()
		var next: Array = _queue.pop_front()
		_detach(next[0] as FallingPart, next[1] as PackedInt32Array)
		WorkScheduler.charge(&"detach", Time.get_ticks_usec() - t0)
	for f: FallingPart in falling.duplicate():
		f.step(delta)
		if f.gone():
			falling.erase(f)
			f.queue_free()
	while not _bites.is_empty() and WorkScheduler.allow(&"wreck"):
		var t1: int = Time.get_ticks_usec()
		var b: Array = _bites.pop_back()
		_bite(b[0] as int, b[1] as Vector3, b[2] as float, b[3] as Vector3)
		WorkScheduler.charge(&"wreck", Time.get_ticks_usec() - t1)
	if _collision_dirty:
		_collision_wait -= 1
		if _collision_wait <= 0 and WorkScheduler.allow(&"colliders"):
			_rebuild_collision()
	if _queue.is_empty() and falling.is_empty():
		_settle()
		if not _collision_dirty and _cascade.is_empty() and _restress <= 0.0 and _bites.is_empty() and _fuse == INF:
			set_physics_process(false)


## Moves a band's instances into what falls and hides them here.
func _detach(body: FallingPart, cells: PackedInt32Array) -> void:
	var b := FallingPart.Band.new()
	b.node = Node3D.new()
	body.add_child(b.node)
	b.node.position = -body.middle
	var lists: Array = []
	for p: int in PART_COUNT:
		lists.append([])
	var shed: bool = facade != null and facade.cascade
	if _gone.is_empty():
		_gone.resize(grid.size() * 2)
	for i: int in cells:
		var held: Array = []
		_seal(i)
		if wreck != null:
			wreck.fell(i + 2 * grid.size(), _loose(i), 0.0)
		for slot: int in [i, i + grid.size()]:
			var p: int = _part[i] if slot == i else _roof_on(i).x
			var k: int = _main[i] if slot == i else _roof[i]
			if wreck != null and wreck.stands(slot):  # what was broken before comes down by itself
				wreck.fell(slot, _loose(i), 0.0)
			elif k >= 0 and _mmi[p] != null and not _is_gone(slot):
				var xf: Transform3D = _part_transform(i, p) if slot == i else _roof_transform(i, _roof_on(i))
				held.append([p, (lists[p] as Array).size(), xf, fposmod(_mmi[p].multimesh.get_instance_custom_data(k).r, 1.0), _outward(i).x >= 0 or slot != i])
				(lists[p] as Array).append(k)
				_gone[slot] = 1
		var at: Vector3 = grid.center(i)
		b.box = AABB(at, Vector3.ZERO) if b.at.is_empty() else b.box.expand(at)
		b.at.append(at)
		b.held.append(held)
		b.early.append(pow(_rng.randf(), 2.5) * FallingPart.EARLY)
		b.left += int(not held.is_empty())
		var prop: Node3D = _props.get(i) as Node3D
		if prop and held.is_empty():
			_drop_prop(i)
		elif prop:
			_props.erase(i)
			prop.reparent(b.node)
			b.prop = prop
			b.prop_on = b.at.size() - 1
	b.box = AABB(b.box.position - grid.cell * 0.5, b.box.size + grid.cell)
	for p: int in PART_COUNT:
		var ids: Array = lists[p]
		if ids.is_empty():
			continue
		var src: MultiMesh = _mmi[p].multimesh
		var mm := _new_multimesh(src.mesh, ids.size())
		b.meshes[p] = mm
		var all: PackedFloat32Array = src.buffer
		var own := PackedFloat32Array()
		for i: int in ids:
			var row: PackedFloat32Array = all.slice(i * 20, i * 20 + 20)
			if shed and row[16] < 1.0 and _rng.randf() < 0.5:  # its panes cannot follow
				row[16] += 1.0
			own.append_array(row)
			src.set_instance_transform(i, HIDDEN)
		MotionBlur.lay(mm, own)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		_style(mmi, p)
		mmi.set_instance_shader_parameter(&"fell_at", GameState.shader_time)
		b.node.add_child(mmi)
	for k: int in cells.size():  # torn off what stays: never along a straight cut
		var by: int = _beside_standing(cells[k])
		if by >= 0 and _rng.randf() < 0.5:
			_bites.append([by, (grid.center(by) + grid.center(cells[k])) * 0.5, grid.cell.y, Vector3.ZERO, _rng.randf_range(0.1, 0.45)])
		if not b.held[k].is_empty() and by >= 0 and _rng.randf() < 0.55:
			body._shatter(b, k, body.transform * b.node.transform)
	for k: int in cells.size():  # nor does one room alone hang on
		if not b.held[k].is_empty() and body._cell_near(b, k) < 0:
			body._shatter(b, k, body.transform * b.node.transform)
	_let_go(cells)
	body.waiting -= 1
	if b.left > 0:
		body.bands.append(b)
	else:
		b.node.queue_free()


## A cell that stands next to cell `i` on its floor, or -1.
func _beside_standing(i: int) -> int:
	var c: Vector3i = grid.coords(i)
	for d: Vector2i in BuildingGrid.DIRS:
		if grid.inside(c.x + d.x, c.y, c.z + d.y) and grid.is_alive(grid.idx(c.x + d.x, c.y, c.z + d.y)):
			return grid.idx(c.x + d.x, c.y, c.z + d.y)
	return -1


## Part of what falls hits the ground (`at`, building space, `half` its size
## across, m/s): dust, debris chunks, ImpactDirector event, shockwave pulse,
## debris shower near mech, and rubble.
func _land(place: Vector3, half: Vector2, cells: int, speed: float) -> void:
	var at: Vector3 = to_global(place)
	var size: float = maxf(half.x, half.y)
	var drop_h: float = maxf(speed * speed / (2.0 * Wreckage.PULL), 4.0)
	var sec_mass: float = float(cells) * grid.cell.x * grid.cell.y * grid.cell.z
	VfxManager.spawn(&"dust_cloud", at, Vector3.UP, clampf(size / 12.0, 0.8, 3.0))
	if _timeline_t >= _next_wave:  # what it presses out along the ground, by its weight and speed
		_next_wave = _timeline_t + 0.8
		VfxManager.spawn(&"dust_wave", Vector3(at.x, global_position.y + 2.0, at.z), Vector3.UP, clampf(sqrt(float(cells) * speed) / 20.0, 0.5, 2.6))
	VfxManager.spawn(&"debris_dust", at + Vector3(half.x, 0.0, 0.0), Vector3.UP, 1.5)
	VfxManager.spawn(&"debris_dust", at - Vector3(half.x, 0.0, 0.0), Vector3.UP, 1.5)
	city.fog_burst(at, size)
	if city.scatter:
		city.scatter.crush(at, size + 4.0)
		if city.ambient:
			city.ambient.crush(at, size + 4.0, -1.0)
	VfxManager.ground_stain(&"settled_dust", Vector3(at.x, 0.0, at.z), maxf(half.x, half.y) * 2.0 + 8.0)  # its dust settles for good
	# The section breaks along a pre-baked fracture pattern scaled to its
	# footprint (spec v2 13.2).
	var f: FracturePatterns = layout.fracture
	var pat: int = _rng.randi() % f.patterns.size()
	var box := Vector3(half.x * 2.0, 6.0, half.y * 2.0)
	var shards: int = city.debris.reserve(archetype.hero_shards) if archetype.hero_shards > 0 and HeroShatter.busy == null else 0
	if shards < HeroShatter.MIN_SHARDS:
		city.debris.reserved -= shards
	else:
		# Spec 6.3 hero set piece: cut at runtime instead of the baked patterns.
		var hs := HeroShatter.new()
		hs.name = "HeroShatter"
		city.add_child(hs)
		var h: float = clampf(float(cells) / maxf(float(grid.nx * grid.nz), 1.0), 1.0, float(layout.section_floors)) * grid.cell.y
		hs.start(city.debris, Transform3D(global_basis, at + Vector3(0.0, h * 0.5, 0.0)), Vector3(half.x * 2.0, h, half.y * 2.0), shards,
			Vector3.UP * 2.0, layout.hero_spread, _rubble_material(), _rng)
		box = Vector3.ZERO  # no baked chunks
	for k: int in (0 if box == Vector3.ZERO else mini(mini(layout.debris_per_section, floori(float(cells) / 6.0) + 1), f.shard_count(pat))):
		var p: Vector3 = at + global_basis * ((f.center(pat, k) + Vector3(0.0, 0.5, 0.0)) * box)
		var out: Vector3 = (p - at).normalized() * _rng.randf_range(3.0, 10.0)
		var chunk: Vector3 = _sized((f.half_size(pat, k) * 2.0 * box).clamp(Vector3(1.0, 0.8, 1.0), Vector3(2.4, 1.6, 2.4)))
		city.debris.spawn(p, chunk, out + Vector3.UP * _rng.randf_range(2.0, 6.0), _debris_color(), null, _lump())
	# Feed ImpactDirector with physical energy derived from mass and drop height (spec v2.1 4.5).
	var impact_energy: float = clampf(sec_mass * drop_h * 0.04, 450.0, 4500.0)
	var prof_id: StringName = &"collapse_large" if (cells >= 16 or impact_energy >= 1400.0) else &"collapse_small"
	if ImpactDirector:
		ImpactDirector.trigger(&"collapse", prof_id, at, Vector3.DOWN, impact_energy, &"building", self)
	AudioManager.play_world_delayed(structure.land_sound, at, float(cells))
	# Debris shower near player mech: hull ping + tremor + local dust (spec v2.1 4.5).
	var mech: Node3D = GameState.mech
	if mech != null and is_instance_valid(mech) and mech.global_position.distance_to(at) < size + 50.0:
		AudioManager.play(&"debris_ping")
		Events.camera_trauma.emit(0.14, at)
		VfxManager.spawn(&"debris_dust", mech.global_position + Vector3(0.0, 2.0, 0.0), Vector3.UP, 0.8)
	if not _dust_pulsed:
		_enter_collapse_stage(&"dust_pulse")
	if city.occupants and not archetype.rooms.is_empty():
		city.occupants.bury(at, half, cells)
	var info := DamageInfo.make(float(cells) * layout.collapse_damage_per_cell, DamageInfo.Type.EXPLOSIVE, at, Vector3.DOWN, self)
	info.poise = float(cells) * layout.collapse_poise_per_cell
	var mask: int = Layers.MONSTER_HITBOX
	# A tower comes down in a dozen sections: the mech is in one shower with their chunks.
	if mech != null and is_instance_valid(mech) and mech.global_position.distance_to(at) < size + 12.0 and city.debris.may_hurt(mech):
		mask |= Layers.MECH_HITBOX
	Combat.explode(get_world_3d().direct_space_state, at + Vector3(0.0, 6.0, 0.0), size + 6.0, info, mask, false)
	if structure != null and structure.racks and grid.ny <= LOW:
		return  # boards and sheets make no heap
	if absf(place.x) > footprint_size().x * 0.5 + half.x or absf(place.z) > footprint_size().y * 0.5 + half.y:  # it lies along the street
		var over := Rect2(place.x - half.x, place.z - half.y, half.x * 2.0, half.y * 2.0)
		_lane_volume += sec_mass * layout.rubble_fill
		_lane = _sloped(over if _lane.size == Vector2.ZERO else _lane.merge(over), _lane_volume)
		_rebuild_rubble(1.0)
		return
	_rubble_volume += sec_mass * layout.rubble_fill
	var area: float = footprint_size().x * footprint_size().y
	var cap: float = minf(footprint_size().x, footprint_size().y) * layout.rubble_max_ratio
	rubble_height = minf(_rubble_volume / maxf(area, 1.0), cap)
	_rebuild_rubble(1.0)


## Once nothing is falling: enter settle stage, mark destroyed at
## destroyed_ratio, free visuals when nothing is left. (Aftershocks come
## from the collapse profile through the ImpactDirector.)
func _settle() -> void:
	if _timeline_active:
		if not _dust_pulsed:
			_enter_collapse_stage(&"dust_pulse")
		_enter_collapse_stage(&"settle")
		if grid.ny > LOW:  # it hides nothing any more
			_collapse_origin.y = global_position.y
			_dust_column(clampf(sqrt(_collapse_mass) / 30.0, 0.6, 1.8))
		_timeline_active = false
		_collapse_mass = 0.0
	if not destroyed and float(grid.alive_count) <= float(_initial) * layout.destroyed_ratio:
		destroyed = true
		Events.building_destroyed.emit(self)
	if grid.alive_count == 0 and _bites.is_empty() and _mmi.any(func(m: MultiMeshInstance3D) -> bool: return m != null):
		for mmi: MultiMeshInstance3D in _mmi:
			if mmi:
				mmi.queue_free()
		_mmi.fill(null)


# --- collision and rubble ---------------------------------------------------------

func _rebuild_collision() -> void:
	var start: int = Time.get_ticks_usec()
	_collision_dirty = false
	_collision_wait = layout.collision_interval
	var list: Array[AABB] = _boxes if not _boxes.is_empty() else grid.boxes()
	_boxes = []
	# In its space a body builds its whole shape anew with every box added, moved
	# or removed (Jolt): out of it for that, once at the end.
	var space: RID = PhysicsServer3D.body_get_space(get_rid())
	PhysicsServer3D.body_set_space(get_rid(), RID())
	# Only the boxes that changed: damage usually splits a few of them.
	var keep: Dictionary = {}
	for box: AABB in list:
		keep[box] = true
	for box: AABB in _owners.keys():
		if not keep.has(box):
			remove_shape_owner(int(_owners[box]))
			_owners.erase(box)
	for box: AABB in list:
		if _owners.has(box):
			continue
		var shape := BoxShape3D.new()
		shape.size = box.size
		var owner_id: int = create_shape_owner(self)
		shape_owner_add_shape(owner_id, shape)
		shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, box.get_center()))
		_owners[box] = owner_id
	PhysicsServer3D.body_set_space(get_rid(), space)
	var frame: int = Engine.get_physics_frames()
	if frame != _rebuild_frame:
		_rebuild_frame = frame
		rebuild_usec = 0
	rebuild_usec += Time.get_ticks_usec() - start
	rebuild_usec_peak = maxi(rebuild_usec_peak, rebuild_usec)
	WorkScheduler.charge(&"colliders", Time.get_ticks_usec() - start)
	if city and city.debris:
		city.debris.undermine(global_position, footprint_size().length() * 0.5 + 2.0)


## The rubble pile: a frustum over the footprint whose sides stay walkable
## (rubble_max_ratio caps the height). Layer BUILDINGS: the mech walks over
## it (slowed, meta rubble) and the monster wades through.
## It is seen to grow over `takes` seconds.
func _rebuild_rubble(takes: float = 0.0) -> void:
	if rubble_height <= 0.5 and _lane.size == Vector2.ZERO:
		return
	if _rubble == null:
		_rubble = StaticBody3D.new()
		_rubble.name = "Rubble"
		_rubble.collision_layer = Layers.BUILDINGS
		_rubble.collision_mask = 0
		_rubble.set_meta(&"rubble", true)
		add_child(_rubble)
		for _k: int in 2:  # its own heap, then what lies beside it
			_rubble.add_child(CollisionShape3D.new())
			MeshUtil.add(BiomeWorld.piece("heap"), _rubble_material(), _rubble)
	var f: Vector2 = footprint_size() * 0.5
	if rubble_height > 0.5:
		_pile_up(0, Rect2(-f, f * 2.0).grow(RUBBLE_MARGIN), rubble_height)
	if _lane.size != Vector2.ZERO:
		_pile_up(2, _lane, _lane_height(_lane))
	if takes <= 0.0:
		_show_heap(1.0, rubble_height, _lane, rubble_height, _lane)
		return
	if _heap_grows:
		_heap_grows.kill()
	_heap_grows = create_tween()
	_heap_grows.tween_method(_show_heap.bind(_heap_seen, _lane_seen, rubble_height, _lane), 0.0, 1.0, takes)


## The body of a heap over `on`.
func _pile_up(child: int, on: Rect2, high: float) -> void:
	var shape := ConvexPolygonShape3D.new()
	shape.points = frustum_points(on.size * 0.5, (on.size * 0.5 - Vector2.ONE * RUBBLE_MARGIN) * 0.5, high)
	var c := _rubble.get_child(child) as CollisionShape3D
	c.shape = shape
	c.position = Vector3(on.get_center().x, 0.0, on.get_center().y)


## The ground `volume` (m3) of rubble covers along the street: as long as
## `over`, as wide as it takes at the slope it comes to rest at.
static func _sloped(over: Rect2, volume: float) -> Rect2:
	var long: int = over.size.max_axis_index()
	var wide: float = maxf(sqrt(volume / over.size[long] / (LANE_SLOPE * 0.375)), RUBBLE_MARGIN * 2.0 + 1.0)
	var side := Vector2(wide, wide)
	side[long] = maxf(over.size[long] + RUBBLE_MARGIN, wide)
	return Rect2(over.get_center() - side * 0.5, side)


static func _lane_height(on: Rect2) -> float:
	return minf(on.size.x, on.size.y) * 0.5 * LANE_SLOPE


## `t` of the way from the heaps as they were to what they are now.
func _show_heap(t: float, was: float, lane_was: Rect2, high: float, lane: Rect2) -> void:
	_heap_seen = lerpf(was, high, t)
	if lane_was.size == Vector2.ZERO:
		lane_was = Rect2(lane.get_center(), Vector2.ZERO)
	_lane_seen = Rect2(lane_was.position.lerp(lane.position, t), lane_was.size.lerp(lane.size, t))
	(_rubble.get_child(1) as MeshInstance3D).scale = Vector3((footprint_size().x * 0.5 + RUBBLE_MARGIN) * 2.0, maxf(_heap_seen, 0.01), (footprint_size().y * 0.5 + RUBBLE_MARGIN) * 2.0)
	var mid: Vector2 = _lane_seen.get_center()
	var beside := _rubble.get_child(3) as MeshInstance3D
	beside.position = Vector3(mid.x, 0.0, mid.y)
	beside.scale = Vector3(maxf(_lane_seen.size.x, 0.01), maxf(_lane_height(_lane_seen), 0.01), maxf(_lane_seen.size.y, 0.01))
	_wreckage().set_look(&"heap", _heap())
	_wreckage().set_look(&"lane", Vector4(mid.x, mid.y, _lane_seen.size.x * 0.5, _lane_seen.size.y * 0.5))


## Corners of a frustum: base half-extents, top half-extents, height.
static func frustum_points(base: Vector2, top: Vector2, h: float) -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(-base.x, 0.0, -base.y), Vector3(base.x, 0.0, -base.y), Vector3(base.x, 0.0, base.y), Vector3(-base.x, 0.0, base.y),
		Vector3(-top.x, h, -top.y), Vector3(top.x, h, -top.y), Vector3(top.x, h, top.y), Vector3(-top.x, h, top.y)])


# --- visuals --------------------------------------------------------------------

## Per-cell part indices and one instance buffer per part (12 transform
## floats, colour, custom data: a single write instead of a server call per
## setter).
func _visual_data() -> void:
	var n: int = grid.size()
	_part.resize(n)
	_main.resize(n)
	_main.fill(-1)
	_stage.resize(n)
	_stage.fill(0)
	_roof.resize(n)
	_roof.fill(-1)
	var xf: Array = []
	var sky: Array = []  # per instance: 1 for what the snow falls on
	for p: int in PART_COUNT:
		xf.append([])
		sky.append([])
	for i: int in n:
		if not grid.is_alive(i):
			continue
		var own: float = _own(i)
		var p: int = _part_for(i)
		_part[i] = p
		_main[i] = (xf[p] as Array).size()
		(xf[p] as Array).append(_part_transform(i, p))
		(sky[p] as Array).append(Vector2(own, _behind(i, 8 if _open.has(i) else 0) if p in LIT and not archetype.rooms.is_empty() else 0.0))
		if _needs_roof(i):
			var on: Vector2i = _roof_on(i)
			_roof[i] = (xf[on.x] as Array).size()
			(xf[on.x] as Array).append(_roof_transform(i, on))
			(sky[on.x] as Array).append(Vector2(own, 1.0))
	var solid: bool = archetype.kit == "dam"  # its stains run over the whole face
	_bufs.resize(PART_COUNT)
	for p: int in PART_COUNT:
		var list: Array = xf[p]
		var col: Color = base_color
		var buf := PackedFloat32Array()
		buf.resize(list.size() * 20)
		for k: int in list.size():
			var t: Transform3D = list[k]
			var o: int = k * 20
			buf[o] = t.basis.x.x
			buf[o + 1] = t.basis.y.x
			buf[o + 2] = t.basis.z.x
			buf[o + 3] = t.origin.x
			buf[o + 4] = t.basis.x.y
			buf[o + 5] = t.basis.y.y
			buf[o + 6] = t.basis.z.y
			buf[o + 7] = t.origin.y
			buf[o + 8] = t.basis.x.z
			buf[o + 9] = t.basis.y.z
			buf[o + 10] = t.basis.z.z
			buf[o + 11] = t.origin.z
			buf[o + 12] = col.r
			buf[o + 13] = col.g
			buf[o + 14] = col.b
			buf[o + 15] = col.a
			buf[o + 16] = (sky[p][k] as Vector2).x
			buf[o + 17] = t.origin.x if solid else worn.x
			buf[o + 18] = t.origin.y if solid else worn.y
			buf[o + 19] = (sky[p][k] as Vector2).y
		_bufs[p] = buf


## What is behind cell i's window, as shaders/room.gdshaderinc reads it: which
## of BuildingArchetype.ROOMS in which look, and who is in it (sits, stands or
## walks; + 4: one who will come to the window when it is hit).
func room_of(i: int) -> int:
	var h: int = hash(Vector3i(_rng.seed, i, 3)) & 0x7fffffff
	var c: Vector3i = grid.coords(i)
	var list: PackedStringArray = archetype.rooms if c.y != archetype.door_floor else archetype.ground_rooms
	var room: int = BuildingArchetype.ROOMS.find(list[h % list.size()])
	if grid.ny > LOW:
		if c.y == grid.ny - 1:
			room = 7
		elif hash(Vector3i(_rng.seed, c.x, c.z)) % 17 == 0:
			room = 8
	var who: int = 0
	if (h >> 8) % 100 < (60 if room < 6 else 30):
		who = 1 + (h >> 16) % 3 if room < 3 else 2 + (h >> 16) % 2
		who += 4 * int((h >> 20) % 5 < 4)
	return room * BuildingArchetype.LOOKS + (h >> 12) % BuildingArchetype.LOOKS + 128 * who


## Who is in cell `i` (room.gdshaderinc): 0 nobody, from 4 on somebody who comes to the window.
func who_in(i: int) -> int:
	var since: float = GameState.shader_time - alarmed_at
	if _left.has(i) or archetype.rooms.is_empty() or since > EMPTY:
		return 0
	var who: int = room_of(i) >> 7
	return 0 if who < 4 and since > 14.0 else who  # out of the door (room.gdshaderinc)


## Cell `i`'s number of its own, 0 to 1, whatever else is gone (a record's).
## What the shaders read its lamp from (lamp_of) goes by storey where people
## work: one in eight is lit throughout, one in six here and there, the rest are
## all but dark. At home everyone has his own evening.
func _own(i: int) -> float:
	var own: int = hash(Vector2i(_rng.seed, i))
	var lamp: float = float(own % 4096) / 4096.0
	if BuildingArchetype.SHEETS.has(archetype.kit) or archetype.kit == "factory":
		var busy: int = hash(Vector3i(_rng.seed, grid.coords(i).y, 11)) % 24
		lamp = lerpf(0.6, 1.0, lamp) if busy < 3 else (lamp if busy < 7 else lamp * 0.68)
	return (float((own >> 12) % 97) + lamp) / 97.0


## Its lamp's, by which it is lit or not and how: behind the pane (room.gdshaderinc: lamp_of) as in the room laid open.
func _lamp(i: int) -> float:
	return clampf(fposmod(_own(i) * 97.0, 1.0), 0.01, 0.99)


## What whoever is in cell `i` looks like: a row of AmbientLife.styles.
func wears(i: int) -> int:
	return hash(Vector3i(_rng.seed, i, 5)) & 255


## Whoever is in cell `i` is there no more, but on his way out or dead. Who it was.
func vacate(i: int) -> int:
	var was: int = who_in(i)
	if was > 0:
		_left[i] = true
		open_window(i, 8 if _open.has(i) else 0)
	return was


## Pushes the window of cell `i` aside, `eighths` of the way.
func open_window(i: int, eighths: int) -> void:
	if eighths > 0:
		_open[i] = true
	if _main[i] < 0 or _part[i] not in LIT or _mmi[_part[i]] == null:
		return
	var mm: MultiMesh = _mmi[_part[i]].multimesh
	var c: Color = mm.get_instance_custom_data(_main[i])
	c.a = _behind(i, eighths)
	mm.set_instance_custom_data(_main[i], c)


## What room.gdshaderinc is told of cell `i`'s room, people and window.
func _behind(i: int, eighths: int) -> float:
	return -1.0 - ((room_of(i) & 127) + 128 * who_in(i) + 1024 * eighths + 16384 * wears(i))


## It is hit, or about to be: its people know from now on.
func alarm() -> void:
	if alarmed_at < 1.0e9 or city.occupants == null:
		return
	alarmed_at = GameState.shader_time
	for p: int in LIT:
		if _mmi.size() > p and _mmi[p]:
			_style(_mmi[p], p)
	city.occupants.warn(self)


func _build_visuals() -> void:
	_mmi.resize(PART_COUNT)
	_mmi.fill(null)
	for p: int in PART_COUNT:
		var buf: PackedFloat32Array = _bufs[p]
		if buf.is_empty():
			continue
		var mm := _new_multimesh(_mesh(p, grid.cell, archetype.kit, archetype.windows_per_cell > 0), floori(buf.size() / 20.0))
		MotionBlur.lay(mm, buf)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = Part.keys()[p] as String
		mmi.multimesh = mm
		_style(mmi, p)
		add_child(mmi)
		_mmi[p] = mmi
	_bufs.clear()


func _new_multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


func _style(mmi: MultiMeshInstance3D, p: int) -> void:
	if mirrored:
		mmi.layers |= Layers.RENDER_MIRROR
	if p not in LIT:
		return
	mmi.set_instance_shader_parameter(&"glass_color", archetype.glass_color)
	mmi.set_instance_shader_parameter(&"lit_chance", archetype.lit_chance if lights else 0.0)
	mmi.set_instance_shader_parameter(&"rooms", Vector2(grid.cell.y / KIT_CELL.y, alarmed_at))


## Window lights on or off (blackouts).
func set_lights(on: bool) -> void:
	lights = on
	for p: int in LIT:
		if _mmi.size() > p and _mmi[p]:
			_style(_mmi[p], p)
	if wreck != null:
		wreck.set_look(&"lit_chance", archetype.lit_chance if on else 0.0)


## Piers stand at the corners only: a column in the middle of a wall is
## behind the windows.
func _part_for(i: int) -> int:
	if archetype.kind == BuildingArchetype.Kind.ELEVATED:
		return Part.BLOCK if grid.coords(i).y == grid.ny - 1 else Part.PILLAR
	var out: Vector2i = _outward(i)
	if out.x < 0:
		return Part.PILLAR_FLOOR if grid.type[i] == BuildingGrid.Cell.COLUMN else Part.PLATE
	if out.y > 1:
		return Part.BLOCK
	var c: Vector3i = grid.coords(i)
	var gates: bool = archetype.door_floor < 0
	if c.y != (grid.ny - 1 if gates else archetype.door_floor) or not (gates or archetype.windows_per_cell > 0):
		return Part.PANEL
	return Part.DOOR if not archetype.door_middle or (c.x == floori(grid.nx * 0.5) and out.x in [0, 2]) else Part.PANEL


## The first side facing out (an index into BuildingGrid.DIRS, or -1) and how
## many do.
func _outward(i: int) -> Vector2i:
	var c: Vector3i = grid.coords(i)
	var out := Vector2i(-1, 0)
	for k: int in BuildingGrid.DIRS.size():
		var d: Vector2i = BuildingGrid.DIRS[k]
		if grid.type_at(c.x + d.x, c.y, c.z + d.y) == BuildingGrid.Cell.EMPTY:
			out = Vector2i(k if out.x < 0 else out.x, out.y + 1)
	return out


func _needs_roof(i: int) -> bool:
	if archetype.kind != BuildingArchetype.Kind.TOWER:
		return false
	var c: Vector3i = grid.coords(i)
	return grid.type_at(c.x, c.y + 1, c.z) == BuildingGrid.Cell.EMPTY


## A corner's windows are in its -Z and +X walls: it is turned until they face out.
func _part_transform(i: int, p: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, TURNS[_side(i, p)]), grid.center(i))


## Which way (of BuildingGrid.DIRS) cell i's part p faces.
func _side(i: int, p: int) -> int:
	var c: Vector3i = grid.coords(i)
	if archetype.kind == BuildingArchetype.Kind.ELEVATED:
		return 0 if c.z * 2 < grid.nz else 2  # the barrier outside
	if p not in LIT:
		return 0
	var side: int = maxi(_outward(i).x, 0)
	return 3 if p == Part.BLOCK and side == 0 and grid.type_at(c.x + 1, c.y, c.z) != BuildingGrid.Cell.EMPTY else side


## What covers cell i, a roof or its part of one: which Part, and the side
## (of BuildingGrid.DIRS) its low end faces.
## ponytail: at most four cells across, and no collider (feet go through a pitched roof).
func _roof_on(i: int) -> Vector2i:
	if archetype.roof != BuildingArchetype.Roof.PITCHED:
		return Vector2i(Part.PLATE, _side(i, Part.BLOCK) if archetype.kit == "tank" else 0)  # a quarter of a round one
	var c: Vector3i = grid.coords(i)
	var along_x: bool = grid.nx >= grid.nz
	var across: int = grid.nz if along_x else grid.nx
	var at: int = c.z if along_x else c.x
	var part: int = Part.EAVE if at == 0 or at == across - 1 else (Part.RIDGE if across == 3 else Part.SLOPE)
	var low: bool = at * 2 < across
	return Vector2i(part, (0 if low else 2) if along_x else (3 if low else 1))


func _roof_transform(i: int, on: Vector2i) -> Transform3D:
	var t := Transform3D(Basis(Vector3.UP, TURNS[on.y]), grid.center(i))
	if on.x == Part.PLATE:
		t.origin.y += grid.cell.y - PLATE_T
		return t
	t.origin.y += grid.cell.y * (1.0 if on.x == Part.EAVE else 2.0)
	# The last cells reach out over the gables.
	var ridge: Vector3 = Vector3.RIGHT if grid.nx >= grid.nz else Vector3.BACK
	var end: float = signf(t.origin.dot(ridge)) if absf(t.origin.dot(ridge)) > (maxf(footprint_size().x, footprint_size().y) - grid.cell.x) * 0.5 - 0.1 else 0.0
	if end != 0.0:
		t.basis.x *= VERGE
		t.origin += ridge * end * grid.cell.x * (VERGE - 1.0) * 0.5
	return t


## Instance colour: the building's tint of its kit (all parts).
func _cell_color(_i: int) -> Color:
	return base_color


## What breaks off it: concrete in one of three tones, with a tinge of its walls.
func _debris_color() -> Color:
	var own: Color = BuildingArchetype.KIT_ALBEDO.get(archetype.kit, Color.WHITE)
	var grey: float = own.get_luminance()
	var wall := Color(base_color * Color(grey, grey, grey).lerp(own, base_color.a), 1.0)
	return CONCRETE.lerp(wall, 0.3).darkened(0.14 * float(_rng.randi() % 3))


## What a loose lump of it is: timber, or bent steel between the concrete of the floors.
func _lump() -> int:
	match structure.id:
		&"wood_frame":
			return DebrisPool.Of.TIMBER
		&"steel_frame":
			return DebrisPool.Of.STEEL if facade == structure or _rng.randf() < 0.45 else DebrisPool.Of.CONCRETE
	return DebrisPool.Of.CONCRETE


## The whole piece of a slot (see _stand) is no longer drawn.
func _hide_slot(slot: int) -> void:
	var i: int = slot % grid.size()
	var p: int = _part[i] if slot < grid.size() else _roof_on(i).x
	var k: int = _main[i] if slot < grid.size() else _roof[i]
	if _gone.is_empty():
		_gone.resize(grid.size() * 2)
	_gone[slot] = 1
	if k >= 0 and _mmi[p]:
		_mmi[p].multimesh.set_instance_transform(k, HIDDEN)


func _is_gone(slot: int) -> bool:
	return not _gone.is_empty() and _gone[slot] == 1


# --- roof props -------------------------------------------------------------------

## The city's dressing on top of lost top-floor cells comes down with them.
func _drop_roof_dressing(cells: PackedInt32Array) -> void:
	if city == null or city.scatter == null:
		return
	for i: int in cells:
		if grid.coords(i).y == grid.ny - 1:
			var c: Vector3 = to_global(grid.center(i))
			city.scatter.drop(AABB(c - grid.cell * 0.5, grid.cell))

const ANY := -2

## `on`: the cell a record's stands on (-1: it is gone).
func _build_props(on: int) -> void:
	if on == -1 or archetype.kind != BuildingArchetype.Kind.TOWER or archetype.roof == BuildingArchetype.Roof.FLAT:
		return
	var tops := PackedInt32Array()
	for i: int in grid.size():
		if grid.is_alive(i) and _roof[i] >= 0 and grid.coords(i).y == grid.ny - 1 and grid.type[i] != BuildingGrid.Cell.WALL and _roof_on(i).x != Part.EAVE:
			tops.append(i)
	if tops.is_empty():
		return
	var tall: int = 0
	if archetype.roof == BuildingArchetype.Roof.ANTENNA:
		tall = roundi(_rng.randf_range(14.0, 24.0))
	var cell_i: int = on if on >= 0 else tops[_rng.randi() % tops.size()]
	var prop: Node3D = _roof_prop(archetype.roof, tall).instantiate() as Node3D
	prop.name = "RoofProp"
	add_child(prop)
	prop.position = grid.center(cell_i) + Vector3(0.0, grid.cell.y * (2.0 if archetype.roof == BuildingArchetype.Roof.PITCHED else 0.5), 0.0)
	_props[cell_i] = prop


## One batched roof prop per kind (and antenna height), made once and
## instanced (meshes and materials shared): building it per building cost a
## millisecond or more on the streamer's main thread.
static func prewarm() -> void:
	_facade()
	_rubble_material()
	for kit: String in BuildingArchetype.KIT_ALBEDO:
		load(KIT_PATH % kit)
		kit_shader(kit)
		FractureSet.prewarm(kit)
	# Every archetype's pieces at the grid's size (merging a piece and its LODs
	# takes a millisecond or two: too long for the streamer's main-thread steps).
	var size: float = (load("res://data/city/city_layout.tres") as CityLayout).cell_size
	for f: String in DirAccess.get_files_at("res://data/city"):
		if f.begins_with("building_archetype_") and f.ends_with(".tres"):
			var arch := load("res://data/city/" + f) as BuildingArchetype
			var kinds: Array = range(PART_COUNT if arch.roof == BuildingArchetype.Roof.PITCHED else Part.EAVE)
			if arch.kind == BuildingArchetype.Kind.ELEVATED:
				kinds = [Part.BLOCK, Part.PILLAR]
			elif arch.footprint_max <= 2:
				kinds = [Part.BLOCK, Part.PLATE]
			for p: int in kinds:
				_mesh(p, Vector3(size, arch.floor_height, size), arch.kit, arch.windows_per_cell > 0)
	for kind: int in Prop.PROP_SLOTS:  # and the street props' (PropField builds tiles on the main thread)
		for model: int in (Prop.CAR_VARIANTS if kind == PropStats.Kind.CAR else 1):
			Prop._mesh(kind, model)
	_roof_prop(BuildingArchetype.Roof.WATER_TOWER, 0)
	_roof_prop(BuildingArchetype.Roof.PITCHED, 0)
	for h: int in range(14, 25):
		_roof_prop(BuildingArchetype.Roof.ANTENNA, h)


## Roof dressing from the derived roof pieces (tools/derive_city_kit.py):
## the wooden tank on its poles, or a utility pole mast scaled to `tall`,
## each with two air conditioners; a house's chimney.
static func _roof_prop(roof: int, tall: int) -> PackedScene:
	var key := Vector2i(roof, tall)
	if _roof_props.has(key):
		return _roof_props[key] as PackedScene
	var prop := Node3D.new()
	if roof == BuildingArchetype.Roof.PITCHED:
		_roof_piece(prop, _dressed(KIT_PATH % "house", "chimney", Transform3D.IDENTITY), Vector3.ZERO, 1.0)
	else:
		var tank: bool = roof == BuildingArchetype.Roof.WATER_TOWER
		_roof_piece(prop, MeshUtil.from_scene(ROOF_PATH % ("roof_tank" if tank else "roof_mast")), Vector3.ZERO, 1.0 if tank else float(tall) / 6.16)
		var ac: Mesh = MeshUtil.from_scene(ROOF_PATH % "roof_ac")
		_roof_piece(prop, ac, Vector3(3.6, 0.0, 1.5), 2.6)
		_roof_piece(prop, ac, Vector3(-3.2, 0.0, -2.0), 2.6)
	var scene := PackedScene.new()
	scene.pack(prop)
	prop.free()
	_roof_props[key] = scene
	return scene


static func _roof_piece(prop: Node3D, mesh: Mesh, at: Vector3, s: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.scale = Vector3.ONE * s
	prop.add_child(mi)
	mi.owner = prop


## The roof prop over cell i falls when the cell is shot out.
func _drop_prop(i: int) -> void:
	var prop: Node3D = _props.get(i) as Node3D
	if prop == null:
		return
	_props.erase(i)
	break_prop(prop, Vector3.ZERO)


func break_prop(prop: Node3D, vel: Vector3) -> void:
	prop.queue_free()
	if archetype.roof == BuildingArchetype.Roof.PITCHED:
		_wreckage().burst("chimney", Transform3D(Basis.IDENTITY, to_local(prop.global_position)), 0.5, global_basis * vel, 0.0)
		return
	var tank: bool = archetype.roof == BuildingArchetype.Roof.WATER_TOWER
	var long: float = 1.6 if tank else 6.16 * (prop.get_child(0) as Node3D).scale.y / 5.0
	for k: int in (8 if tank else 5):  # a barrel's staves all round, a mast in lengths; and the two coolers
		var at: Vector3 = Vector3(1.4, 2.0 + 2.0 * (k % 2), 0.0).rotated(Vector3.UP, k * 0.8) if tank else Vector3(0.0, (k + 0.5) * long, 0.0)
		_prop_bit(prop, at, Vector3(1.1, 2.6, 0.25) if tank else Vector3(0.45, long, 0.45), vel, DebrisPool.Of.TIMBER if tank else DebrisPool.Of.STEEL)
	for k: int in [1, 2]:
		_prop_bit(prop, (prop.get_child(k) as Node3D).position + Vector3.UP, Vector3(1.8, 1.4, 1.4), vel, DebrisPool.Of.STEEL)


func _prop_bit(prop: Node3D, at: Vector3, size: Vector3, vel: Vector3, of: DebrisPool.Of) -> void:
	city.debris.spawn(prop.to_global(at), size, global_basis * vel + Vector3(_rng.randf_range(-3.0, 3.0), _rng.randf_range(0.0, 3.0), _rng.randf_range(-3.0, 3.0)), Color(0.4, 0.38, 0.36), null, of)


# --- shared meshes and materials ------------------------------------------------------

static func _mesh(p: int, c: Vector3, kit: String, windows: bool) -> ArrayMesh:
	var piece: String = KIT_PIECES[p] if p != Part.PANEL or windows else "wall"
	var key: String = "%s:%s:%.2f:%.2f" % [kit, piece, c.x, c.y]
	if not _meshes.has(key):
		var k: float = c.x / KIT_CELL.x
		var am: ArrayMesh = _dressed(KIT_PATH % kit, piece, Transform3D(Basis.from_scale(Vector3(k, c.y / KIT_CELL.y, k)), Vector3.ZERO))
		_meshes[key] = _with_flat_lod(am, c) if BuildingArchetype.SHEETS.has(kit) else am
	return _meshes[key] as ArrayMesh


## A copy of a kit's piece in its game materials.
static func _dressed(path: String, piece: String, xform: Transform3D) -> ArrayMesh:
	var am := MeshUtil.from_scene(path, piece, xform).duplicate() as ArrayMesh
	for si: int in am.get_surface_count():
		am.surface_set_material(si, _kit_material(am.surface_get_material(si)))
	return am


## Far off, a tower's facade is only its window plane: its relief is in the
## sheet's shading too.
static func _with_flat_lod(from: ArrayMesh, c: Vector3) -> ArrayMesh:
	var out := ArrayMesh.new()
	for si: int in from.get_surface_count():
		var a: Array = from.surface_get_arrays(si)
		var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var all: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var flat := PackedInt32Array()
		for i: int in range(0, all.size(), 3):
			var area: Vector3 = (at[all[i + 1]] - at[all[i]]).cross(at[all[i + 2]] - at[all[i]]) * 0.5
			if Vector2(area.x, area.z).length() > c.x * c.y * 0.45:
				flat.append_array(all.slice(i, i + 3))
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {FLAT_LOD: flat} if not flat.is_empty() else {})
		out.surface_set_material(si, from.surface_get_material(si))
	return out


## A material "kit_<kit>" gets `kit_facade.gdshader` (its texture sets as
## array slices, UV2.x the slice) or a sheet's `tower_facade.gdshader`, tinted
## by the instance colour (building tint, damage stages); glass the window
## shader.
static func _kit_material(m: Material) -> Material:
	var n: String = m.resource_name if m != null else ""
	return kit_shader(n.trim_prefix("kit_")) if n.begins_with("kit_") else _facade()


static func kit_shader(kit: String) -> ShaderMaterial:
	if not _kit_mats.has(kit):
		var sm := ShaderMaterial.new()
		var sheet: bool = BuildingArchetype.SHEETS.has(kit)
		sm.shader = load("res://shaders/%s_facade.gdshader" % ("tower" if sheet else "kit")) as Shader
		for map: String in ["albedo", "normal", "orm"]:
			sm.set_shader_parameter(map + "_tex", load("res://assets/models/city/kit_%s_%s.jpg" % [kit, map]))
		sm.set_shader_parameter(&"plaster", float(kit not in ["shed", "tank", "dam", "stack", "highway"]))
		if kit in ["house", "cottage"]:
			sm.set_shader_parameter(&"dust", 0.3)
		sm.set_shader_parameter(&"snow_albedo", load("res://assets/textures/materials/snow_02_albedo.jpg"))
		if sheet:
			sm.set_shader_parameter(&"cells", BuildingArchetype.SHEETS[kit])
			_look_in(sm)
		_kit_mats[kit] = sm
	return _kit_mats[kit] as ShaderMaterial


static func _facade() -> ShaderMaterial:
	if _facade_mat == null:
		_facade_mat = ShaderMaterial.new()
		_facade_mat.shader = load("res://shaders/building_facade.gdshader") as Shader
		_look_in(_facade_mat)
	return _facade_mat


static func _look_in(sm: ShaderMaterial) -> void:
	sm.set_shader_parameter(&"rooms_look", load("res://assets/models/city/rooms_look.png"))
	sm.set_shader_parameter(&"rooms_bare", load("res://assets/models/city/rooms_bare.png"))
	sm.set_shader_parameter(&"rooms_plan", load("res://assets/models/city/rooms_plan.png"))
	sm.set_shader_parameter(&"styles", AmbientLife.styles())
	sm.set_shader_parameter(&"people_look", load("res://assets/models/ambient/people_look.png"))


static func _rubble_material() -> StandardMaterial3D:
	if _rubble_mat == null:
		_rubble_mat = MeshUtil.pbr_mat("rubble", Color(0.5, 0.45, 0.4), 0.96, 0.0, 0.17, true, false)
	return _rubble_mat


# --- debug ------------------------------------------------------------------------

func debug_line() -> String:
	return "%s %dx%dx%d  cells %d/%d  sections %d  rubble %.1fm%s" % [archetype.display_name, grid.nx, grid.ny, grid.nz,
		grid.alive_count, _initial, falling.size() + _queue.size(), rubble_height, "  DESTROYED" if destroyed else ""]
