class_name DropConfig
extends Resource
## Tuning config for enemy mech module drops, Rival adaptation, and mid-mission
## ambushes (spec v2.1 3.6, 3.7). Monsters never drop anything. See docs/TUNING.md.

const PATH: String = "res://data/enemy_mech/drop_config.tres"

@export_group("Module Drops")
## Clean disarm guarantee overkill limit: killing blow on a weapon-bearing
## component must deal <= this multiple of remaining component HP (1.5 = 150%).
@export var clean_removal_overkill_limit: float = 1.5
## Maximum candidate modules offered in the post-fight salvage selection.
@export var max_candidates: int = 3
## Defeat drop probability indexed by PilotProfile.Tier (Rookie..Rival).
@export var defeat_drop_rates: PackedFloat32Array = PackedFloat32Array([0.08, 0.12, 0.20, 0.35, 1.0])
## Chance a dropped module upgrades to Legendary (ONLY Ace and Rival).
@export var ace_legendary_chance: float = 0.08
@export var rival_legendary_chance: float = 0.25

@export_group("Rival Adaptation")
## Maximum resistance fraction the Rival can adapt against a damage category.
@export var rival_max_resist: float = 0.35
## Resistance gain per encounter against the player's top damage category.
@export var rival_resist_step: float = 0.12
## Strength bonus multiplier added each time the Rival escapes an encounter.
@export var rival_escape_bonus: float = 0.15
## Upper bound on cumulative Rival escape strength bonus.
@export var rival_max_escape_bonus: float = 0.45

@export_group("Ambush")
## Probability a non-mech combat node beyond row 0 triggers a mid-mission lance ambush.
@export var ambush_chance: float = 0.22
## Seconds into a fight before a scheduled mid-mission ambush squad arrives.
@export var ambush_delay_s: float = 22.0

static var _cache: DropConfig = null


static func get_config() -> DropConfig:
	if _cache == null:
		_cache = load(PATH) as DropConfig
		if _cache == null:
			_cache = DropConfig.new()
	return _cache


func rate_for_tier(tier: int) -> float:
	if defeat_drop_rates.is_empty():
		return 0.08
	return defeat_drop_rates[clampi(tier, 0, defeat_drop_rates.size() - 1)]
