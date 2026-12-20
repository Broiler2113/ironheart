class_name PilotProfile
extends Resource
## Enemy mech pilot AI skill profile by tier (spec v2.1 3.4).
## Enforces fairness constraints: minimum reaction_time floor (0.25 s),
## bounded aim error by tier and distance, and telegraphed dangerous actions.

enum Tier { ROOKIE = 0, REGULAR = 1, VETERAN = 2, ACE = 3, RIVAL = 4 }

const MIN_REACTION_FLOOR: float = 0.25
const FIRE_CYCLE: float = 3.0

@export var tier: int = Tier.ROOKIE
@export var id: StringName = &"rookie"
@export var display_name: String = "Rookie"
## Minimum reaction delay (s) before reacting to fire or dodging; never < 0.25 s.
@export var reaction_time: float = 0.55
## Base angular aim scatter (degrees) at medium range.
@export var aim_error_deg: float = 4.5
## Hard fairness lower bound on angular aim scatter (degrees).
@export var min_aim_error_deg: float = 1.6
## Target velocity lead accuracy (0..1).
@export var lead_skill: float = 0.35
## Preference for closing range and pressing fire (0..1).
@export var aggression: float = 0.45
## Trigger discipline: share of every FIRE_CYCLE seconds the pilot holds
## the trigger on its normal weapons (telegraphed shots aside).
@export var fire_duty: float = 0.0
## Willingness to hold position under heavy damage (0..1).
@export var courage: float = 0.45
## Propensity to dash/jump away from telegraphed fire (0..1).
@export var evade_skill: float = 0.25
## Squad flanking and focus-fire coordination weight (0..1).
@export var coordination: float = 0.25
## Tendency to seek building cover while reloading or damaged (0..1).
@export var cover_use: float = 0.3
## Frequency of boost/jump/shield/overdrive ability usage (0..1).
@export var ability_use: float = 0.25
## Veteran/Ace non-Rival pilots eject at low structure; Rival never ejects.
@export var can_eject: bool = false
@export var eject_structure_frac: float = 0.18
## Veteran+ may call at most 1 telegraphed support action per fight.
@export var can_use_support: bool = false
## Mandatory telegraph duration (s) before missile salvo, sniper shot, or heavy charge.
@export var telegraph_duration: float = 1.2
## Base defeat module drop chance (spec v2.1 3.7).
@export var drop_chance: float = 0.08


## Effective reaction delay respecting the hard 0.25 s fairness floor.
func effective_reaction_time() -> float:
	return maxf(reaction_time, MIN_REACTION_FLOOR)


## Fair angular aim error (degrees) scaled by tier and distance (m):
## closer shots tighten slightly toward min_aim_error_deg, long range widens.
func effective_aim_error_deg(dist_m: float) -> float:
	var dist_scale: float = clampf(dist_m / 180.0, 0.75, 1.85)
	return maxf(aim_error_deg * dist_scale, maxf(min_aim_error_deg, 0.65))
