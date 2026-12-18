class_name DropResolver
extends RefCounted
## Rare module drop resolver for defeated enemy mechs (spec v2.1 3.7).
##
## Rules enforced:
## - Monsters NEVER drop anything (only enemy Mech units produce drops).
## - Defeat drop chance by pilot tier: Rookie 8%, Regular 12%, Veteran 20%, Ace 35%, Rival 100%.
## - Clean disarm guarantee: destroying a weapon-bearing component while the mech
##   is still alive with overkill <= clean_removal_overkill_limit (1.5x remaining HP)
##   guarantees that module drops intact; heavy overkill destroys the module.
## - Legendary rarity drops are ONLY possible from Ace and Rival mechs.
## - Dropped modules are strictly limited to the unlocked MetaState item pool.
## - Up to 3 candidates enter SalvageOffer (guaranteed drops prioritised first).

const TIER_LABELS: PackedStringArray = ["ROOKIE", "REGULAR", "VETERAN", "ACE", "RIVAL"]


## True when `md` is available in the player's unlocked module pool.
static func is_unlocked(md: ModuleDef) -> bool:
	if md == null:
		return false
	if md.unlock_id == &"":
		return true
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var ms: Node = tree.root.get_node_or_null("MetaState") if tree and tree.root else null
	if ms == null:
		return true
	var unlocks: Array = ms.get(&"unlocks") as Array
	return unlocks.has(String(md.unlock_id))


## Resolves drops for one defeated combatant. Non-enemy or Monster objects always return [].
static func resolve_mech_drops(unit: Object, depth: int, rng: RandomNumberGenerator,
		cfg: DropConfig = null) -> Array[Dictionary]:
	var c: DropConfig = cfg if cfg != null else DropConfig.get_config()
	var out: Array[Dictionary] = []
	if unit == null or not (unit is Mech):
		return out
	var mech: Mech = unit as Mech
	if not mech.is_enemy or mech.loadout == null:
		return out

	var used_slots: Array[StringName] = []
	var tier: int = clampi(mech.pilot_tier, 0, PilotProfile.Tier.RIVAL)

	# 1. Clean disarm guarantees (overkill <= clean_removal_overkill_limit).
	for entry: Dictionary in mech.clean_disarms:
		var overkill: float = float(entry.get("overkill", 999.0))
		if overkill > c.clean_removal_overkill_limit:
			continue
		var mod: ModuleInstance = entry.get("module") as ModuleInstance
		if mod == null or not is_unlocked(mod.def()):
			continue
		var drop_mod: ModuleInstance = _sanitize_drop_module(mod, tier, depth, rng, c, true)
		var comp_label: String = String(entry.get("component", &"arm")).to_upper().replace("_", " ")
		used_slots.append(entry.get("slot", &"") as StringName)
		out.append({
			"module": drop_mod,
			"source": "CLEAN DISARM (%s)" % comp_label,
			"guaranteed": true,
			"priority": 3,
		})

	# 2. Defeat drop roll by pilot tier (Rival = 100% guaranteed).
	var rate: float = c.rate_for_tier(tier)
	var rolled: bool = tier == PilotProfile.Tier.RIVAL or rng.randf() < rate
	if rolled:
		var picked: ModuleInstance = _pick_equipped_module(mech.loadout, used_slots, rng)
		if picked != null:
			var drop_mod: ModuleInstance = _sanitize_drop_module(picked, tier, depth, rng, c, false)
			var src: String = "RIVAL SALVAGE" if tier == PilotProfile.Tier.RIVAL else ("%s SALVAGE" % TIER_LABELS[tier])
			out.append({
				"module": drop_mod,
				"source": src,
				"guaranteed": tier == PilotProfile.Tier.RIVAL,
				"priority": 2 if tier == PilotProfile.Tier.RIVAL else 1,
			})
	return out


