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

@export_group("Damage")
## Components with HP and armor (spec 7.3); ids match the mech hitboxes.
@export var components: Array[MechComponentStats]
## Total structure: every hit that gets through armor drains it too; at 0
## the fight is lost.
@export var structure_max: float
## Component effects start below this HP fraction and peak at 0 HP.
@export var damaged_threshold: float
## Arm weapon spread multiplier at 0 HP.
@export var arm_spread_mult: float
## Walk and turn speed multiplier with the legs about to fail.
@export var legs_move_mult: float
## Walk and turn speed multiplier with the legs destroyed (no boost either).
@export var legs_crawl_mult: float
## Footstep shake multiplier at 0 leg HP.
@export var legs_shake_mult: float
## Lock-on time multiplier at 0 sensor HP.
@export var sensor_lock_mult: float
## Power pool and heat dissipation multipliers at 0 reactor HP.
@export var reactor_pool_mult: float
@export var reactor_heat_mult: float
## Torso destroyed: chance a torso hit crits the exposed reactor, and the
## crit damage multiplier.
@export var exposed_crit_chance: float
@export var exposed_crit_mult: float
## Armor lost per point of acid damage (1 = all of the component's armor).
@export var acid_corrode: float
## Acid hits keep burning the component (armor does not help).
@export var acid_burn_dps: float
@export var acid_burn_time: float

@export_group("Repair")
@export var repair_duration: float
## Share of the component's max HP one repair restores.
@export var repair_amount: float
## A repair never takes a component (or the structure) past this fraction.
@export var repair_cap: float

@export_group("City collisions")
## Buildings lower than this don't block the mech: it wades through them.
@export var low_building_height: float
## Structure damage to the mech from walking into a tall building.
@export var building_bump_damage: float
## Damage to the cells the mech bumps, wades through or steps on.
@export var building_bump_cell_damage: float
## Radius of the wading/crushing spheres (footsteps use 60%).
@export var crush_radius: float
## Speed into a wall (m/s) that counts as a bump, and seconds between bumps.
@export var bump_speed: float
@export var bump_cooldown: float

@export_group("Grapple and finisher")
## A downed monster's targeted limb, jaw or leg within this distance of the
## cockpit can be grappled (and the core finished).
@export var grapple_range: float
## Struggle progress per alternating melee/bunker press, decay per second,
## and the seconds before the grip slips.
@export var grapple_gain: float
@export var grapple_decay: float
@export var grapple_time_limit: float
## Finisher stages: the torso locks onto the core, the bunker charges, then
## the thrust; the mech holds still for the recover time after it.
@export var finisher_lock_time: float
@export var finisher_charge_time: float
@export var finisher_recover_time: float
