class_name Shop
extends RefCounted
## The shop (spec v2 8): five slots of modules, relics, supports and consumables. The
## stock stays until a refresh (a paid reroll, or entering a new region)
## and a bought slot stays empty until then. The lock blocks every refresh.
## Stock comes from hash(run seed, generation index), so a reload never
## rerolls it. Module rarity is weighted by depth, shifted by Luck and by
## a pity bonus that makes a Rare+ module certain after pity_max dry
## generations. Variety: at most max_same_slot modules of one slot type,
## at least one relic, support or consumable, at most max_legendary legendaries. A
## Black Market shop adds a sixth, cursed slot at a discount.

enum Kind { MODULE, RELIC, CONSUMABLE, SUPPORT, COCKPIT }


## One slot's item; `price` is before relic discounts.
class Item:
	extends RefCounted
	var kind: int = Kind.MODULE
	var module: ModuleInstance = null
	var id: StringName = &""  ## relic, consumable, support or cockpit
	var price: int = 0
	var cursed: bool = false

	func label() -> String:
		match kind:
			Kind.MODULE:
				return module.label()
			Kind.RELIC:
				return ItemCatalog.get_catalog().relic(id).display_name
			Kind.SUPPORT:
				return "Support: " + ItemCatalog.get_catalog().support(id).display_name
			Kind.COCKPIT:
				var cdef: CockpitDef = CockpitBank.get_bank().get_def(id)
				return "Cockpit: " + (cdef.display_name if cdef else String(id))
		return ItemCatalog.get_catalog().consumable(id).display_name

	func description() -> String:
		match kind:
			Kind.MODULE:
				return module.def().description
			Kind.RELIC:
				return ItemCatalog.get_catalog().relic(id).description
			Kind.SUPPORT:
				return ItemCatalog.get_catalog().support(id).description
			Kind.COCKPIT:
				var cdef: CockpitDef = CockpitBank.get_bank().get_def(id)
				if cdef:
					var cov: Vector2 = cdef.view_coverage()
					return "%s\nView: %.0f° H × %.0f° V   Exposure: %.2fx" % [cdef.description, cov.x, cov.y, cdef.exposure_multiplier()]
				return ""
		return ItemCatalog.get_catalog().consumable(id).description

	## Modules and supports their own; relics count as Rare, consumables as Common.
	## Cockpits have no rarity-based stats or affixes (spec v2.1 2.1).
	func rarity() -> int:
		if module:
			return module.rarity
		if kind == Kind.SUPPORT:
			return ItemCatalog.get_catalog().support(id).rarity
		if kind == Kind.COCKPIT:
			var cdef: CockpitDef = CockpitBank.get_bank().get_def(id)
			return clampi(cdef.price_tier - 1, 0, ItemCatalog.Rarity.RARE) if cdef else ItemCatalog.Rarity.COMMON
		return ItemCatalog.Rarity.RARE if kind == Kind.RELIC else ItemCatalog.Rarity.COMMON

	func to_dict() -> Dictionary:
		return {"kind": kind, "module": module.to_dict() if module else {}, "id": String(id), "price": price, "cursed": cursed}

	static func from_dict(d: Dictionary) -> Item:
		var it := Item.new()
		it.kind = int(d["kind"])
		if it.kind == Kind.MODULE:
			it.module = ModuleInstance.from_dict(d["module"] as Dictionary)
		it.id = StringName(str(d["id"]))
		it.price = int(d["price"])
		it.cursed = bool(d["cursed"])
		return it


## null where an item was bought ({} in the save).
var stock: Array[Item] = []
var locked: bool = false
## Generations so far (the stock's seed); paid rerolls this cycle; dry
## generations in a row (no Rare+ module).
var index: int = 0
var rerolls: int = 0
var pity: int = 0
var black_market: bool = false


static func config() -> EconomyConfig:
	return EconomyConfig.get_config()


## A new stock unless locked; true if it refreshed. A paid reroll counts
## toward the reroll cost; an automatic refresh resets that count.
func refresh(run_seed: int, depth: int, luck: float, owned_relics: Array[StringName], paid: bool,
		owned_cockpits: Array[StringName] = []) -> bool:
	if locked:
		return false
	index += 1
	rerolls = rerolls + 1 if paid else 0
	stock = generate(run_seed, index, depth, luck, pity, owned_relics, black_market, owned_cockpits)
	var rare: bool = stock.any(func(it: Item) -> bool: return it.kind == Kind.MODULE and it.rarity() >= ItemCatalog.Rarity.RARE)
	pity = 0 if rare else pity + 1
	return true


