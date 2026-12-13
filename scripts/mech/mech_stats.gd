class_name MechStats
extends Resource
## Mech tuning (data/mech/mech_stats.tres). See docs/TUNING.md.

@export_group("Movement")
@export var walk_speed: float
@export var accel_time: float
@export var decel_time: float
@export var leg_turn_rate_deg: float
@export var gravity: float
@export var stride_length: float
@export var vent_move_mult: float
@export var rubble_move_mult: float
@export var low_building_move_mult: float

@export_group("Torso and head")
@export var torso_yaw_limit_deg: float
@export var torso_pitch_min_deg: float
@export var torso_pitch_max_deg: float
@export var torso_stiffness: float
@export var torso_damping: float
@export var mouse_deg_per_px: float
@export var stick_deg_per_sec: float
@export var head_yaw_limit_deg: float
@export var head_pitch_limit_deg: float
@export var head_return_speed: float

@export_group("Boost")
@export var boost_speed: float
@export var boost_duration: float
@export var boost_fuel_max: float
@export var boost_cost: float
@export var boost_regen: float
@export var boost_regen_delay: float
@export var boost_damaged_regen_mult: float
@export var boost_invuln_window: float
@export var boost_invuln_enabled: bool

@export_group("Camera")
@export var step_bob: float
@export var step_roll_deg: float
@export var breathing_amp: float
@export var boost_fov_kick: float
@export var shake_max_deg: float
@export var shake_max_offset: float
@export var trauma_decay: float
@export var footstep_trauma: float

@export_group("Power")
@export var power_pool: float
@export var preset_transition_time: float
@export var preset_weapons: Vector3
@export var preset_shield: Vector3
@export var preset_mobility: Vector3
@export var preset_balanced: Vector3
@export var fine_step: float

@export_group("Heat")
@export var heat_max: float
@export var heat_dissipation: float
@export var vent_dissipation_mult: float
@export var heat_warning: float
@export var overheat_duration: float
@export var heat_after_overheat: float

@export_group("Shield")
@export var shield_capacity: float
@export var shield_regen: float
@export var shield_regen_delay: float
@export var shield_drain: float
@export var shield_arc_deg: float
@export var shield_melee_absorb: float
@export var shield_break_recharge: float
@export var perfect_block_window: float
@export var shield_radius: float
## EMP duration multiplier when the raised shield faces the source.
@export var shield_emp_mult: float

@export_group("Repair")
@export var repair_duration: float
@export var repair_amount: float

@export_group("City collisions")
@export var low_building_height: float
@export var building_bump_damage: float
@export var building_bump_cell_damage: float
@export var crush_radius: float
