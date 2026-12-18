class_name SyncSystem
extends RefCounted
## Pilot-mech synchronisation ratio (spec v2.1 1.8).
## Pure per-mission state (0..150%, starts 80%). No time-scaling effects.

var cfg: SyncConfig = null
var ratio: float = 80.0

var _undamaged_t: float = 0.0
var _idle_t: float = 0.0
var _streak_t: float = 0.0
var _streak_earned: float = 0.0


func configure(p_cfg: SyncConfig = null) -> void:
	cfg = p_cfg if p_cfg != null else SyncConfig.get_config()
	reset()


func reset() -> void:
	if cfg == null:
		cfg = SyncConfig.get_config()
	ratio = cfg.start_ratio
	_undamaged_t = 0.0
	_idle_t = 0.0
	_streak_t = 0.0
	_streak_earned = 0.0


func _add(delta_val: float) -> void:
	if cfg == null:
		cfg = SyncConfig.get_config()
	ratio = clampf(ratio + delta_val, cfg.min_ratio, cfg.max_ratio)


func on_perfect_block() -> void:
	_idle_t = 0.0
	_add(cfg.gain_perfect_block)


func on_perfect_dodge() -> void:
	_idle_t = 0.0
	_add(cfg.gain_perfect_dodge)


func on_weak_point_hit() -> void:
	_idle_t = 0.0
	_streak_t = cfg.weak_streak_window
	if _streak_earned < cfg.gain_weak_streak_cap:
		var step: float = minf(cfg.gain_weak_hit, cfg.gain_weak_streak_cap - _streak_earned)
		_streak_earned += step
		_add(step)


func on_sever() -> void:
	_idle_t = 0.0
	_add(cfg.gain_sever)


func on_kill() -> void:
	_idle_t = 0.0
	_add(cfg.gain_kill)


func on_damage(amount: float) -> void:
	if amount <= 0.0:
		return
	_undamaged_t = 0.0
	var loss: float = minf((amount / 100.0) * cfg.damage_loss_per_100, cfg.damage_loss_cap)
	_add(-loss)


func on_overheat() -> void:
	_add(-cfg.loss_overheat)


func on_system_failure() -> void:
	_add(-cfg.loss_system_failure)


func on_combat_action() -> void:
	_idle_t = 0.0


func update(delta: float, in_fight: bool, target_dist: float, firing: bool) -> void:
	if cfg == null:
		cfg = SyncConfig.get_config()
	if _streak_t > 0.0:
		_streak_t = maxf(_streak_t - delta, 0.0)
		if _streak_t <= 0.0:
			_streak_earned = 0.0
	if not in_fight:
		return
	_undamaged_t += delta
	if _undamaged_t >= cfg.undamaged_interval:
		_undamaged_t -= cfg.undamaged_interval
		_add(cfg.gain_undamaged)
	if firing or target_dist < cfg.idle_range_m:
		_idle_t = 0.0
	else:
		_idle_t += delta
		if _idle_t >= cfg.idle_interval:
			_idle_t -= cfg.idle_interval
			_add(-cfg.loss_idle)


## Input smoothing aim latency (0..0.08 s) below 60% sync.
func aim_latency_sec() -> float:
	if ratio >= cfg.low_threshold:
		return 0.0
	var t: float = clampf((cfg.low_threshold - ratio) / maxf(cfg.low_threshold, 1.0), 0.0, 1.0)
	return t * cfg.max_aim_latency_sec


## Diegetic HUD glitch severity (0..0.38) below 60% sync.
func hud_glitch_strength() -> float:
	if ratio >= cfg.low_threshold:
		return 0.0
	return clampf((cfg.low_threshold - ratio) / maxf(cfg.low_threshold, 1.0), 0.0, 1.0) * 0.38


## Weapon damage multiplier: 1.0 (<100%), 1.05 (100..120%), 1.10 (>120%).
func damage_mult() -> float:
	if ratio > cfg.peak_threshold:
		return 1.0 + cfg.peak_damage_bonus
	if ratio >= cfg.high_threshold:
		return 1.0 + cfg.high_damage_bonus
	return 1.0


## Weapon/ability cooldown recovery rate multiplier (>= 100%).
func cooldown_mult() -> float:
	if ratio >= cfg.high_threshold:
		return 1.0 + cfg.high_cooldown_bonus
	return 1.0


## Boost recharge rate multiplier (> 120%).
func boost_recharge_mult() -> float:
	if ratio > cfg.peak_threshold:
		return 1.0 + cfg.peak_boost_bonus
	return 1.0


func hud_glow() -> bool:
	return ratio > cfg.peak_threshold
