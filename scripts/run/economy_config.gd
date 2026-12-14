class_name EconomyConfig
extends Resource
## Money in a run (spec v2 5.6, 8): payouts, prices, the shop's stock rules
## and reroll formula, rarity weights and pity, the Repair Bay
## (data/game/economy.tres). See docs/TUNING.md.

const PATH: String = "res://data/game/economy.tres"

@export var starting_money: int
## Mission payout: (base + per_depth * depth) times a roll within ±jitter.
@export var payout_base: float
@export var payout_per_depth: float
@export var payout_jitter: float
## Interest relic: never more than this a mission.
@export var interest_cap: float
## Scrap relic: credits per building destroyed in the mission.
@export var scrap_per_building: float

@export_group("Prices")
## Module price range by rarity, Common .. Legendary.
@export var price_min: PackedFloat32Array
@export var price_max: PackedFloat32Array
@export var relic_price: float
## Prices grow by this share per depth.
@export var price_inflation: float
## Selling gives this share of an item's price.
@export var sell_share: float

@export_group("Shop")
@export var shop_slots: int
## Chance a slot holds a relic or a consumable instead of a module (one
## slot always does).
@export var relic_chance: float
@export var consumable_chance: float
@export var support_chance: float
@export var max_same_slot: int
@export var max_legendary: int
## reroll_cost(n) = round(base_reroll * reroll_growth^n * (1 + reroll_depth * depth)).
@export var base_reroll: float
@export var reroll_growth: float
@export var reroll_depth: float
## Missions per region (until the node map) and region changes per
## automatic refresh.
@export var missions_per_region: int
@export var auto_refresh_regions: int
## Black Market: price multiplier of its risky slot.
@export var black_market_discount: float

@export_group("Rarity")
## Module rarity weights at depth 0 and from weights_depth on (lerped).
@export var weights_start: PackedFloat32Array
@export var weights_end: PackedFloat32Array
@export var weights_depth: float
## Each generation without a Rare+ module adds this to the Rare, Epic and
## Legendary weights; after pity_max such generations the next has one.
@export var pity_bonus: float
@export var pity_max: int

@export_group("Repair Bay")
## Credits per HP restored (components and structure), growing by
## repair_depth per depth; a full repair costs full_repair_discount of the
## parts.
@export var repair_hp_price: float
@export var repair_depth: float
@export var full_repair_discount: float

@export_group("Intel")
## Scout Intel (the full monster summary) costs this, growing by
## scout_depth per depth.
@export var scout_price: float
@export var scout_depth: float

static var _cfg: EconomyConfig = null


static func get_config() -> EconomyConfig:
	if _cfg == null:
		_cfg = load(PATH) as EconomyConfig
	return _cfg
