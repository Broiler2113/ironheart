class_name MechStats
extends Resource
## Mech tuning (data/mech/mech_stats.tres). See docs/TUNING.md. The mech
## runs on a copy resolved against its loadout (StatResolver), which also
## fills the derived values at the end.

@export_group("Movement")
## Top speed on the legs (cruise) and holding sprint (forward only), m/s.
@export var cruise_speed: float
@export var sprint_speed: float
## Seconds from a standstill to cruise, from cruise to sprint (slower), and
## from cruise to a stop.
@export var accel_time: float
@export var sprint_accel_time: float
@export var decel_time: float
@export var seize_time: float
## Share of the ground acceleration left in the air.
@export var air_control: float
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
## Seconds the torso trails a steady aim turn (spec v2.2 2.4: <= 0.08 for
## baseline builds); heavy builds multiply it by heavy_torso_mult.
@export var torso_response: float
@export var heavy_torso_mult: float
@export var mouse_deg_per_px: float
@export var stick_deg_per_sec: float
@export var head_yaw_limit_deg: float
@export var head_pitch_limit_deg: float
@export var head_return_speed: float
## Panel mode (spec v2 7.3): the head pitches down this far (deg) over
## panel_ease_time s; the stick moves the hand cursor this many screen
## heights a second; a cockpit hit of panel_break_damage breaks a control.
@export var panel_pitch_deg: float
@export var panel_ease_time: float
@export var panel_cursor_speed: float
@export var panel_break_damage: float

@export_group("Boost")
## Dash: burst speed and seconds; charges, each rebuilt in boost_recharge
## seconds (one at a time), slower with damaged legs.
@export var boost_speed: float
@export var boost_duration: float
@export var boost_charges: int
@export var boost_recharge: float
@export var boost_damaged_regen_mult: float
@export var boost_invuln_window: float
@export var boost_invuln_enabled: bool

@export_group("Jump jets")
## Climb speed and how fast thrust reaches it, the most height gained over
## the takeoff point, seconds of thrust in a full tank and seconds to refill
## it on the ground.
@export var jet_climb_speed: float
@export var jet_accel: float
@export var jet_max_height: float
@export var jet_burn_time: float
@export var jet_refill_time: float

@export_group("Slide and air slam")
## Slide: seconds, speed lost per second, how far the torso drops (the
## upper hitboxes and the cockpit go with it), cooldown after it.
@export var slide_time: float
@export var slide_friction: float
@export var slide_drop: float
@export var slide_cooldown: float
## Air slam (slide in the air): dive speed, shockwave radius and damage on
## landing, cooldown.
@export var slam_dive_speed: float
@export var slam_radius: float
@export var slam_damage: float
@export var slam_cooldown: float

@export_group("Camera")
@export var step_bob: float
@export var step_roll_deg: float
@export var breathing_amp: float
@export var boost_fov_kick: float
## Speed lines on the windshield start at this ground speed (m/s) and are
## full at speed_lines_full.
@export var speed_lines_from: float
@export var speed_lines_full: float
@export var shake_max_deg: float
@export var shake_max_offset: float
@export var trauma_decay: float

@export_group("Power")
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

@export_group("Weight and power")
## Spec v2 7.1, 7.5: installed module weight (t) against this capacity sets
## the weight class: Light below light_below of it, Heavy above heavy_above.
@export var weight_capacity: float
@export var light_below: float
@export var heavy_above: float
## Acceleration times and leg turn rate are multiplied by these.
@export var light_accel_mult: float
@export var heavy_accel_mult: float
@export var light_turn_mult: float
@export var heavy_turn_mult: float
## Dash charges gained (Light) or lost (Heavy).
@export var class_boost_charges: int
## Knockback and stun taken are multiplied by these.
@export var light_stagger_mult: float
@export var heavy_stagger_mult: float
## Past the capacity: speed lost = penalty * over * (1 + 10 * over).
@export var overweight_penalty: float
## Total module power draw above this scales every system down.
@export var reactor_output: float