## reroll_cost(n) = round(base * growth^n * (1 + reroll_depth * depth)),
## times relic discounts, at least 1.
static func reroll_cost(n: int, depth: int, mult: float = 1.0) -> int:
	var c := config()
	return maxi(roundi(c.base_reroll * pow(c.reroll_growth, n) * (1.0 + c.reroll_depth * depth) * mult), 1)


static func inflation(depth: int) -> float:
	return 1.0 + config().price_inflation * depth


## A module's price at `depth`: within its rarity's range, fixed by its seed.
static func module_price(m: ModuleInstance, depth: int) -> int:
	var c := config()
	var r := RandomNumberGenerator.new()
	r.seed = hash([m.roll_seed, "price"])
	return roundi(lerpf(c.price_min[m.rarity], c.price_max[m.rarity], r.randf()) * inflation(depth))


## Rarity weights (Common .. Legendary) at `depth`, with `luck` of the
## Common weight and the pity bonus moved to Rare+ (in proportion to their
## weights). Negative luck (Heat) moves that share of Rare+ to Common.
static func rarity_weights(depth: int, luck: float, p_pity: int) -> PackedFloat32Array:
	var c := config()
	var t: float = clampf(float(depth) / c.weights_depth, 0.0, 1.0)
	var w := PackedFloat32Array()
	for i: int in ItemCatalog.Rarity.size():
		w.append(lerpf(c.weights_start[i], c.weights_end[i], t))
	var moved: float = w[0] * clampf(luck, 0.0, 1.0)
	w[0] -= moved
	_add_rare(w, moved + p_pity * c.pity_bonus)
	for i: int in [2, 3, 4] if luck < 0.0 else []:  # Heat: rare stock turns common
		w[0] += w[i] * minf(-luck, 1.0)
		w[i] *= 1.0 - minf(-luck, 1.0)
	return w


static func _add_rare(w: PackedFloat32Array, amount: float) -> void:
	var sum: float = w[2] + w[3] + w[4]
	for i: int in [2, 3, 4]:
		w[i] += amount * (w[i] / sum if sum > 0.0 else float(i == 2))


static func generate(run_seed: int, p_index: int, depth: int, luck: float, p_pity: int, owned_relics: Array[StringName],
		bm: bool, owned_cockpits: Array[StringName] = []) -> Array[Item]:
	var c := config()
	var cat := ItemCatalog.get_catalog()
	var cbank := CockpitBank.get_bank()
	var r := RandomNumberGenerator.new()
	r.seed = hash([run_seed, p_index, bm])
	var w := rarity_weights(depth, luck, p_pity)
	var rare_w := PackedFloat32Array([0.0, 0.0, w[2], w[3], w[4]])
	var relics: Array[RelicDef] = []
	for rd: RelicDef in cat.relics:
		if not owned_relics.has(rd.id):
			relics.append(rd)
	var unowned_cockpits: Array[CockpitDef] = []
	if cbank:
		for cdef: CockpitDef in cbank.cockpits:
			if cdef and not owned_cockpits.has(cdef.id):
				unowned_cockpits.append(cdef)
	var per_slot: Dictionary = {}
	var legendaries: int = 0
	var need_rare: bool = p_pity >= c.pity_max
	var other_slot: int = r.randi_range(0, c.shop_slots - 1)
	var other_chance: float = c.relic_chance + c.support_chance + c.consumable_chance
	var out: Array[Item] = []
	for i: int in c.shop_slots:
		var it: Item = null
		if i == other_slot or (not need_rare and r.randf() < other_chance):
			var x: float = r.randf() * other_chance
			if not relics.is_empty() and x < c.relic_chance:
				it = Item.new()
				it.kind = Kind.RELIC
				it.id = relics.pop_at(r.randi_range(0, relics.size() - 1)).id
				it.price = roundi(c.relic_price * inflation(depth))
			elif x < c.relic_chance + c.support_chance:
				var sd: SupportDef = cat.supports[r.randi_range(0, cat.supports.size() - 1)]
				it = Item.new()
				it.kind = Kind.SUPPORT
				it.id = sd.id
				it.price = roundi(sd.price * inflation(depth))
			elif not unowned_cockpits.is_empty() and x < c.relic_chance + c.support_chance + c.consumable_chance * 0.35:
				var cd_pick: CockpitDef = unowned_cockpits.pop_at(r.randi_range(0, unowned_cockpits.size() - 1))
				it = Item.new()
				it.kind = Kind.COCKPIT
				it.id = cd_pick.id
				it.price = roundi(float(cd_pick.price) * inflation(depth))
		else:
			var rarity: int = _pick(r, rare_w if need_rare else w)
			need_rare = false
			if rarity == ItemCatalog.Rarity.LEGENDARY and legendaries >= c.max_legendary:
				rarity = _pick(r, w.slice(0, ItemCatalog.Rarity.LEGENDARY))
			it = _module(r, rarity, depth, per_slot)
			legendaries += int(it != null and rarity == ItemCatalog.Rarity.LEGENDARY)
		if it == null:
			var cd: ConsumableDef = cat.consumables[r.randi_range(0, cat.consumables.size() - 1)]
			it = Item.new()
			it.kind = Kind.CONSUMABLE
			it.id = cd.id
			it.price = roundi(cd.price * inflation(depth))
		out.append(it)
	if bm:
		out.append(_cursed(r, depth))
	return out