## Resolves a full fight's salvage candidates from all defeated units (ignores monsters!).
static func resolve_fight(defeated_units: Array, depth: int, rng: RandomNumberGenerator,
		cfg: DropConfig = null) -> SalvageOffer:
	var c: DropConfig = cfg if cfg != null else DropConfig.get_config()
	var offer := SalvageOffer.new()
	var all_entries: Array[Dictionary] = []
	for u: Variant in defeated_units:
		if not (u is Object):
			continue
		all_entries.append_array(resolve_mech_drops(u as Object, depth, rng, c))
	# Stable sort: guaranteed clean disarms first (3), Rival (2), regular rolls (1), then rarity desc.
	all_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = int(a["priority"])
		var pb: int = int(b["priority"])
		if pa != pb:
			return pa > pb
		var ma: ModuleInstance = a["module"] as ModuleInstance
		var mb: ModuleInstance = b["module"] as ModuleInstance
		return ma.rarity > mb.rarity)
	for i: int in mini(all_entries.size(), c.max_candidates):
		var e: Dictionary = all_entries[i]
		offer.add_candidate(e["module"] as ModuleInstance, str(e["source"]), bool(e["guaranteed"]))
	return offer


static func _pick_equipped_module(loadout: Loadout, exclude_slots: Array[StringName],
		rng: RandomNumberGenerator) -> ModuleInstance:
	var preferred: Array[ModuleInstance] = []
	var fallback: Array[ModuleInstance] = []
	for slot: StringName in Loadout.SLOTS:
		var m: ModuleInstance = loadout.get_module(slot)
		if m == null or not is_unlocked(m.def()):
			continue
		if exclude_slots.has(slot):
			fallback.append(m)
		else:
			preferred.append(m)
	var pool: Array[ModuleInstance] = preferred if not preferred.is_empty() else fallback
	if pool.is_empty():
		return null
	return pool[rng.randi_range(0, pool.size() - 1)]


static func _sanitize_drop_module(src: ModuleInstance, tier: int, depth: int,
		rng: RandomNumberGenerator, cfg: DropConfig, preserve_existing: bool) -> ModuleInstance:
	var md: ModuleDef = src.def()
	var max_allowed_rarity: int = ItemCatalog.Rarity.LEGENDARY if (
		tier == PilotProfile.Tier.ACE or tier == PilotProfile.Tier.RIVAL) else ItemCatalog.Rarity.EPIC
	if preserve_existing:
		var clamped_r: int = clampi(src.rarity, md.rarity_min, mini(md.rarity_max, max_allowed_rarity))
		if clamped_r == src.rarity:
			return ModuleInstance.make(src.def_id, src.rarity, src.affix_ids, src.roll_seed)
		return ModuleInstance.roll(md, clamped_r, rng.randi())
	var target_r: int = _roll_drop_rarity(md, tier, depth, rng, cfg, max_allowed_rarity)
	return ModuleInstance.roll(md, target_r, rng.randi())


static func _roll_drop_rarity(md: ModuleDef, tier: int, depth: int, rng: RandomNumberGenerator,
		cfg: DropConfig, max_allowed: int) -> int:
	var hi: int = mini(md.rarity_max, max_allowed)
	var lo: int = mini(md.rarity_min, hi)
	if tier == PilotProfile.Tier.RIVAL and hi >= ItemCatalog.Rarity.LEGENDARY and rng.randf() < cfg.rival_legendary_chance:
		return ItemCatalog.Rarity.LEGENDARY
	if tier == PilotProfile.Tier.ACE and hi >= ItemCatalog.Rarity.LEGENDARY and rng.randf() < cfg.ace_legendary_chance:
		return ItemCatalog.Rarity.LEGENDARY
	var r: float = rng.randf() + clampf(float(depth) * 0.025, 0.0, 0.2)
	var picked: int = ItemCatalog.Rarity.COMMON
	match tier:
		PilotProfile.Tier.ROOKIE:
			picked = ItemCatalog.Rarity.UNCOMMON if r >= 0.6 else ItemCatalog.Rarity.COMMON
		PilotProfile.Tier.REGULAR:
			picked = ItemCatalog.Rarity.RARE if r >= 0.72 else ItemCatalog.Rarity.UNCOMMON
		PilotProfile.Tier.VETERAN:
			picked = ItemCatalog.Rarity.EPIC if r >= 0.72 else ItemCatalog.Rarity.RARE
		PilotProfile.Tier.ACE:
			picked = ItemCatalog.Rarity.EPIC if r >= 0.45 else ItemCatalog.Rarity.RARE
		_:
			picked = ItemCatalog.Rarity.EPIC if r >= 0.30 else ItemCatalog.Rarity.RARE
	return clampi(picked, lo, hi)
