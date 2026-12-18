class_name AttackStats
extends Resource
## One monster attack (data/monster/attacks/*.tres, listed in
## MonsterStats.attacks). Fields an attack's shape does not use stay 0.
## See docs/TUNING.md.

## ARC: a limb sweeps across the front. SWEEP: the tail sweeps around the
## rear. RING: an expanding ground or sound ring. PROJECTILE: arcing spit.
## CHARGE: a straight rush. GRAB: grab, struggle, slam. BEAM: a sweeping
## core beam that buildings block.
enum Shape { ARC, SWEEP, RING, PROJECTILE, CHARGE, GRAB, BEAM }
enum Band { CLOSE = 1, MID = 2, FAR = 4 }

@export var id: StringName
@export var display_name: String = ""
@export var shape: Shape
## Body animation the AI plays: swipe, tail, stomp, spit, charge, roar,
## grab, thrash, beam.
@export var pose: StringName
@export var min_phase: int
@export var max_phase: int
## Base selection weight.
@export var weight: float
## Distance bands the attack can start from.
@export_flags("Close", "Mid", "Far") var bands: int
## Part condition (MonsterBrain.Sense.conditions): "" none, arm, tail, jaw,
## arm_lost, jaw_broken, core_open.
@export var requires: StringName

@export_group("Timing")
@export var windup: float
@export var active: float
@export var recovery: float
@export var cooldown: float
## Turn rate toward the mech while winding up (degrees per second).
@export var tracking_deg: float
## Hits in a row (a combo) from combo_min_phase on; 0 or 1 = single hit.
@export var combo_hits: int
@export var combo_min_phase: int

@export_group("Hit")
@export var damage: float
@export var damage_type: DamageInfo.Type
## Reach (m): arc, sweep and grab radius, ring end radius, charge length,
## spit and beam range.
@export var reach: float
## Arc swept (degrees): swipes, sweeps, the grab cone, the beam sweep.
@export var arc_deg: float
## Ring expansion, spit or charge speed (m/s).
@export var speed: float
## Push on the mech (m/s).
@export var knockback: float
## Seconds the mech loses control when hit.
@export var mech_stagger: float
## Screen and weapon blackout when it connects (roar).
@export var emp_time: float
## Damage to a building in the way (charge impact, beam per second).
@export var building_damage: float
## PROJECTILE: more than 1 makes it a brood swarm, homing missiles from the
## back (turning at tracking_deg per second; no acid pools).
@export var projectiles: int
## Boosting through the hit avoids it (stomp shockwave, tail sweep).
@export var dodge_by_boost: bool
## Explicit armor check (spec v2 11.3): cover or the shield is the answer,
## so AttackValidator does not ask for a dodge (the core beam).
@export var armor_check: bool

@export_group("Selection")
## Favoured when the mech is beside or behind the monster.
@export var prefers_flank: bool
## Favoured as the pressure meter rises (player camping at range).
@export var gap_closer: bool

@export_group("Grab")
## Seconds the mech is held before the slam.
@export var struggle_time: float
## Struggle meter gained per boost press (1 = free).
@export var struggle_step: float
## Struggle meter lost per second.
@export var struggle_drain: float
## Damage to the grabbing arm when the mech breaks free.
@export var escape_damage: float

@export_group("Acid pool")
@export var pool_radius: float
@export var pool_time: float
@export var pool_dps: float
## Acid pools melt building cells and props at this rate.
@export var pool_building_dps: float

@export_group("Telegraph")
@export var telegraph_fx: StringName
@export var telegraph_sfx: StringName


func label() -> String:
	return display_name if display_name != "" else String(id).to_upper().replace("_", " ")
