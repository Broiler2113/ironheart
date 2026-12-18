class_name EmergencyPower
extends RefCounted
## Emergency power reserve countdown (spec v2.1 1.8).
## Triggers when reactor HP < 30% (5:00 reserve at reduced output) OR overdrive
## is active (8 s reserve). Reaching 0 triggers a 5 s shutdown. Repairing the
## reactor above 30% ends reactor emergency power immediately.

enum Mode { NORMAL, REACTOR_RESERVE, OVERDRIVE_RESERVE, SHUTDOWN }

var cfg: EmergencyPowerConfig = null
var mode: int = Mode.NORMAL
var reserve_left: float = -1.0
var shutdown_left: float = 0.0
var _reactor_reserve_started: bool = false


func configure(p_cfg: EmergencyPowerConfig = null) -> void:
	cfg = p_cfg if p_cfg != null else EmergencyPowerConfig.get_config()
	reset()


func reset() -> void:
	if cfg == null:
		cfg = EmergencyPowerConfig.get_config()
	mode = Mode.NORMAL
	reserve_left = -1.0
	shutdown_left = 0.0
	_reactor_reserve_started = false


func update(delta: float, reactor_fraction: float, overdrive_active: bool, overdrive_left: float) -> void:
	if cfg == null:
		cfg = EmergencyPowerConfig.get_config()
	if mode == Mode.SHUTDOWN:
		shutdown_left = maxf(shutdown_left - delta, 0.0)
		if shutdown_left <= 0.0:
			if reactor_fraction < cfg.reactor_threshold:
				mode = Mode.REACTOR_RESERVE
				reserve_left = cfg.reactor_reserve_sec * 0.25
			else:
				mode = Mode.NORMAL
				reserve_left = -1.0
				_reactor_reserve_started = false
		return

	# Repairing reactor above threshold ends reactor emergency power.
	if reactor_fraction >= cfg.reactor_threshold:
		_reactor_reserve_started = false
		if overdrive_active:
			mode = Mode.OVERDRIVE_RESERVE
			reserve_left = clampf(overdrive_left, 0.0, cfg.overdrive_reserve_sec)
		else:
			mode = Mode.NORMAL
			reserve_left = -1.0
		return

	# Reactor is below 30% HP -> reactor emergency reserve active.
	if not _reactor_reserve_started:
		_reactor_reserve_started = true
		reserve_left = cfg.reactor_reserve_sec
	mode = Mode.REACTOR_RESERVE
	reserve_left = maxf(reserve_left - delta, 0.0)
	if reserve_left <= 0.0:
		mode = Mode.SHUTDOWN
		shutdown_left = cfg.shutdown_duration


func is_active() -> bool:
	return mode != Mode.NORMAL


func is_shutdown() -> bool:
	return mode == Mode.SHUTDOWN


func output_mult() -> float:
	if mode == Mode.SHUTDOWN:
		return 0.0
	if mode == Mode.REACTOR_RESERVE:
		return cfg.reduced_output_mult
	return 1.0


func display_left() -> float:
	if mode == Mode.SHUTDOWN:
		return shutdown_left
	return reserve_left


func formatted_countdown() -> String:
	if mode == Mode.NORMAL:
		return ""
	var t: float = maxf(display_left(), 0.0)
	var mins: int = floori(t / 60.0)
	var secs: int = int(t) % 60
	var tenths: int = int((t - floor(t)) * 10.0)
	return "%02d:%02d.%d" % [mins, secs, tenths]
