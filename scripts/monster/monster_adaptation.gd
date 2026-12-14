class_name MonsterAdaptation
extends RefCounted
## Damage adaptation (spec v2 11.7): damage taken per category over a
## rolling window; while one category's share of it stays above `threshold`
## the monster's meter for it builds (up to `cap`), and decays once the
## share drops. Only a full meter cuts that category's damage (by `cap`). `level()` (resistance / cap) is the "ADAPTING:
## KINETIC 62%" meter; update() reports each cue level a category crosses
## on the way up. Pure logic, owned by MonsterDamageModel.

enum Category { KINETIC, EXPLOSIVE, PLASMA, FIRE, SHOCK, ACID, MELEE }
const NAMES: Array[String] = ["KINETIC", "EXPLOSIVE", "PLASMA", "FIRE", "SHOCK", "ACID", "MELEE"]
const BUCKET: float = 1.0  ## seconds per window bucket

var threshold: float = 0.0
var build: float = 0.0
var decay: float = 0.0
var cap: float = 0.0
var min_damage: float = 0.0
var cues: PackedFloat32Array = []
var resist: PackedFloat32Array = []

## Flat ring of buckets, each Category.size() long (no Packed arrays inside
## an Array: those would be copies).
var _buckets: PackedFloat32Array = []
var _sums: PackedFloat32Array = []
var _head: int = 0
var _count: int = 1  ## buckets in the window
var _clock: float = 0.0


func configure(s: MonsterStats) -> void:
	threshold = s.adapt_threshold
	build = s.adapt_build
	decay = s.adapt_decay
	cap = s.adapt_cap
	min_damage = s.adapt_min_damage
	cues = s.adapt_cues
	var n: int = Category.size()
	resist.resize(n)
	resist.fill(0.0)
	_sums.resize(n)
	_sums.fill(0.0)
	_count = maxi(ceili(s.adapt_window / BUCKET), 1)
	_buckets.resize(_count * n)
	_buckets.fill(0.0)


static func category(info: DamageInfo) -> int:
	if info.is_melee:
		return Category.MELEE
	match info.type:
		DamageInfo.Type.EXPLOSIVE:
			return Category.EXPLOSIVE
		DamageInfo.Type.PLASMA:
			return Category.PLASMA
		DamageInfo.Type.FIRE:
			return Category.FIRE
		DamageInfo.Type.SHOCK:
			return Category.SHOCK
		DamageInfo.Type.ACID:
			return Category.ACID
	return Category.KINETIC


func record(cat: int, amount: float) -> void:
	if resist.is_empty() or amount <= 0.0:
		return
	_buckets[_head * Category.size() + cat] += amount
	_sums[cat] += amount


## Damage multiplier for a category: 1 - cap once fully adapted (the meter
## at 100%), 1 until then.
func mult(cat: int) -> float:
	return 1.0 - cap if not resist.is_empty() and cap > 0.0 and resist[cat] >= cap else 1.0


func total() -> float:
	var t: float = 0.0
	for v: float in _sums:
		t += v
	return t


## Share of the window's damage dealt in `cat` (0..1).
func share(cat: int) -> float:
	var t: float = total()
	return _sums[cat] / t if t > 0.0 else 0.0


## Meter level of a category: resistance over the cap (0..1).
func level(cat: int) -> float:
	return resist[cat] / cap if cap > 0.0 and not resist.is_empty() else 0.0


## The category with the highest level (KINETIC when none has any).
func top() -> int:
	var best: int = 0
	for c: int in resist.size():
		if resist[c] > resist[best]:
			best = c
	return best


## Advances the window and resistances. Returns the categories that crossed
## a cue level this update.
func update(delta: float) -> Array[int]:
	var crossed: Array[int] = []
	if resist.is_empty():
		return crossed
	_clock += delta
	var n: int = Category.size()
	while _clock >= BUCKET:
		_clock -= BUCKET
		_head = (_head + 1) % _count
		for c: int in n:
			_sums[c] = maxf(_sums[c] - _buckets[_head * n + c], 0.0)
			_buckets[_head * n + c] = 0.0
	var t: float = total()
	for c: int in n:
		var before: float = level(c)
		var s: float = _sums[c] / t if t > 0.0 else 0.0
		if t >= min_damage and s > threshold:
			resist[c] = minf(resist[c] + build * (s - threshold) / (1.0 - threshold) * delta, cap)
		else:
			resist[c] = maxf(resist[c] - decay * delta, 0.0)
		var after: float = level(c)
		for q: float in cues:
			if before < q - 0.0001 and after >= q - 0.0001:
				crossed.append(c)
				break
	return crossed