## A module of `rarity`, weighted by shop_weight, unlocked, and not a third
## of its slot type.
static func _module(r: RandomNumberGenerator, rarity: int, depth: int, per_slot: Dictionary) -> Item:
	var pool: Array[ModuleDef] = []
	var total: float = 0.0
	for d: ModuleDef in ItemCatalog.get_catalog().modules:
		if rarity < d.rarity_min or rarity > d.rarity_max or int(per_slot.get(d.slot, 0)) >= config().max_same_slot:
			continue
		if d.unlock_id != &"" and not MetaState.unlocks.has(String(d.unlock_id)):
			continue
		pool.append(d)
		total += d.shop_weight
	if pool.is_empty():
		return null
	var x: float = r.randf() * total
	var pick: ModuleDef = pool[pool.size() - 1]
	for d: ModuleDef in pool:
		x -= d.shop_weight
		if x < 0.0:
			pick = d
			break
	per_slot[pick.slot] = int(per_slot.get(pick.slot, 0)) + 1
	var it := Item.new()
	it.module = ModuleInstance.roll(pick, rarity, r.randi())
	it.price = module_price(it.module, depth)
	return it


## The Black Market's risky slot: an Epic or Legendary module with a cursed
## affix, at a discount.
static func _cursed(r: RandomNumberGenerator, depth: int) -> Item:
	var it: Item = null
	while it == null:
		it = _module(r, ItemCatalog.Rarity.LEGENDARY if r.randf() < 0.5 else ItemCatalog.Rarity.EPIC, depth, {})
	var curses: Array[StringName] = []
	for a: AffixDef in ItemCatalog.get_catalog().affixes:
		if a.cursed and a.slots.has(it.module.def().slot):
			curses.append(a.id)
	it.module.affix_ids.append(curses[r.randi_range(0, curses.size() - 1)])
	it.cursed = true
	it.price = roundi(it.price * config().black_market_discount)
	return it


static func _pick(r: RandomNumberGenerator, w: PackedFloat32Array) -> int:
	var total: float = 0.0
	for x: float in w:
		total += x
	var x: float = r.randf() * total
	for i: int in w.size():
		x -= w[i]
		if x < 0.0:
			return i
	return w.size() - 1


func to_dict() -> Dictionary:
	var items: Array = []
	for it: Item in stock:
		items.append(it.to_dict() if it else {})
	return {"stock": items, "locked": locked,
		"index": index, "rerolls": rerolls, "pity": pity, "black_market": black_market}


static func from_dict(d: Dictionary) -> Shop:
	var s := Shop.new()
	for v: Variant in d["stock"] as Array:
		var it: Item = null
		if not (v as Dictionary).is_empty():
			it = Item.from_dict(v as Dictionary)
		s.stock.append(it)
	s.locked = bool(d["locked"])
	s.index = int(d["index"])
	s.rerolls = int(d["rerolls"])
	s.pity = int(d["pity"])
	s.black_market = bool(d["black_market"])
	return s
