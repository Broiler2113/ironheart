class_name MonsterBrain
extends RefCounted
## Monster decisions without scene nodes, so they can be unit tested: the
## spec 8.4 state machine, the phase policy, weighted attack selection (phase,
## part condition, distance band, flank, cooldowns, a variety memory that
## penalises repeats and favours long-unused and not-yet-shown attacks) and
## the pressure meter. MonsterAI fills a Sense each frame, calls update() and
## acts on `state`. `transitions` counts state entries, so re-entering a
## state (the next hit of a combo) is visible too.

enum State { IDLE, ROAR_INTRO, REPOSITION, TELEGRAPH, ATTACK, RECOVER, STAGGERED, COLLAPSED, GRABBING, PHASE_TRANSITION, DYING }


## What the monster perceives this frame.
class Sense:
	extends RefCounted
	var distance: float = 0.0
	var band: int = AttackStats.Band.CLOSE
	## The mech is beside or behind the monster.
	var flank: bool = false
	var mech_stunned: bool = false
	var health: float = 1.0
	var staggered: bool = false
	var collapsed: bool = false
	var dead: bool = false
	## The mech is above MonsterStats.reach_height, and standing on a
	## building (its distance is then to that building).
	var high: bool = false
	var perched: bool = false
	## AttackStats.requires keys -> bool.
	var conditions: Dictionary = {}


var stats: MonsterStats = null
var state: int = State.IDLE
var state_time: float = 0.0
var transitions: int = 0
var phase: int = 1
## Attack being telegraphed or performed.
var current: AttackStats = null
## Next attack; REPOSITION steers into its range band.
var planned: AttackStats = null
## Follow-up hits left in the current combo.
var combo_left: int = 0
## True for the follow-up hits of a combo (shorter windup).
var in_combo: bool = false
var cooldowns: Dictionary = {}  ## attack id -> seconds left
var recent: Array[StringName] = []  ## variety memory, newest last
## 0..1, rises while the mech stays in the far band (camping).
var pressure: float = 0.0
## Seconds until the next attack may start.
var gap: float = 0.0
## Windup multiplier (difficulty).
var telegraph_mult: float = 1.0
var rng := RandomNumberGenerator.new()

var _plan_age: float = 0.0
var _clock: float = 0.0
var _last_used: Dictionary = {}  ## attack id -> _clock when last started
var _prev_used: float = -1.0  ## current attack's previous _last_used (-1 = never)
var _forced_phase: int = 1
var _grab_over: bool = false


func configure(s: MonsterStats, telegraph: float = 1.0) -> void:
	stats = s
	telegraph_mult = telegraph


static func phase_for_health(health: float, thresholds: PackedFloat32Array) -> int:
	var p: int = 1
	for t: float in thresholds:
		if health < t:
			p += 1
	return p


static func band_for(distance: float, close: float, mid: float) -> int:
	if distance < close:
		return AttackStats.Band.CLOSE
	return AttackStats.Band.MID if distance < mid else AttackStats.Band.FAR


func start() -> void:
	if state == State.IDLE:
		_enter(State.ROAR_INTRO)


## The fight ended with the monster alive (the mech is down): drop the
## current attack and stand idle.
func stand_down() -> void:
	if state != State.IDLE and state != State.DYING:
		_interrupt()
		_enter(State.IDLE)


## Phase and part condition allow the attack (cooldown aside).
func allowed(a: AttackStats, sense: Sense) -> bool:
	return phase >= a.min_phase and phase <= a.max_phase \
		and (a.requires == &"" or bool(sense.conditions.get(a.requires, false)))


func is_available(a: AttackStats, sense: Sense) -> bool:
	return allowed(a, sense) and reaches(a, sense) and float(cooldowns.get(a.id, 0.0)) <= 0.0


## Can the attack do anything about where the mech is? A high mech is out
## of reach of blows, grabs and ground waves; spit, beam and the EMP roar
## still reach it, and if it stands on a building, blows, stomps and charges
## bring the building down (a tail sweep smashes behind, away from it).
static func reaches(a: AttackStats, sense: Sense) -> bool:
	if not sense.high:
		return true
	match a.shape:
		AttackStats.Shape.PROJECTILE, AttackStats.Shape.BEAM:
			return true
		AttackStats.Shape.RING:
			return a.emp_time > 0.0 or sense.perched
		AttackStats.Shape.ARC, AttackStats.Shape.CHARGE:
			return sense.perched
	return false


func weight(a: AttackStats, sense: Sense) -> float:
	var w: float = a.weight * variety_mult(stats, recent.count(a.id),
		_clock - float(_last_used.get(a.id, 0.0)), _last_used.has(a.id))
	if (a.bands & sense.band) != 0:
		w *= stats.in_band_weight
	if a.prefers_flank and sense.flank:
		w *= stats.flank_weight
	if a.gap_closer:
		w *= 1.0 + pressure * stats.pressure_gap_weight
	if a.shape == AttackStats.Shape.GRAB and sense.mech_stunned:
		w *= stats.stunned_grab_weight
	return w


## Variety memory: each repeat in the recent memory multiplies the weight
## by variety_penalty, an attack unused for `since` seconds gains up to
## stale_weight, and one never used yet this fight gets novelty_weight.
static func variety_mult(s: MonsterStats, repeats: int, since: float, used_before: bool) -> float:
	var m: float = pow(s.variety_penalty, repeats) * (1.0 + s.stale_weight * clampf(since / s.stale_time, 0.0, 1.0))
	return m if used_before else m * s.novelty_weight