@export_group("Overdrive")
@export var overdrive_duration: float
@export var overdrive_speed_mult: float
@export var overdrive_fire_rate_mult: float
@export var overdrive_dissipation_mult: float
## Heat added when it runs out, as a share of max heat.
@export var meltdown_heat: float
@export var meltdown_duration: float
@export var meltdown_dissipation_mult: float
@export var overdrive_cooldown: float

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
## Flat armor stops at most this share of a hit (after armor_pct), so light
## rapid-fire rounds still wear a mech down.
@export var armor_flat_cap: float
## Acid hits keep burning the component (armor does not help).
@export var acid_burn_dps: float
@export var acid_burn_time: float
## A hit of at least this much damage (before armor) on a limb or the
## torso ruptures a hydraulic line: an oil spray and a splat below.
@export var oil_spray_damage: float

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
## Plowing (PlowRule): from this speed (m/s) the mech smashes through
## buildings up to plow_base_height, plus plow_height_per_speed per m/s over
## it, times 1 + plow_weight_bonus at full weight capacity.
@export var plow_min_speed: float
@export var plow_base_height: float
@export var plow_height_per_speed: float
@export var plow_weight_bonus: float
## Speed lost per cell smashed, never below plow_min_speed_kept of it.
@export var plow_speed_loss_per_cell: float
@export var plow_min_speed_kept: float
## Mech damage per cell smashed.
@export var plow_damage_per_cell: float
@export var plow_damage_max: float
## Height (m) of the path the mech's body clears.
@export var plow_top: float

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
## How fast (m/s) the thrust throws the mech back, out from under the body.
@export var finisher_push: float

@export_group("Support")
## Supports carried into a fight (spec v2 10.1; relics add more).
@export var support_slots: int
## Share of every running support cooldown cut by a sever, a stagger or a
## perfect block.
@export var support_cdr_sever: float
@export var support_cdr_stagger: float
@export var support_cdr_perfect_block: float

@export_group("Module effects")
## Set by modules, affixes, sets and relics (spec v2 9; 0 on the chassis).
## Damage dealt: + damage_bonus, + fire_damage_bonus on fire hits, +
## still_damage_bonus while standing still, + rain_damage_bonus times the
## rain, + last_stand times the structure lost, + reactor_rage times the
## reactor HP lost; weak points take + weak_damage_bonus more.
@export var damage_bonus: float
@export var fire_damage_bonus: float
@export var still_damage_bonus: float
@export var rain_damage_bonus: float
@export var last_stand: float
@export var reactor_rage: float
@export var weak_damage_bonus: float
## Shock aura: damage per second to the monster within aura_radius m.
@export var aura_dps: float
@export var aura_radius: float
## Extra damage of each footstep to the buildings under it.
@export var stomp_damage: float
## Component HP repaired per second (spread over the damaged ones).
@export var repair_regen: float
@export var extra_repair_charges: float
## Fatal hits survived per mission (Phoenix Protocol).
@export var phoenix: float
## Share of fire damage ignored.
@export var fire_resist: float
## Thermal vision (1): sees and locks through smoke, fog and night.
@export var thermal: float
## Lock range added to the weather's (m).
@export var lock_range_bonus: float
## Breaking a monster part refills the dash charges (1).
@export var boost_on_break: float
## Share of storm lightning that strikes the monster instead.
@export var lightning_assist: float
## Chance a fire hit sets the ground alight.
@export var ignite_chance: float
## Missiles carried on top of the racks' (share; consumables).
@export var missile_ammo_bonus: float

# Derived by StatResolver.resolve() (not saved).
var loadout_weight: float = 0.0
## Heat per second from installed modules.
var passive_heat: float = 0.0
var power_draw: float = 0.0
var weight_class: int = 1  ## StatResolver.WeightClass
var stagger_mult: float = 1.0
var power_supply: float = 1.0
## Vision assist tier resolved from equipped head module (-1 = derive from stats).
var sensor_tier: int = -1
