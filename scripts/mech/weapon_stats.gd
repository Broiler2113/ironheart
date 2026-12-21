class_name WeaponStats
extends Resource
## Weapon tuning (data/mech/weapon_stats_*.tres). One class for all weapons;
## fields a weapon does not use stay 0. See docs/TUNING.md. Arm weapons
## (spec v2 9.4) pick a trigger `behavior` and an `alt` fire; ArmWeapon runs
## them.

## AUTO: fires while held at fire_rate (barrels spin up first if spin_up >
## 0; the cone grows). BURST: burst_count rounds per pull, fire_rate bursts
## a second. SHOTGUN: pellets per blast, magazine blasts, then a reload.
## CHARGE: hold to charge, release to fire.
enum Behavior { NONE, AUTO, BURST, SHOTGUN, CHARGE }
## FOCUS: a press fires alt_count tight rounds. ZOOM: held, narrows the
## view and the cone. AIRBURST: a press fires a shell that bursts at the
## aim distance. SLUG: a press fires one slug. BUNKER: a press drives the
## pile bunker (alt_stats).
enum Alt { NONE, FOCUS, ZOOM, AIRBURST, SLUG, BUNKER }

@export var id: StringName
@export var damage: float
@export var damage_type: DamageInfo.Type
@export var poise: float
@export var building_mult: float
@export var sever_mult: float
@export var heat_per_shot: float

@export_group("Module")
## Loadout cost (spec v2 7.5): tonnes against the chassis capacity, power
## against the reactor output.
@export var weight: float
@export var power_draw: float
## Camera kick per shot (degrees of pitch; trauma follows it).
@export var recoil_deg: float
@export var behavior: Behavior
@export var projectile_kind: ProjectileManager.Kind

@export_group("Projectile")
## Share of the target's armor ignored (armor-piercing).
@export var pierce: float
## Drop (m/s²) for lobbed rounds.
@export var projectile_gravity: float
## Every nth_shot-th round deals nth_mult times the damage (0: none).
@export var nth_shot: int
@export var nth_mult: float
@export var projectile_speed: float
## Sphere radius of the shot's precise test near a target (m, spec v2.2 2.5).
@export var projectile_radius: float
@export var max_range: float
@export var blast_radius: float

@export_group("Rate and spread")
## Rounds a second (AUTO), bursts a second (BURST), blasts a second
## (SHOTGUN).
@export var fire_rate: float
@export var spin_up: float
@export var spread_min_deg: float
@export var spread_max_deg: float
@export var spread_growth_deg: float
@export var spread_recovery_deg: float

@export_group("Burst and shotgun")
@export var burst_count: int
@export var burst_interval: float
@export var pellets: int
@export var magazine: int
@export var reload_time: float

@export_group("Alt fire")
@export var alt: Alt
## Rounds a FOCUS press fires.
@export var alt_count: int
@export var alt_damage_mult: float
@export var alt_spread_mult: float
@export var alt_heat_mult: float
## AIRBURST blast radius (m).
@export var alt_blast_radius: float
## ZOOM: field of view multiplier while held.
@export var zoom_fov_mult: float
## BUNKER: the pile bunker's stats.
@export var alt_stats: WeaponStats

@export_group("Missiles")
@export var ammo_max: int
@export var ammo_regen_time: float
@export var salvo_min: int
@export var salvo_max: int
@export var salvo_grow_time: float
@export var lock_time: float
@export var lock_cone_deg: float
@export var homing_turn_rate: float
@export var launch_interval: float

@export_group("Charge")
@export var charge_time: float
@export var min_charge: float
@export var cooldown: float

@export_group("Melee")
@export var windup: float
## Hit window after the windup, then the recovery before the arm is free.
@export var active: float
@export var recovery: float
@export var reach: float
@export var staggered_mult: float
@export var grabbed_mult: float
## Punches: chain length, seconds after a punch to continue the chain, and
## damage/poise multiplier of the chain's last punch.
@export var combo_hits: int
@export var combo_window: float
@export var combo_finisher_mult: float
