class_name MonsterGenConfig
extends Resource
## MonsterGenerator's library (data/monster/monster_gen.tres). See
## docs/TUNING.md.

const PATH: String = "res://data/monster/monster_gen.tres"

## The template every generated monster starts from.
@export var base: MonsterStats
## Moves any monster can have (plans and sizes ban some).
@export var moveset: Array[AttackStats] = []
@export var plans: Array[BodyPlan] = []
@export var sizes: Array[SizeClass] = []
@export var parts: Array[PartVariant] = []
@export var abilities: Array[AbilityDef] = []
@export var traits: Array[TraitDef] = []
## How many abilities and traits (inclusive range).
@export var ability_count: Vector2i
@export var trait_count: Vector2i
## The 3-phase template (spec v2 11.5).
@export var phase_thresholds: PackedFloat32Array
## Behaviour profile ranges: aggression divides the attack interval and
## multiplies pressure, patience multiplies the replan time; the preferred
## band's attacks get preferred_band_weight.
@export var aggression: Vector2
@export var patience: Vector2
@export var preferred_band_weight: float
## Shortest melee reach past the body and the mech.
@export var min_reach_margin: float
## An attack the validator rejects gets its windup and recovery times
## repair_step, up to repair_tries times, then is dropped.
@export var repair_step: float
@export var repair_tries: int
## Name syllables.
@export var name_first: PackedStringArray
@export var name_last: PackedStringArray

static var _config: MonsterGenConfig = null


static func get_config() -> MonsterGenConfig:
	if _config == null:
		_config = load(PATH) as MonsterGenConfig
	return _config
