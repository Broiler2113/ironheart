class_name SurfaceShell
extends Resource
## The cells of a kaiju's surface that blasts strip off (spec v2.9 6.2):
## written by tools/shell_cells.py next to the numbers in its GLB (CUSTOM1.x is
## the cell a vertex belongs to). All in the model's bind space, metres at body
## scale 1.

const PATH: String = "res://data/monster/shells/%s.tres"
const BIN: float = 3.0
enum Kind { SKIN, HORN, WING }

@export var joints: Array[StringName] = []
@export var at: PackedVector3Array  ## each cell's middle
@export var out: PackedVector3Array  ## the way it faces
@export var area: PackedFloat32Array  ## m2
@export var room: PackedFloat32Array  ## m it can sink before it comes out on the other side; below 0: a wing, which gets holes
@export var joint: PackedByteArray  ## which of `joints` it moves with
@export var part: PackedByteArray  ## MonsterBody.PARTS
@export var kind: PackedByteArray  ## Kind
@export var first: PackedInt32Array  ## where its neighbours begin in `near` (one more than cells)
@export var near: PackedInt32Array

var _bins: Dictionary = {}  ## Vector3i -> PackedInt32Array


func count() -> int:
	return at.size()


func beside(c: int) -> PackedInt32Array:
	return near.slice(first[c], first[c + 1])


## How many layers cell `c` can lose: hide and flesh, a wing only itself, what
## is thin as a finger nothing.
func layers(c: int) -> int:
	if room[c] < 0.0:
		return 1
	return 2 if room[c] >= 0.7 else (1 if room[c] >= 0.3 else 0)


## The cells in the boxes a ball round `p` touches (a few more than it holds).
func around(p: Vector3, r: float) -> PackedInt32Array:
	if _bins.is_empty():
		var lists: Dictionary = {}
		for c: int in at.size():
			(lists.get_or_add(Vector3i((at[c] / BIN).floor()), []) as Array).append(c)
		for b: Vector3i in lists:
			_bins[b] = PackedInt32Array(lists[b] as Array)
	var lo := Vector3i(((p - Vector3.ONE * r) / BIN).floor())
	var hi := Vector3i(((p + Vector3.ONE * r) / BIN).floor())
	var cells := PackedInt32Array()
	for x: int in range(lo.x, hi.x + 1):
		for y: int in range(lo.y, hi.y + 1):
			for z: int in range(lo.z, hi.z + 1):
				var b := Vector3i(x, y, z)
				if _bins.has(b):
					cells.append_array(_bins[b] as PackedInt32Array)
	return cells
