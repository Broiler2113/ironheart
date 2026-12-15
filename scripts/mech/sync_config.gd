class_name SyncConfig
extends Resource
## Tunables for pilot-mech Synchronisation Ratio (spec v2.1 1.8).
## Range 0..150%, starts at 80% each mission (never saved between missions).
## Contains ZERO time-scaling effects.

const PATH: String = "res://data/mech/sync_config.tres"

static var _cache: SyncConfig = null

@export var min_ratio: float = 0.0
@export var max_ratio: float = 150.0
@export var start_ratio: float = 80.0
## Gains.
@export var gain_perfect_block: float = 4.0
@export var gain_perfect_dodge: float = 3.0
@export var gain_weak_hit: float = 1.0
@export var gain_weak_streak_cap: float = 5.0
@export var weak_streak_window: float = 4.0
@export var gain_sever: float = 6.0
@export var gain_kill: float = 8.0
@export var undamaged_interval: float = 10.0
@export var gain_undamaged: float = 2.0
## Losses.
@export var damage_loss_per_100: float = 1.5
@export var damage_loss_cap: float = 12.0
@export var loss_overheat: float = 10.0
@export var loss_system_failure: float = 5.0
@export var idle_range_m: float = 220.0
@export var idle_interval: float = 5.0
@export var loss_idle: float = 1.0
## Thresholds and effects.
@export var low_threshold: float = 60.0
@export var max_aim_latency_sec: float = 0.08
@export var high_threshold: float = 100.0
@export var peak_threshold: float = 120.0
@export var high_damage_bonus: float = 0.05
@export var high_cooldown_bonus: float = 0.05
@export var peak_damage_bonus: float = 0.10
@export var peak_boost_bonus: float = 0.10


static func get_config() -> SyncConfig:
	if _cache == null:
		_cache = load(PATH) as SyncConfig
		if _cache == null:
			_cache = SyncConfig.new()
	return _cache
