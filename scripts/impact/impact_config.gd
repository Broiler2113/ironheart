class_name ImpactConfig
extends Resource
## Global impact budgets, falloff, photosensitivity caps and acoustic settings
## (spec v2.1 4.1, 4.6, 4.7). Stored in data/impact/impact_config.tres.

@export_group("Budgets")
@export var max_trauma_cap: float = 0.0
@export var max_trauma_per_sec: float = 0.0
@export var max_flash_lights: int = 0
## Photosensitivity cap: at most this many high-energy flashes per second (spec 1.9: <= 3).
@export var max_flashes_per_sec: int = 0
@export var max_shake_cap: float = 0.0
@export var default_falloff_range: float = 0.0
@export var facing_bias: float = 0.0
## Shake, flash, flicker, haptics and concussion multiplier under Reduced Effects.
@export var reduced_effects_mult: float = 0.0
## Energy scaling (sqrt of event over profile energy) is clamped to this range.
@export var energy_scale_min: float = 0.0
@export var energy_scale_max: float = 0.0
## Knockback speed (m/s) per unit of a weapon profile's physics_impulse on a struck mech.
@export var impulse_to_speed: float = 0.0

@export_group("Audio")
## Speed-of-sound divisor multiplier (spec 4.6: distance / (343 * delay_scale), default 4).
@export var delay_scale: float = 0.0
@export var max_distance_delay: float = 0.0
@export var duck_recovery_speed: float = 0.0
@export var concussion_cutoff_hz: float = 0.0
@export var contrast_dip_db: float = 0.0
@export var contrast_dip_duration: float = 0.0
