class_name MonsterStats
extends Resource
## Monster tuning (data/monster/monster_stats.tres). Parts are listed in
## target-cycling order. See docs/TUNING.md.

@export var parts: Array[MonsterPartStats] = []
## The moveset (data/monster/attacks/*.tres).
@export var attacks: Array[AttackStats] = []

@export_group("Damage")
## Share of a hit that always gets through armor.
@export var min_damage_share: float
## Core damage multiplier while all four back plates are intact; rises
## linearly to 1 as plates break.
@export var core_protected_mult: float
## Core multiplier once exposed (all plates broken, or the final phase).
@export var core_exposed_mult: float
## Eyes (head weak-point zone) multiplier.
@export var eye_mult: float
## Hide hits on the torso go to the core at this multiplier.
@export var torso_mult: float
## Missiles locked on a back plate climb this many metres per metre of
## ground distance before diving onto it (ProjectileManager top attack).
@export var plate_missile_climb: float

@export_group("Poise")
@export var poise_threshold: float
## Poise lost per second once no poise damage arrived for poise_recovery_delay.
@export var poise_recovery: float
@export var poise_recovery_delay: float
@export var stagger_time: float
## Stagger when a part is severed or the head breaks.
@export var sever_stagger_time: float
## Poise threshold multiplier once the tail is gone (worse balance).
@export var tailless_poise_mult: float

@export_group("Legs")
@export var collapse_time: float
## HP fraction a broken leg regrows to when the monster gets up.
@export var leg_restore_after_collapse: float
## Fraction of max HP regrown per second after leg_regen_delay without damage.
@export var leg_regen_rate: float
@export var leg_regen_delay: float
## Regrowth stops at this fraction.
@export var leg_regen_cap: float
## Below this fraction a leg limps.
@export var limp_threshold: float
## Seconds the monster stays down when a final-phase hit takes the core to its
## floor: the window for the finisher.
@export var finisher_window: float

@export_group("Phases")
## Overall health below which phases 2, 3 (and 4) start. Two thresholds
## make the spec's 3-phase template, three an apex fight; the last phase
## opens the core for the finisher.
@export var phase_thresholds: PackedFloat32Array

@export_group("Interception")
## Supports' aircraft and drones within this range (m) get one roll of
## intercept_chance to be spat down; the spit lands intercept_time later.
@export var intercept_range: float
@export var intercept_chance: float
@export var intercept_time: float

@export_group("Adaptation")
## Seconds of damage history the adaptation looks at.
@export var adapt_window: float
## A category's share of that damage above which resistance to it builds.
@export var adapt_threshold: float
## Resistance gained per second at a share of 1 (scaled down to 0 at the threshold).
@export var adapt_build: float
## Resistance lost per second while the share is at or under the threshold.
@export var adapt_decay: float
## Damage cut in a fully adapted category (none before the meter is full).
@export var adapt_cap: float
## Window damage needed before anything adapts.
@export var adapt_min_damage: float
## Meter levels (fractions of the cap) that play the adaptation cue.
@export var adapt_cues: PackedFloat32Array

@export_group("Movement")
@export var walk_speed: float
@export var turn_rate_deg: float
## Speed and turn multiplier while limping.
@export var limp_speed_mult: float
## Length of the obstacle-avoidance rays.
@export var avoid_distance: float
## How far above its feet (m) blows, grabs, charges and ground waves reach
## the mech's feet. Higher, the mech is out of reach: only ranged attacks
## and the EMP roar can be chosen, or, when it stands on a building, the
## monster goes for that building to bring it down.
@export var reach_height: float
## Body crush while moving: sphere radius, heights up the body and distance
## ahead, and damage per 0.1 s walking and charging.
@export var crush_radius: float
@export var crush_heights: PackedFloat32Array
@export var crush_ahead: float
@export var walk_crush_damage: float
@export var charge_crush_damage: float

