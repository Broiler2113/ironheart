class_name StreetRemains
extends Node3D
## What stays on the streets for good (user request: nothing is deleted): the
## traffic's wrecks and the people killed. Each is one instance, 12 floats, of
## a Block, kept per TILE of land and only ever added to. AmbientLife's worker
## writes them (take()), the main thread sends the blocks that changed to the
## renderer (send()). The shaders fling a body and bring a wreck to rest, so
## what lies there costs nothing more. People bleed as the kaiju does (user
## request, spec v2.9): pour() throws their blood, which flies, lands and
## pools like any other (VfxManager.gouts, flow, blood).

enum Kind { WRECK, BODY }

const TILE: float = 128.0
const BLOCK: int = 128  ## instances per draw call
const NEAR: float = 160.0  ## m: tiles nearer than this show the whole models, with shadows
const FAR: Array[float] = [900.0, 420.0]  ## m each kind is drawn out to
const HOLDS: float = 0.09  ## m3 of blood in somebody: far more than there is, to be seen from a mech
const FLIES: float = 260.0  ## m from the eye beyond which it is not seen to fly


class Block:
	var kind: int
	var tile: Vector2i
	var data := PackedFloat32Array()
	var count: int = 0
	var fresh: bool = false
	var drawn: Array[MultiMesh] = []


var meshes: Array[Mesh] = [null, null]  ## what each kind is drawn with near by
var far_meshes: Array[Mesh] = [null, null]  ## and far off (null: the same)
var _blocks: Array[Block] = []
var _open: Dictionary[Vector3i, Block] = {}  ## (tile, kind) -> the one with room
var _fresh: Array[Block] = []
var _wrecks: Array[Block] = []  ## AmbientSim.wreck_at's
var _slots := PackedInt32Array()
var _rng := RandomNumberGenerator.new()
var _bled: Array[PackedFloat32Array] = []  ## who was killed: at x, y, z, dragged x, z (m), when, 1 for crushed
var _printed: Array[PackedFloat32Array] = []  ## bloody tyre tracks: from x, y, z, to x, z, when all of it is printed, m since they got bloody


func _ready() -> void:
	_rng.seed = RunRng.derive(&"fx")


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
		lay(r, sim.floor_at(Vector2(r[3], r[11])))
	for t: PackedFloat32Array in sim.trails:
		_printed.append(PackedFloat32Array([t[0], sim.floor_at(Vector2(t[0], t[1])), t[1], t[2], t[3], t[4] + t[5], t[6]]))


## Somebody died (`row`: AmbientSim._person) on ground at height `y`; not `stays`: he bleeds, and lies elsewhere.
func lay(row: PackedFloat32Array, y: float, stays: bool = true) -> void:
	if stays:
		_put(Kind.BODY, row)
	_bled.append(PackedFloat32Array([row[3], y, row[11], row[4] * AmbientSim.FLUNG, row[5] * AmbientSim.FLUNG, row[6], row[8]]))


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


## Lets those bleed whose time has come by `now` (the crowds' clock).
func pour(now: float) -> void:
	var eye: Vector3 = VfxManager.blood._eye() - WorldOrigin.offset
	for k: int in range(_bled.size() - 1, -1, -1):
		if _bled[k][5] <= now:
			_bleed(_bled[k], eye)
			_bled.remove_at(k)
	for k: int in range(_printed.size() - 1, -1, -1):
		var t: PackedFloat32Array = _printed[k]
		if t[5] <= now:
			var way := Vector3(t[3] - t[0], 0.0, t[4] - t[2])
			_smear(Vector3(t[0], t[1], t[2]), way, 1.0, 0.6, t[6])
			_printed.remove_at(k)


## One flung by a car is dragged along and sprays ahead; one crushed bursts.
func _bleed(r: PackedFloat32Array, eye: Vector3) -> void:
	var at := Vector3(r[0], r[1], r[2])
	var push := Vector3(r[3], 0.0, r[4])
	var crushed: bool = r[6] > 0.0
	var rest: float = HOLDS * _rng.randf_range(0.7, 1.4)
	var from: Vector3 = to_global(at + Vector3.UP * (0.4 if crushed else 1.1))
	for i: int in 3 if crushed else 2:
		var v: Vector3 = (Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU) * _rng.randf_range(5.0, 11.0) if crushed
			else push / AmbientSim.FLUNG * _rng.randf_range(0.5, 1.1) + Vector3(_rng.randfn(), 0.0, _rng.randfn()) * 1.5) + Vector3.UP * _rng.randf_range(2.0, 6.0)
		var part: float = rest * _rng.randf_range(0.12, 0.25)
		rest -= part
		if from.distance_to(eye) < FLIES:
			VfxManager.squirt(from, v, part, 1.6, 0.1)
		else:
			VfxManager.spill(to_global(at) + (v * 0.4) * Vector3(1.0, 0.0, 1.0), v * 0.6 + Vector3.DOWN * 9.0, part)
	if push.length() > 1.0:
		_smear(at + push * 0.15, push * 0.95, _rng.randf_range(0.35, 0.6), 1.0)
	VfxManager.spill(to_global(at + push + push.limit_length(0.8)), Vector3.DOWN * 2.0, rest)  # out of the chest, not the feet


func _smear(at: Vector3, way: Vector3, wide: float, wet: float, gone: float = -1.0) -> void:
	if Settings.gore != Settings.Gore.OFF and way.length_squared() > 0.01:
		VfxManager.blood.mark(BloodField.Kind.SMEAR, to_global(at), Vector3.UP, way, 1.0, wide, 0.0, _rng.randi() % 60000,
			way.length(), wet, gone, 0.45, wide)


func _draw_block(b: Block) -> void:
	var box := AABB(Vector3(b.tile.x * TILE - 16.0, -1.0, b.tile.y * TILE - 16.0), Vector3(TILE + 32.0, 4.0, TILE + 32.0))
	for far: bool in [false, true]:
		if far and far_meshes[b.kind] == null:
			break
		var mmi: MultiMeshInstance3D = instances(far_meshes[b.kind] if far else meshes[b.kind], BLOCK, box)
		mmi.name = "%s%d%s" % [Kind.keys()[b.kind], _blocks.find(b), "Far" if far else ""]
		mmi.set_meta(&"kind", b.kind)
		if far:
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
