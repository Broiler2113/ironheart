class_name CityMap
extends RefCounted
## The buildings' footprints for the TACTICAL screen (City.map): one MultiMesh
## of flat quads in world metres, a faint fill and four edges a building,
## touched only when one comes, falls or goes. The screen draws the whole city
## in one call.

const PIECES: int = 5
const MOST: int = 3000  ## buildings
const EDGE: float = 3.2  ## m: a pixel of the map
const FILL: float = 0.22
const LINE: float = 0.6

var mesh := MultiMesh.new()
var fallen: Dictionary = {}  ## a destroyed Building -> its footprint, drawn hatched
var origin := Vector2.ZERO  ## how far the world has shifted under it (free roam)
var _slot: Dictionary = {}  ## Building -> its place in the mesh
var _free := PackedInt32Array()
var _used: int = 0
var _tint := Color.TRANSPARENT


func _init() -> void:
	mesh.transform_format = MultiMesh.TRANSFORM_2D
	mesh.use_colors = true
	mesh.instance_count = MOST * PIECES
	mesh.visible_instance_count = 0
	tint(Color.WHITE)
	Events.building_destroyed.connect(_on_destroyed)
	Events.origin_shifted.connect(_on_shifted)


func size() -> int:
	return _slot.size()


func add(b: Building) -> void:
	var foot: PackedVector2Array = Transform2D(0.0, -origin) * b.outline()
	if b.destroyed:
		fallen[b] = foot.slice(0, 4)
		return
	if _free.is_empty() and _used == MOST:
		return
	var i: int = _used
	if _free.is_empty():
		_used += 1
		mesh.visible_instance_count = _used * PIECES
	else:
		i = _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
	_slot[b] = i
	_put(i * PIECES, foot[0], foot[1], foot[3] - foot[0], FILL)
	for e: int in 4:
		_put(i * PIECES + 1 + e, foot[e], foot[e + 1], (foot[e + 1] - foot[e]).orthogonal().normalized() * EDGE, LINE)


func remove(b: Building) -> void:
	fallen.erase(b)
	if not _slot.has(b):
		return
	var i: int = _slot[b]
	_slot.erase(b)
	_free.append(i)
	for e: int in PIECES:
		mesh.set_instance_transform_2d(i * PIECES + e, Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO))


## Its colour: the mesh's own, so a change costs four corners, not a city.
func tint(col: Color) -> void:
	if col == _tint:
		return
	_tint = col
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	a[Mesh.ARRAY_COLOR] = PackedColorArray([col, col, col, col])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var quad := ArrayMesh.new()
	quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	mesh.mesh = quad


func _on_shifted(by: Vector3) -> void:
	origin -= Vector2(by.x, by.z)


func _on_destroyed(b: Node) -> void:
	if _slot.has(b):
		remove(b as Building)
		add(b as Building)


## A quad from `a` to `b`, `deep` across: the fill starts at `a`, an edge lies
## astride the line.
func _put(i: int, a: Vector2, b: Vector2, deep: Vector2, alpha: float) -> void:
	var mid: Vector2 = (a + b) * 0.5 + (deep * 0.5 if alpha == FILL else Vector2.ZERO)
	mesh.set_instance_transform_2d(i, Transform2D(b - a, deep, mid))
	mesh.set_instance_color(i, Color(1.0, 1.0, 1.0, alpha))
