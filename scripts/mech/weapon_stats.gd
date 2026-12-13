class_name WeaponStats
extends Resource
## Weapon tuning (data/mech/weapon_stats_*.tres). One class for all weapons;
## fields a weapon does not use stay 0. See docs/TUNING.md.

@export var id: StringName
@export var damage: float
@export var damage_type: DamageInfo.Type
@export var poise: float
@export var building_mult: float
@export var sever_mult: float
@export var heat_per_shot: float

@export_group("Projectile")
@export var projectile_speed: float
@export var max_range: float
@export var blast_radius: float

@export_group("Rotary")
@export var fire_rate: float
@export var spin_up: float
@export var spread_min_deg: float
@export var spread_max_deg: float
@export var spread_growth_deg: float
@export var spread_recovery_deg: float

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
## Pile bunker: seconds the melee button is held before it drives the bunker
## instead of punching.
@export var hold_time: float
