class_name ShellDamage
extends RefCounted
## What blasts have taken off one kaiju's surface (spec v2.9 chapter 6): cell
## by cell first the hide, then the flesh, never what lies under it, as the
## skin shader only ever sinks to the floor of the second layer. No blast takes
## more than its tier may, no part loses more a second than its cap or in all
## more than its share. Everything is in the shell's bind space; the same
## blasts in the same order take the same cells. The state of every cell is a
## texel of `texture` (master_organic.gdshader): how many layers are gone, how
## bloody it is, how battered.

const WIDE: int = 128  ## texels a row, as in the shader
const SLACK: float = 4.0  ## m a hitbox may stand off the hide
const STANDOFF: float = 1.0  ## m over the hide a round goes off
const DRIP_STEP: float = 0.14  ## s blood takes from a cell to the next one below


## Cells torn off together.
class Piece:
	var cells := PackedInt32Array()
	var at := Vector3.ZERO  ## its middle, bind space
	var out := Vector3.ZERO
	var area: float = 0.0
	var raw: bool = false  ## flesh came off with it or was all it was
	var hide: bool = false  ## it has hide on it


var shell: SurfaceShell
var cfg: BlastChunkingConfig
var layer := PackedByteArray()  ## layers each cell has lost
var texture: ImageTexture
var waiting: Array[Dictionary] = []  ## blasts not worked out yet (Monster)
## Per part (MonsterBody.PARTS): cells that can go, and have gone, of either layer.
var had: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var lost: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var _hurt := PackedFloat32Array()  ## damage each cell's top layer has taken
var _loose := PackedByteArray()  ## neighbours gone
var _hard := PackedFloat32Array()  ## each cell's own share of toughness
var _wet := PackedByteArray()
var lopped := PackedByteArray()  ## per joint: 1 once it was torn off with its limb
var _image: Image
var _dirty: bool = false
var _rng := RandomNumberGenerator.new()
var _second := PackedInt32Array()  ## per part: the second it last lost a cell in, and how many
var _taken := PackedInt32Array()
var _drips: Array[Vector3] = []  ## blood running down: cell, how bloody, how many cells it still gets
var _drip_wait: float = 0.0


func _init(p_shell: SurfaceShell, seed_of: int) -> void:
	shell = p_shell
	cfg = BlastChunkingConfig.get_config()
	_rng.seed = seed_of
	var n: int = shell.count()
	layer.resize(n)
	_hurt.resize(n)
	_loose.resize(n)
	_hard.resize(n)
	_wet.resize(n)
	lopped.resize(shell.joints.size())
	var parts: int = MonsterBody.PARTS.size()
	for l: int in 2:
		had[l].resize(parts)
		lost[l].resize(parts)
	_second.resize(parts)
	_taken.resize(parts)
	for c: int in n:
		_hard[c] = _rng.randf_range(0.6, 1.5)
		for l: int in shell.layers(c):
			had[l][shell.part[c]] += 1
	@warning_ignore("integer_division")
	_image = Image.create_empty(WIDE, (n - 1) / WIDE + 1, false, Image.FORMAT_RGBA8)
	texture = ImageTexture.create_from_image(_image)


## What a cell's top layer still stands.
func toughness(c: int) -> float:
	var t: float = cfg.flesh_toughness
	if layer[c] == 0:
		t = [cfg.skin_toughness, cfg.horn_toughness, cfg.wing_toughness][shell.kind[c]]
	return t * _hard[c] * maxf(1.0 - cfg.loosened * _loose[c], 0.4)


## A blast of `damage` going off `at`, `now` s into the fight: hurts the cells
## within `radius` by how near they are and how they face it, and takes off up
## to `most` of those that had enough, worst hurt first. The pieces they make.
func blast(at: Vector3, radius: float, damage: float, most: int, now: float) -> Array[Piece]:
	var cells: PackedInt32Array = shell.around(at, radius + SLACK)
	var touched: int = -1
	var best: float = INF
	for c: int in cells:
		var d2: float = at.distance_squared_to(shell.at[c])
		if d2 < best and shell.layers(c) > 0 and lopped[shell.joint[c]] == 0:  # not the ribs in an open chest: the hide beside them
			best = d2
			touched = c
	if touched < 0:
		return []
	if best <= SLACK * SLACK:
		at = shell.at[touched] + shell.out[touched] * STANDOFF
	var ripe: Array[Vector2] = []  # how far past its toughness, cell
	for c: int in cells:
		var off: Vector3 = at - shell.at[c]
		var d: float = maxf(off.length(), 0.01)
		if d >= radius or layer[c] >= shell.layers(c) or lopped[shell.joint[c]] != 0:
			continue
		var fall: float = 1.0 - d / radius
		var got: float = damage * fall * fall * clampf(0.45 + 0.55 * off.dot(shell.out[c]) / d, 0.0, 1.0) * _rng.randf_range(0.6, 1.4)
		if got < 1.0:
			continue
		_hurt[c] += got
		var t: float = toughness(c)
		_show(c)
		if _hurt[c] >= t:
			ripe.append(Vector2(_hurt[c] / t, c))
	ripe.sort()
	var gone: Dictionary = {}  # cell -> layers it lost
	var left: int = most
	for i: int in range(ripe.size() - 1, -1, -1):
		var c: int = int(ripe[i].y)
		while left > 0 and layer[c] < shell.layers(c) and _hurt[c] >= toughness(c) and _may(c, floori(now)):
			_hurt[c] -= toughness(c)
			lost[layer[c]][shell.part[c]] += 1
			layer[c] += 1
			left -= 1
			gone[c] = int(gone.get(c, 0)) + 1
		if left <= 0:
			break
	for c: int in gone:
		for n: int in shell.beside(c):
			_loose[n] = mini(_loose[n] + int(gone[c]), 8)
			_wet[n] = maxi(_wet[n], _rng.randi_range(90, 200))
			_show(n)
		_wet[c] = 255
		_show(c)
	return _pieces(gone)


