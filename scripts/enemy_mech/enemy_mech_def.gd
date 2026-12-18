class_name EnemyMechDef
extends Resource
## Enemy mech archetype definition (spec v2.1 3.2, 3.3).
## Built from the same player ItemCatalog modules, weight, power, heat, and
## component systems so enemy loadouts are valid and readable on sight.

@export var id: StringName = &""
@export var display_name: String = ""
@export var archetype: StringName = &"skirmisher"
## One of the 9 chassis silhouette ids (3 Light, 3 Medium, 3 Heavy).
@export var chassis_id: StringName = &"strider"
## Target weight class (0 Light, 1 Medium, 2 Heavy).
@export var weight_class: int = 1
## Threat rating shown on target frames (1..5; never health).
@export var threat_rating: int = 2
## Preferred engagement distance band (m).
@export var preferred_range_min: float = 70.0
@export var preferred_range_max: float = 160.0
## Faction hull paint and trim accent colors.
@export var faction_color: Color = Color(0.55, 0.22, 0.18)
@export var accent_color: Color = Color(0.95, 0.65, 0.15)
## Preferred module id pools per slot (picked via build_loadout honoring weight/power/unlocks).
@export var arm_pool: Array[StringName] = []
@export var shoulder_pool: Array[StringName] = []
@export var head_pool: Array[StringName] = []
@export var torso_pool: Array[StringName] = []
@export var back_pool: Array[StringName] = []
@export var legs_pool: Array[StringName] = []
@export var utility_pool: Array[StringName] = []
## Special archetype roles.
@export var is_sniper: bool = false
@export var is_jammer: bool = false
@export var is_repair_support: bool = false
@export var is_siege: bool = false
@export var uses_shield: bool = false
@export var weapon_class_tag: String = "BALLISTIC"


## Generates a valid Loadout from the player ItemCatalog pool that strictly obeys
## chassis weight_capacity and reactor_output (spec v2.1 3.1, 3.10).
func build_loadout(rng: RandomNumberGenerator, depth: int, tier: int, unlocked_only: bool = true) -> Loadout:
	var cat: ItemCatalog = ItemCatalog.get_catalog()
	var base: MechStats = load(Mech.STATS_PATH) as MechStats
	var l := Loadout.new()
	var rarity: int = _roll_rarity(rng, depth, tier)

	# Pick torso & legs first so weight_capacity and reactor_output are established.
	_try_equip(l, base, &"torso", _pick_from(rng, torso_pool, cat, unlocked_only), rarity, rng)
	_try_equip(l, base, &"legs", _pick_from(rng, legs_pool, cat, unlocked_only), rarity, rng)

	# Primary right arm weapon (guaranteed valid fallback to burst_rifle if needed).
	var right_id: StringName = _pick_from(rng, arm_pool, cat, unlocked_only)
	if right_id == &"":
		right_id = &"burst_rifle"
	if not _try_equip(l, base, &"right_arm", right_id, rarity, rng):
		l.equip(&"right_arm", ModuleInstance.make(&"burst_rifle"))

	# Left arm weapon if right arm is not two-handed.
	if not l.two_handed():
		var left_id: StringName = _pick_from(rng, arm_pool, cat, unlocked_only)
		if left_id != &"":
			var ldef: ModuleDef = cat.module(left_id)
			if ldef and not ldef.two_handed:
				_try_equip(l, base, &"left_arm", left_id, rarity, rng)
		if l.get_module(&"left_arm") == null:
			_try_equip(l, base, &"left_arm", &"burst_rifle", ItemCatalog.Rarity.COMMON, rng)

	# Shoulder, head, back, utility — only installed if weight & power stay valid.
	_try_equip(l, base, &"head", _pick_from(rng, head_pool, cat, unlocked_only), rarity, rng)
	_try_equip(l, base, &"back", _pick_from(rng, back_pool, cat, unlocked_only), rarity, rng)
	_try_equip(l, base, &"shoulder_l", _pick_from(rng, shoulder_pool, cat, unlocked_only), rarity, rng)
	if tier >= PilotProfile.Tier.VETERAN:
		_try_equip(l, base, &"shoulder_r", _pick_from(rng, shoulder_pool, cat, unlocked_only), rarity, rng)
	_try_equip(l, base, &"utility", _pick_from(rng, utility_pool, cat, unlocked_only), rarity, rng)
	return l


func _pick_from(rng: RandomNumberGenerator, pool: Array[StringName], cat: ItemCatalog, unlocked_only: bool) -> StringName:
	if pool.is_empty():
		return &""
	var unlocks: Array = []
	var check_unlocks: bool = false
	if unlocked_only:
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		var ms: Node = tree.root.get_node_or_null("MetaState") if tree and tree.root else null
		if ms:
			unlocks = ms.get(&"unlocks") as Array
			check_unlocks = true
	var valid: Array[StringName] = []
	for mid: StringName in pool:
		var md: ModuleDef = cat.module(mid)
		if md == null:
			continue
		if check_unlocks and md.unlock_id != &"" and not unlocks.has(String(md.unlock_id)):
			continue
		valid.append(mid)
	if valid.is_empty():
		return &""
	return valid[rng.randi_range(0, valid.size() - 1)]


func _try_equip(l: Loadout, base: MechStats, slot: StringName, mid: StringName, rarity: int,
		rng: RandomNumberGenerator) -> bool:
	if mid == &"":
		return false
	var cat: ItemCatalog = ItemCatalog.get_catalog()
	var md: ModuleDef = cat.module(mid)
	if md == null:
		return false
	var clamped_r: int = clampi(rarity, md.rarity_min, md.rarity_max)
	var inst: ModuleInstance = ModuleInstance.roll(md, clamped_r, rng.randi())
	if not l.fits(slot, inst):
		return false
	var prev: Loadout = Loadout.from_dict(l.to_dict())
	l.equip(slot, inst)
	var resolved: MechStats = StatResolver.resolve(base, l)
	if resolved.loadout_weight > resolved.weight_capacity or resolved.power_draw > resolved.reactor_output:
		l.slots = prev.slots
		return false
	return true


static func _roll_rarity(rng: RandomNumberGenerator, depth: int, tier: int) -> int:
	var r: float = rng.randf()
	match tier:
		PilotProfile.Tier.ROOKIE:
			return ItemCatalog.Rarity.UNCOMMON if r < 0.25 else ItemCatalog.Rarity.COMMON
		PilotProfile.Tier.REGULAR:
			return ItemCatalog.Rarity.RARE if r < 0.2 else (ItemCatalog.Rarity.UNCOMMON if r < 0.65 else ItemCatalog.Rarity.COMMON)
		PilotProfile.Tier.VETERAN:
			return ItemCatalog.Rarity.EPIC if r < 0.2 else (ItemCatalog.Rarity.RARE if r < 0.7 else ItemCatalog.Rarity.UNCOMMON)
		PilotProfile.Tier.ACE:
			if r < 0.08 + float(depth) * 0.01:
				return ItemCatalog.Rarity.LEGENDARY
			return ItemCatalog.Rarity.EPIC if r < 0.55 else ItemCatalog.Rarity.RARE
		_:
			if r < 0.22 + float(depth) * 0.015:
				return ItemCatalog.Rarity.LEGENDARY
			return ItemCatalog.Rarity.EPIC if r < 0.75 else ItemCatalog.Rarity.RARE
