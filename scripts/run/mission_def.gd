class_name MissionDef
extends Resource
## A mission type (spec v2 5.4): a Hunt, or a Contract's objective and its
## numbers. The site (the plant to defend, the convoys' gathering point, the
## landmark) is a point in the arena. See docs/TUNING.md.

enum Kind { HUNT, DEFEND, EVACUATION, INTERCEPT, SURVIVE, DUEL, SKIRMISH, RAID_DEFENCE }

@export var id: StringName
@export var kind: Kind
@export var display_name: String
@export var description: String
## Weight among the contracts (a Hunt is its own node type).
@export var weight: float
@export var site: Vector3
## The monster within this of the site wrecks it (Defend), stalls the
## convoys (Evacuation) or has reached the landmark (Intercept).
@export var radius: float
## Defend / Raid Defence: the site's HP, and what hostiles within radius take
## off it each second.
@export var site_hp: float
@export var site_dps: float
## Hostiles head for the site while the mech is farther than this (0:
## only fight the mech).
@export var engage_range: float
## Evacuation: seconds of convoys; Survive: seconds to extraction.
@export var duration: float
## Evacuation: seconds the monster may stall the convoys before it fails.
@export var overrun_time: float
## Divides the monster's attack interval (Survive: relentless); 0 = 1.
@export var aggression: float
## Bonus objectives this mission can roll (MissionObjective.BONUS_TEXT).
@export var bonuses: Array[StringName]
## The monster starts this far from the mech (m; a range; spec v2 Hunt:
## 1 to 3 km, found by radar and its trail). 0: at the fight's usual spot.
@export var start_distance: Vector2


func is_mech_mission() -> bool:
	return kind == Kind.DUEL or kind == Kind.SKIRMISH or kind == Kind.RAID_DEFENCE
