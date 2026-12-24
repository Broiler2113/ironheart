class_name StreetRemains
extends Node3D
## What stays on the streets for good (user request: nothing is deleted):
## the traffic's wrecks, the people killed, and their blood: pools, splats,
## the smears of bodies dragged by cars, bloody tyre tracks, and what is left
## of the crushed. Each is one instance, 12 floats, of a Block, kept per TILE
## of land and only ever added to. AmbientLife's worker writes them (take()),
## the main thread sends the blocks that changed to the renderer (send()).
## The shaders fling a body, bring a wreck to rest and spread, draw out and
## dry the blood by its age, so what lies there costs nothing more. Blood is
## shown at full gore only, as every other blood decal.

enum Kind { WRECK, BODY, BLOOD }
enum Mark { POOL, SPLAT, SMEAR, TYRES, BITS }

const TILE: float = 128.0
const BLOCK: int = 128  ## instances per draw call
const NEAR: float = 160.0  ## m: tiles nearer than this show the whole models, with shadows
const FAR: Array[float] = [900.0, 420.0, 600.0]  ## m each kind is drawn out to
## Each mark's first layer and number of variants in the sheet, which
## tools/fetch_blood.py makes in this order.
const LAYERS: Array[Vector2i] = [Vector2i(0, 4), Vector2i(4, 4), Vector2i(8, 3), Vector2i(11, 1), Vector2i(12, 2)]
const SHEET: String = "res://assets/textures/blood/street.png"


class Block:
	var kind: int
	var tile: Vector2i
	var data := PackedFloat32Array()
	var count: int = 0
	var fresh: bool = false
	var drawn: Array[MultiMesh] = []


var meshes: Array[Mesh] = [null, null, null]  ## what each kind is drawn with near by
var far_meshes: Array[Mesh] = [null, null, null]  ## and far off (null: the same)
var _blocks: Array[Block] = []
var _open: Dictionary[Vector3i, Block] = {}  ## (tile, kind) -> the one with room
var _fresh: Array[Block] = []
var _wrecks: Array[Block] = []  ## AmbientSim.wreck_at's
var _slots := PackedInt32Array()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = RunRng.derive(&"fx")
	var fluid: FluidProfile = FluidProfile.get_profile(&"blood")
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/street_blood.gdshader") as Shader
	mat.set_shader_parameter(&"marks", load(SHEET))
	for c: StringName in [&"fresh", &"venous", &"dried"]:
		mat.set_shader_parameter(c, fluid.get(c))
	mat.set_shader_parameter(&"times", Vector2(fluid.venous_time, fluid.dry_time))
	mat.set_shader_parameter(&"gloss", Vector2(fluid.fresh_roughness, fluid.dry_roughness))
	mat.set_shader_parameter(&"flesh", float(LAYERS[Mark.BITS].x))
	mat.set_shader_parameter(&"trail", AmbientSim.TRAIL)
	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.material = mat
	meshes[Kind.BLOOD] = quad
	Settings.changed.connect(_on_settings_changed)


func _on_settings_changed() -> void:
	for c: Node in get_children():
		if int(c.get_meta(&"kind")) == Kind.BLOOD:
			(c as Node3D).visible = Settings.gore == Settings.Gore.FULL


## How many of a kind there are.
func count(kind: Kind) -> int:
	var n: int = 0
	for b: Block in _blocks:
		n += b.count if b.kind == kind else 0
	return n


# --- on the worker ------------------------------------------------------------------

## Takes in what the last step left.
func take(sim: AmbientSim) -> void:
	for r: PackedFloat32Array in sim.new_wrecks:
		_wrecks.append(_put(Kind.WRECK, r))
		_slots.append(_wrecks[-1].count - 1)
	for w: int in sim.flattened:
		_wrecks[w].data[_slots[w] * 12 + 10] = AmbientSim.FLAT
		_touch(_wrecks[w])
	for r: PackedFloat32Array in sim.new_dead:
		_put(Kind.BODY, r)
		_bleed(sim, Vector2(r[3], r[11]), Vector2(r[4], r[5]) * AmbientSim.FLUNG, r[6], r[8] > 0.0)
	for t: PackedFloat32Array in sim.trails:
		var a := Vector2(t[0], t[1])
		var way: Vector2 = Vector2(t[2], t[3]) - a
		_mark(Mark.TYRES, sim, a + way * 0.5, Vector2(2.0, way.length()), way, t[4], t[5], t[6])


