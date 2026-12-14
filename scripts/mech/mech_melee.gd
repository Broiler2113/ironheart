class_name MechMelee
extends RefCounted
## Arm melee timing, pure logic. A melee press throws a punch, alternating
## arms (left jab first) and chaining up to `punch.combo_hits` punches, the
## last one heavier; a press during a punch is buffered and cuts its
## recovery short. A bunker press drives the pile bunker of `bunker_arm`
## (the arm carrying a plasma bunker) once the arms are free. The latest press wins the buffer. update() returns the move
## whose hit lands this frame; arm_ext() and spike_out() drive the arms.

enum Move { NONE, PUNCH, BUNKER }
enum Phase { IDLE, WINDUP, ACTIVE, RECOVER }

const LEFT: int = -1
const RIGHT: int = 1
## Share of the windup spent drawing the arm back; the rest is the thrust,
## so the hit lands at full extension.
const DRAW_SHARE: float = 0.65

var punch: WeaponStats
var bunker: WeaponStats
var move: int = Move.NONE
var phase: int = Phase.IDLE
var side: int = 0  ## arm of the current move, LEFT or RIGHT
var combo: int = 0  ## punches thrown in the current chain
var timer: float = 0.0  ## seconds in the current phase
var bunker_cooldown: float = 0.0
var bunker_arm: int = LEFT
var chain_cooldown: float = 0.0

var _queued: int = Move.NONE
var _idle: float = 0.0
var _next_side: int = LEFT
## The arm a chained punch cut short, still easing back to guard.
var _prev_side: int = 0
var _prev_t: float = 0.0


func _init(punch_stats: WeaponStats, bunker_stats: WeaponStats) -> void:
	punch = punch_stats
	bunker = bunker_stats


## punch_pressed / bunker_pressed: that button went down this frame.
## left_ok / right_ok: that arm can strike. Returns the move that hits now.
func update(delta: float, punch_pressed: bool, bunker_pressed: bool, left_ok: bool, right_ok: bool) -> int:
	bunker_cooldown = maxf(bunker_cooldown - delta, 0.0)
	chain_cooldown = maxf(chain_cooldown - delta, 0.0)
	if bunker_pressed:
		_queued = Move.BUNKER
	elif punch_pressed:
		_queued = Move.PUNCH
	timer += delta
	_prev_t += delta
	if _prev_t >= punch.recovery:
		_prev_side = 0
	var hit: int = Move.NONE
	match phase:
		Phase.IDLE:
			_idle += delta
			if _idle > punch.combo_window:
				combo = 0
				_next_side = LEFT
			_start(left_ok, right_ok)
		Phase.WINDUP:
			if timer >= stats().windup:
				_set_phase(Phase.ACTIVE)
				hit = move
		Phase.ACTIVE:
			if timer >= stats().active:
				_set_phase(Phase.RECOVER)
		Phase.RECOVER:
			if _queued == Move.PUNCH and move == Move.PUNCH and combo < punch.combo_hits:
				var was: int = side
				var t: float = timer
				_start(left_ok, right_ok)
				if phase == Phase.WINDUP and side != was:
					_prev_side = was
					_prev_t = t
			elif timer >= stats().recovery:
				_finish()
				_start(left_ok, right_ok)
	return hit


func stats() -> WeaponStats:
	return bunker if move == Move.BUNKER else punch


## The punch in progress closes the chain.
func heavy() -> bool:
	return move == Move.PUNCH and combo >= punch.combo_hits


func damage_mult() -> float:
	return punch.combo_finisher_mult if heavy() else 1.0


## The arm is punching or driving the bunker (its weapon holds fire).
func busy(arm: int) -> bool:
	return move != Move.NONE and side == arm


func bunker_ready() -> bool:
	return bunker_cooldown <= 0.0 and move != Move.BUNKER


## -1 drawn back, 0 guard, 1 fully extended.
func arm_ext(arm: int) -> float:
	if arm == _prev_side and arm != side:
		return 1.0 - smoothstep(0.0, 1.0, _prev_t / maxf(punch.recovery, 0.001))
	if move == Move.NONE or arm != side:
		return 0.0
	var st: WeaponStats = stats()
	match phase:
		Phase.WINDUP:
			var t: float = minf(timer / maxf(st.windup, 0.001), 1.0)
			if t < DRAW_SHARE:
				return -smoothstep(0.0, 1.0, t / DRAW_SHARE)
			return lerpf(-1.0, 1.0, (t - DRAW_SHARE) / (1.0 - DRAW_SHARE))
		Phase.ACTIVE:
			return 1.0
		Phase.RECOVER:
			return 1.0 - smoothstep(0.0, 1.0, timer / maxf(st.recovery, 0.001))
	return 0.0


## Bunker stake: -0.5 loaded back, 0 rest, 1 driven out.
func spike_out() -> float:
	if move != Move.BUNKER:
		return 0.0
	match phase:
		Phase.WINDUP:
			return -0.5 * minf(timer / maxf(bunker.windup, 0.001), 1.0)
		Phase.ACTIVE:
			return 1.0
		Phase.RECOVER:
			return 1.0 - smoothstep(0.4, 1.0, timer / maxf(bunker.recovery, 0.001))
	return 0.0


func _start(left_ok: bool, right_ok: bool) -> void:
	var q: int = _queued
	_queued = Move.NONE
	if q == Move.BUNKER and _arm_ok(bunker_arm, left_ok, right_ok) and bunker_cooldown <= 0.0:
		move = Move.BUNKER
		side = bunker_arm
		combo = 0
		_next_side = LEFT
		_set_phase(Phase.WINDUP)
	elif q == Move.PUNCH and chain_cooldown <= 0.0:
		var s: int = _next_side if _arm_ok(_next_side, left_ok, right_ok) else -_next_side
		if not _arm_ok(s, left_ok, right_ok):
			return
		move = Move.PUNCH
		side = s
		combo += 1
		_next_side = -s
		_set_phase(Phase.WINDUP)


func _finish() -> void:
	if move == Move.BUNKER:
		bunker_cooldown = bunker.cooldown
	elif combo >= punch.combo_hits:
		chain_cooldown = punch.cooldown
		combo = 0
		_next_side = LEFT
	move = Move.NONE
	_idle = 0.0
	_set_phase(Phase.IDLE)


func _set_phase(p: int) -> void:
	phase = p
	timer = 0.0


static func _arm_ok(arm: int, left_ok: bool, right_ok: bool) -> bool:
	return left_ok if arm == LEFT else right_ok