## Weighted random pick among the available attacks; null when none is.
func choose(sense: Sense) -> AttackStats:
	var pool: Array[AttackStats] = []
	var weights: PackedFloat32Array = []
	var total: float = 0.0
	for a: AttackStats in stats.attacks:
		var w: float = weight(a, sense) if is_available(a, sense) else 0.0
		if w > 0.0:
			pool.append(a)
			weights.append(w)
			total += w
	if pool.is_empty():
		return null
	var r: float = rng.randf() * total
	for i: int in pool.size():
		r -= weights[i]
		if r <= 0.0:
			return pool[i]
	return pool[pool.size() - 1]


func windup_time() -> float:
	var t: float = current.windup * telegraph_mult / _speed()
	return t * stats.combo_windup_mult if in_combo else t


func recovery_time() -> float:
	return current.recovery / _speed()


## Pause after an attack; pressure shortens it.
func attack_interval() -> float:
	return stats.attack_interval[clampi(phase - 1, 0, stats.attack_interval.size() - 1)] \
		* lerpf(1.0, stats.pressure_interval_mult, pressure)


func _speed() -> float:
	return stats.attack_speed[clampi(phase - 1, 0, stats.attack_speed.size() - 1)]


## Go to phase `p` at the next opportunity (debug, scripted moments).
func force_phase(p: int) -> void:
	_forced_phase = maxi(_forced_phase, mini(p, stats.phase_thresholds.size() + 1))


## The AI caught the mech with a grab.
func grab_connected() -> void:
	if state == State.ATTACK and current and current.shape == AttackStats.Shape.GRAB:
		_grab_over = false
		_enter(State.GRABBING)


## The struggle ended (escape or slam).
func end_grab() -> void:
	_grab_over = true


## Starts `a` now, skipping the choice (scenarios and debug).
func force_attack(a: AttackStats) -> void:
	_begin(a)


## Ends the active window early (a charge that stopped).
func end_attack() -> void:
	if state == State.ATTACK:
		combo_left = 0
		_enter(State.RECOVER)


func update(delta: float, sense: Sense) -> void:
	state_time += delta
	_clock += delta
	gap = maxf(gap - delta, 0.0)
	for id: StringName in cooldowns:
		cooldowns[id] = maxf(float(cooldowns[id]) - delta, 0.0)
	if sense.band == AttackStats.Band.FAR:
		pressure = minf(pressure + stats.pressure_rise * delta, 1.0)
	else:
		pressure = maxf(pressure - stats.pressure_decay * delta, 0.0)
	if state == State.DYING:
		return
	if sense.dead:
		_enter(State.DYING)
		return
	if state == State.IDLE:
		return
	if sense.collapsed:
		if state != State.COLLAPSED:
			_interrupt()
			_enter(State.COLLAPSED)
		return
	if sense.staggered and state != State.STAGGERED and state != State.PHASE_TRANSITION:
		_interrupt()
		_enter(State.STAGGERED)
		return
	match state:
		State.ROAR_INTRO:
			if state_time >= stats.intro_time:
				_enter(State.REPOSITION)
		State.STAGGERED, State.COLLAPSED:
			if not sense.staggered:
				_enter(State.REPOSITION)
		State.PHASE_TRANSITION:
			if state_time >= stats.transition_time:
				_enter(State.REPOSITION)
		State.REPOSITION:
			_reposition(delta, sense)
		State.TELEGRAPH:
			if state_time >= windup_time():
				_enter(State.ATTACK)
		State.ATTACK:
			if state_time >= current.active:
				_next_hit_or_recover()
		State.GRABBING:
			if _grab_over or state_time >= current.struggle_time + 1.0:
				_enter(State.RECOVER)
		State.RECOVER:
			if state_time >= recovery_time():
				gap = attack_interval()
				current = null
				_enter(State.REPOSITION)


## Phase changes happen between attacks, one phase at a time; then the
## planned attack starts once its band is reached and the pause is over.
func _reposition(delta: float, sense: Sense) -> void:
	if maxi(phase_for_health(sense.health, stats.phase_thresholds), _forced_phase) > phase:
		phase += 1
		planned = null
		_enter(State.PHASE_TRANSITION)
		return
	_plan_age += delta
	if planned == null or not is_available(planned, sense) or _plan_age >= stats.replan_time:
		planned = choose(sense)
		_plan_age = 0.0
	if planned and gap <= 0.0 and (planned.bands & sense.band) != 0 and sense.distance <= _engage_range():
		_begin(planned)


## A hunted monster kilometres off walks in first: nothing starts farther
## than its longest attack reaches (a fifth more).
func _engage_range() -> float:
	var r: float = 0.0
	for a: AttackStats in stats.attacks:
		r = maxf(r, a.reach)
	return r * 1.2


func _begin(a: AttackStats) -> void:
	current = a
	planned = null
	cooldowns[a.id] = a.cooldown
	_prev_used = float(_last_used.get(a.id, -1.0))
	_last_used[a.id] = _clock
	recent.append(a.id)
	while recent.size() > stats.variety_memory:
		recent.pop_front()
	combo_left = a.combo_hits - 1 if a.combo_hits > 1 and phase >= a.combo_min_phase else 0
	in_combo = false
	_enter(State.TELEGRAPH)


## A windup cut short by a stagger does not count as used: its cooldown
## and variety memory are refunded.
func _interrupt() -> void:
	if state == State.TELEGRAPH and not in_combo and current:
		cooldowns[current.id] = 0.0
		recent.pop_back()
		if _prev_used < 0.0:
			_last_used.erase(current.id)
		else:
			_last_used[current.id] = _prev_used
	current = null
	combo_left = 0


func _next_hit_or_recover() -> void:
	if combo_left > 0:
		combo_left -= 1
		in_combo = true
		_enter(State.TELEGRAPH)
	else:
		_enter(State.RECOVER)


func _enter(s: int) -> void:
	state = s
	state_time = 0.0
	transitions += 1