## Whether cell `c` may lose its top layer now: its part has not lost all that
## blasts can take off it, nor too much this second.
func _may(c: int, second: int) -> bool:
	var p: int = shell.part[c]
	var l: int = layer[c]
	if lost[l][p] + 1 > had[l][p] * (cfg.skin_share if l == 0 else cfg.flesh_share):
		return false
	if _second[p] != second:
		_second[p] = second
		_taken[p] = 0
	if _taken[p] >= cfg.part_per_second:
		return false
	_taken[p] += 1
	return true


## The cells that went, torn into pieces of 1 to 6 neighbours.
func _pieces(gone: Dictionary) -> Array[Piece]:
	var out: Array[Piece] = []
	var left: Dictionary = gone.duplicate()
	for c: int in gone:
		if not left.has(c):
			continue
		var want: int = mini(_rng.randi_range(1, 6), 1 + floori(sqrt(gone.size())))
		var p := Piece.new()
		p.cells.append(c)
		left.erase(c)
		var i: int = 0
		while i < p.cells.size() and p.cells.size() < want:
			for n: int in shell.beside(p.cells[i]):
				if left.has(n) and shell.joint[n] == shell.joint[c] and shell.kind[n] == shell.kind[c] and p.cells.size() < want:
					p.cells.append(n)
					left.erase(n)
			i += 1
		var low: int = c
		for n: int in p.cells:
			p.at += shell.at[n] * shell.area[n]
			p.out += shell.out[n] * shell.area[n]
			p.area += shell.area[n]
			p.raw = p.raw or layer[n] > 1
			p.hide = p.hide or int(gone[n]) == layer[n]
			if shell.at[n].y < shell.at[low].y:
				low = n
		p.at /= p.area
		p.out = p.out.normalized() if p.out.length_squared() > 0.0001 else shell.out[c]
		out.append(p)
		if p.raw or _rng.randf() < 0.4:
			_drips.append(Vector3(low, 1.0, _rng.randi_range(3, 7) + p.cells.size() * 2))
	return out


## How many layers are gone where something hits `at`: 0 to 2.
func bare(at: Vector3) -> int:
	var best: float = SLACK * SLACK
	var l: int = 0
	for c: int in shell.around(at, 1.5):
		var d2: float = at.distance_squared_to(shell.at[c])
		if d2 < best and shell.layers(c) > 0:  # what is too thin to lose any says nothing
			best = d2
			l = layer[c]
	return l


## Share of part `p`'s hide (0) or flesh (1) that is gone.
func share(l: int, p: int) -> float:
	return float(lost[l][p]) / maxf(had[l][p], 1.0)


## Lets the blood on it run on down, cell by cell, and shows what changed.
func tick(dt: float) -> void:
	_drip_wait += dt
	if _drip_wait >= DRIP_STEP:
		_drip_wait = 0.0
		for i: int in range(_drips.size() - 1, -1, -1):
			var run: Vector3 = _drips[i]
			var c: int = int(run.x)
			var next: int = -1
			var low: float = shell.at[c].y - 0.15
			for n: int in shell.beside(c):
				if shell.at[n].y < low:
					low = shell.at[n].y
					next = n
			if next < 0 or run.z <= 0.0:
				_drips.remove_at(i)
				continue
			_wet[next] = maxi(_wet[next], int(run.y * 255.0))
			_show(next)
			_drips[i] = Vector3(next, run.y * 0.93, run.z - 1.0)
	if _dirty:
		_dirty = false
		texture.update(_image)


func _show(c: int) -> void:
	@warning_ignore("integer_division")
	_image.set_pixel(c % WIDE, c / WIDE, Color(layer[c] * 0.5, _wet[c] / 255.0, minf(_hurt[c] / toughness(c), 1.0)))
	_dirty = true