## What someone killed at `at` and dragged by `push` (m) bleeds.
func _bleed(sim: AmbientSim, at: Vector2, push: Vector2, born: float, crushed: bool) -> void:
	var end: Vector2 = at + push
	var wet: float = 1.0 + VfxManager.RAIN_SPREAD * clampf(WeatherManager.rain, 0.0, 1.0)
	if push.length() > 0.5:
		_mark(Mark.SMEAR, sim, at + push * 0.5, Vector2(_rng.randf_range(1.0, 1.8), push.length() + 2.0), push, born, AmbientSim.FLUNG)
	if crushed:
		_mark(Mark.SPLAT, sim, at, Vector2.ONE * _rng.randf_range(3.0, 5.5), _any(), born, 0.15)
	if crushed or _rng.randf() < 0.35:
		_mark(Mark.BITS, sim, end, Vector2.ONE * _rng.randf_range(2.0, 3.5), _any(), born, 0.1)
	_mark(Mark.POOL, sim, end, Vector2.ONE * _rng.randf_range(1.6, 3.0) * wet, _any(), born + AmbientSim.FLUNG * 0.5, _rng.randf_range(4.0, 9.0))


func _any() -> Vector2:
	return Vector2.from_angle(_rng.randf() * TAU)


## Leaves a mark `size` m (across, along) in the middle `p`, its length along
## `way`, that takes `time` s from `born` on.
func _mark(mark: Mark, sim: AmbientSim, p: Vector2, size: Vector2, way: Vector2, born: float, time: float, gone: float = 0.0) -> void:
	var kind: float = 1.0 if mark == Mark.SMEAR else (2.0 if mark == Mark.TYRES else 0.0)
	_put(Kind.BLOOD, PackedFloat32Array([atan2(way.x, way.y), float(LAYERS[mark].x + _rng.randi() % LAYERS[mark].y), kind, p.x,
		size.x, size.y, born, sim.floor_at(p), maxf(time, 0.01), gone, 0.0, p.y]))


func _put(kind: Kind, row: PackedFloat32Array) -> Block:
	var tile := Vector2i(floori(row[3] / TILE), floori(row[11] / TILE))
	var key := Vector3i(tile.x, tile.y, kind)
	var b: Block = _open.get(key)
	if b == null or b.count >= BLOCK:
		b = Block.new()
		b.kind = kind
		b.tile = tile
		b.data.resize(BLOCK * 12)
		_open[key] = b
		_blocks.append(b)
	for k: int in 12:
		b.data[b.count * 12 + k] = row[k]
	b.count += 1
	_touch(b)
	return b


func _touch(b: Block) -> void:
	if not b.fresh:
		b.fresh = true
		_fresh.append(b)


# --- on the main thread ---------------------------------------------------------------

## Sends up at most `most` of the blocks that changed.
func send(most: int) -> void:
	for n: int in mini(most, _fresh.size()):
		var b: Block = _fresh.pop_back()
		b.fresh = false
		if b.drawn.is_empty():
			_draw_block(b)
		for mm: MultiMesh in b.drawn:
			mm.buffer = b.data
			mm.visible_instance_count = b.count


func _draw_block(b: Block) -> void:
	var box := AABB(Vector3(b.tile.x * TILE - 16.0, -1.0, b.tile.y * TILE - 16.0), Vector3(TILE + 32.0, 4.0, TILE + 32.0))
	for far: bool in [false, true]:
		if far and far_meshes[b.kind] == null:
			break
		var mmi: MultiMeshInstance3D = instances(far_meshes[b.kind] if far else meshes[b.kind], BLOCK, box)
		mmi.name = "%s%d%s" % [Kind.keys()[b.kind], _blocks.find(b), "Far" if far else ""]
		mmi.set_meta(&"kind", b.kind)
		mmi.visible = b.kind != Kind.BLOOD or Settings.gore == Settings.Gore.FULL
		if b.kind == Kind.BLOOD or far:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if far_meshes[b.kind]:
			mmi.visibility_range_begin = NEAR if far else 0.0
		mmi.visibility_range_end = FAR[b.kind] if far or far_meshes[b.kind] == null else NEAR
		add_child(mmi)
		b.drawn.append(mmi.multimesh)


## Room for `n` instances of `mesh` whose floats its shader unpacks.
static func instances(mesh: Mesh, n: int, box: AABB) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.custom_aabb = box  # else every send would look for one in the floats
	mm.instance_count = n
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.custom_aabb = box
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mmi
