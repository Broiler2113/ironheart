class_name SensorTierBank
extends Resource
## Registry of Basic, Advanced, and Elite SensorTierDef entries (data/mech/sensor_tiers.tres).

const PATH: String = "res://data/mech/sensor_tiers.tres"

static var _cache: SensorTierBank = null

@export var tiers: Array[SensorTierDef] = []
## Head module ids that unlock Advanced (tier 1) vision assist.
@export var advanced_head_ids: Array[StringName] = []
## Head module ids that unlock Elite (tier 2) vision assist.
@export var elite_head_ids: Array[StringName] = []


static func get_bank() -> SensorTierBank:
	if _cache == null:
		_cache = load(PATH) as SensorTierBank
	return _cache


func get_tier(tier_idx: int) -> SensorTierDef:
	var clamped: int = clampi(tier_idx, 0, SensorTierDef.Tier.ELITE)
	for d: SensorTierDef in tiers:
		if d and d.tier == clamped:
			return d
	return tiers[0] if not tiers.is_empty() else SensorTierDef.new()


## Resolves vision assist tier from an equipped head ModuleInstance (spec v2.1 1.6).
func tier_for_head(head_mod: ModuleInstance) -> int:
	if head_mod == null:
		return SensorTierDef.Tier.BASIC
	if elite_head_ids.has(head_mod.def_id):
		return SensorTierDef.Tier.ELITE
	if advanced_head_ids.has(head_mod.def_id):
		return SensorTierDef.Tier.ELITE if head_mod.rarity >= ItemCatalog.Rarity.EPIC else SensorTierDef.Tier.ADVANCED
	var d: ModuleDef = head_mod.def()
	if d and d.tags.has(&"support"):
		if head_mod.rarity >= ItemCatalog.Rarity.EPIC:
			return SensorTierDef.Tier.ELITE
		return SensorTierDef.Tier.ADVANCED
	return SensorTierDef.Tier.BASIC


## Fallback resolution from MechStats when no Loadout is active.
func tier_for_stats(stats: MechStats) -> int:
	if stats == null:
		return SensorTierDef.Tier.BASIC
	if stats.sensor_tier >= 0:
		return clampi(stats.sensor_tier, 0, SensorTierDef.Tier.ELITE)
	if stats.weak_damage_bonus >= 0.6 or (stats.thermal > 0.0 and stats.lock_range_bonus >= 300.0):
		return SensorTierDef.Tier.ELITE
	if stats.thermal > 0.0 or stats.lock_range_bonus > 0.0 or stats.weak_damage_bonus > 0.0:
		return SensorTierDef.Tier.ADVANCED
	return SensorTierDef.Tier.BASIC
