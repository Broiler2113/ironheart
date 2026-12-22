class_name EffectBudget
extends RefCounted
## Spec v2.3 7.2 effect budget manager: live particles by category against
## per-category and global caps, by priority (effects out of view stop
## spawning first) and distance (thinner far away). A burst may go past the
## sustained budget, up to the peak, for `peak_time` seconds; then the
## allowance is spent until the live count is back under sustained. It only
## refuses or thins new effects: nothing live is ever cut.

enum Priority { LOW, NORMAL, HIGH }
const CATEGORIES: Array[StringName] = [&"smoke", &"fire", &"dust", &"sparks", &"trails", &"blood", &"weather"]

var cfg: EffectBudgetConfig
var sustained: float = 0.0
var peak: float = 0.0
var clock: float = 0.0
var total: float = 0.0  ## live particles
var by_category := PackedFloat32Array()
var over_time: float = 0.0  ## seconds this burst has been over `sustained`
var spent: bool = false  ## the peak allowance is used up
var refused: int = 0
var _live: Array = []  ## [until, count, category index, emitter instance id or 0]


func _init(p_cfg: EffectBudgetConfig, p_sustained: float, p_peak: float) -> void:
	cfg = p_cfg
	sustained = p_sustained
	peak = maxf(p_peak, p_sustained)
	by_category.resize(CATEGORIES.size())


## The share (0 to 1) of `count` particles a new effect may spawn with; 0
## when refused. `life` 0: it lives while `emitter` emits.
func grant(category: StringName, count: float, life: float, priority: Priority, distance: float, emitter: Object = null) -> float:
	if count <= 0.0:
		return 1.0
	if distance > cfg.lod_far and priority != Priority.HIGH:
		return _refuse()
	var want: float = count * lod(distance)
	var cap: float = sustained * cfg.low_share if priority == Priority.LOW else (sustained if spent else peak)
	var k: int = maxi(CATEGORIES.find(category), 0)
	var room: float = minf(cap - total, float(cfg.shares.get(category, 1.0)) * cap - by_category[k])
	if room <= 0.0 or room < want * cfg.min_grant:
		return _refuse()
	var got: float = minf(want, room)
	add(category, got, life, emitter)
	return got / count


## The share of its particles an effect keeps at `distance` (m).
func lod(distance: float) -> float:
	return 1.0 - clampf((distance - cfg.lod_near) / maxf(cfg.lod_far - cfg.lod_near, 1.0), 0.0, 1.0) * (1.0 - cfg.lod_min)


## Counts an effect that spawns whatever the budget says (an owner's own
## emitters, weather): later effects make room for it.
func add(category: StringName, count: float, life: float, emitter: Object = null) -> void:
	var k: int = maxi(CATEGORIES.find(category), 0)
	total += count
	by_category[k] += count
	# An id, not the object: a freed object reads as null, so it could not be told from none.
	_live.append([clock + life if life > 0.0 else INF, count, k, emitter.get_instance_id() if emitter else 0])


func step(dt: float) -> void:
	clock += dt
	var i: int = _live.size() - 1
	while i >= 0:
		var e: Array = _live[i]
		var id: int = e[3]
		if float(e[0]) <= clock or (id != 0 and (not is_instance_id_valid(id) or not (instance_from_id(id) as GPUParticles3D).emitting)):
			total -= float(e[1])
			by_category[int(e[2])] -= float(e[1])
			_live.remove_at(i)
		i -= 1
	if total > sustained:
		over_time += dt
		spent = spent or over_time >= cfg.peak_time
	else:
		over_time = 0.0
		spent = false


## The attached emitters still counted.
func emitters() -> Array:
	var out: Array = []
	for e: Array in _live:
		if int(e[3]) != 0 and is_instance_id_valid(int(e[3])):
			out.append(instance_from_id(int(e[3])))
	return out


func clear() -> void:
	_live.clear()
	total = 0.0
	by_category.fill(0.0)
	over_time = 0.0
	spent = false


func _refuse() -> float:
	refused += 1
	return 0.0