@export_group("AI")
## Mech distance (m) below which it is in the close band, then mid, then far.
@export var band_close: float
@export var band_mid: float
@export var intro_time: float
@export var transition_time: float
## Phase 2 set piece: the nearest standing building within this range (m)
## takes this much damage at the start of the transition.
@export var transition_smash_range: float
@export var transition_smash_damage: float
## Pause between attacks, per phase.
@export var attack_interval: PackedFloat32Array
## Windup and recovery speed-up, per phase.
@export var attack_speed: PackedFloat32Array
## Windup multiplier for the follow-up hits of a combo.
@export var combo_windup_mult: float
## Seconds before an attack the monster cannot get in range for is re-picked.
@export var replan_time: float
## Selection weight multiplier for attacks usable from the current band.
@export var in_band_weight: float
## How many recent attacks the variety memory holds.
@export var variety_memory: int
## Weight multiplier per repeat of an attack in the variety memory.
@export var variety_penalty: float
## An attack unused for this long gets the full staleness bonus...
@export var stale_time: float
## ...which multiplies its weight by 1 + this (the monster cycles its moveset).
@export var stale_weight: float
## Weight multiplier for an attack not used yet this fight, so new moves
## (phase unlocks, part-loss variants) are shown soon after they unlock.
@export var novelty_weight: float
## The mech is flanking when more than this far off the monster's nose.
@export var flank_angle_deg: float
@export var flank_weight: float
## Grab weight multiplier while the mech is stunned.
@export var stunned_grab_weight: float
## Pressure gained per second while the mech stays in the far band.
@export var pressure_rise: float
@export var pressure_decay: float
## Attack interval multiplier at full pressure.
@export var pressure_interval_mult: float
## Gap-closer weight grows by this times the pressure.
@export var pressure_gap_weight: float
## Stagger when a charge slams into a tall building.
@export var charge_stun_time: float
## Telegraph tracking multiplier once the head is broken.
@export var broken_head_tracking_mult: float

@export_group("Gore and death")
## Damage that gives a scale-1 hit puff (scale grows with the square root).
@export var gore_ref_damage: float
## Hits from this much damage add bone shards, a spray and a ground splat.
@export var gore_heavy_damage: float
## Parts below this HP fraction ooze from their wounds.
@export var ooze_below: float
@export var ooze_interval: float
## While any part oozes, a ground pool spreads under the monster this often.
@export var pool_interval: float
@export var pool_size: float
@export var pool_grow_time: float
@export var sever_pool_size: float
## Death: wounds burst open one by one, then the body topples sideways.
@export var death_bursts: int
@export var death_burst_interval: float
@export var death_fall_start: float
@export var death_fall_time: float
## Crush damage to buildings and props along the fall line when it lands.
@export var death_crush_damage: float
@export var death_crush_radius: float
@export var death_pool_size: float


# Set by MonsterGenerator (spec v2 M17); the hand-made monster keeps these.
# Not saved: a run regenerates its monster from the seed.
var display_name: String = ""
var plan: BodyPlan.Style = BodyPlan.Style.BIPED
var size_class: StringName = &""
## Uniform scale of the body (1 = 60 m) and the radius the AI keeps to.
var body_scale: float = 1.0
var body_radius: float = 9.0
## Hide hue (0 = the hand-made colours).
var skin_hue: float = 0.0
## The ApexDef id of a hand-authored apex monster ("" otherwise).
var apex: StringName = &""
## Flyers: hover height (m) between ground attacks (0 = walks).
var fly_height: float = 0.0
## Part id -> shown name; part slot -> model scale (PartVariant.look_scale).
var part_names: Dictionary = {}
var part_scale: Dictionary = {}
var abilities: Array[StringName] = []
var traits: Array[StringName] = []
## Part variant names, weaknesses and behaviour, for the scouting intel.
var part_types: PackedStringArray = []
var weak_points: PackedStringArray = []
var profile: String = ""
## SizeClass sidestep (0 = never).
var evade_interval: float = 0.0
var evade_speed: float = 0.0
var evade_time: float = 0.0


func part_name(id: StringName) -> String:
	return String(part_names.get(id, String(id).replace("_", " "))).to_upper()


## The last phase: the core opens and only the finisher kills.
func final_phase() -> int:
	return phase_thresholds.size() + 1
