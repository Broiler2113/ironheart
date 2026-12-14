extends Node
## The current roguelike run (spec v2 section 5): depth and money, the
## loadout, owned modules, relics and consumables, the shop, plus the
## random streams in RunRng. SaveManager writes it after each mission, shop
## action and node choice. The mech's damage (MechIntegrity.to_dict)
## carries from a won mission to the next. Until the node map (M18) every
## won mission is one step deeper and missions_per_region missions make a
## region.

var active: bool = false
var depth: int = 0
var money: int = 0
var missions: int = 0
## MechIntegrity.to_dict() after the last won mission; {} = undamaged.
var mech: Dictionary = {}
## Installed modules (spec v2 9.2), the modules owned but not installed,
## the relics picked up and the consumables for the next mission. The
## supports owned: the first MechStats.support_slots are the deck.
## `used_once` lists the once-per-run supports already called (Hail Mary).
var loadout: Loadout = Loadout.new()
var inventory: Array[ModuleInstance] = []
var relics: Array[StringName] = []
var consumables: Array[StringName] = []
var supports: Array[StringName] = []
var used_once: Array[StringName] = []
var shop: Shop = Shop.new()
## Scout Intel bought for the next mission's monster (spec v2 5.5).
var scouted: bool = false


func new_run(p_seed: int) -> void:
	RunRng.start(p_seed)
	active = true
	depth = 0
	missions = 0
	money = EconomyConfig.get_config().starting_money
	mech = {}
	loadout = Loadout.starter()
	inventory = []
	relics = []
	consumables = []
	supports = ItemCatalog.get_catalog().starter_deck.duplicate()
	used_once = []
	scouted = false
	shop = Shop.new()
	refresh_shop(false)


func region() -> int:
	return floori(float(missions) / EconomyConfig.get_config().missions_per_region)


## A relic effect over every relic held: `*_mult` effects multiply (1 with
## none), the rest add up.
func effect(id: StringName) -> float:
	var mult: bool = String(id).ends_with("_mult")
	var v: float = 1.0 if mult else 0.0
	for r: StringName in relics:
		var e: Dictionary = ItemCatalog.get_catalog().relic(r).effects
		if e.has(id):
			v = v * e[id] if mult else v + e[id]
	return v


## Installs an owned module in `slot` (null empties the slot); whatever
## comes out goes back to the inventory.
func install(slot: StringName, m: ModuleInstance) -> void:
	if m:
		inventory.erase(m)
	inventory.append_array(loadout.equip(slot, m))


# --- shop (spec v2 8) ---------------------------------------------------------

func refresh_shop(paid: bool) -> bool:
	return shop.refresh(RunRng.run_seed, depth, effect(&"luck"), relics, paid)


func price(it: Shop.Item) -> int:
	return maxi(roundi(it.price * effect(&"price_mult")), 1)


func reroll_cost() -> int:
	return Shop.reroll_cost(shop.rerolls, depth, effect(&"reroll_mult"))


## A paid reroll: refused while locked or short of money.
func reroll() -> bool:
	var cost: int = reroll_cost()
	if shop.locked or money < cost:
		return false
	money -= cost
	return refresh_shop(true)


## Buys slot `i` of `from` (the shop, or a Black Market's): the module goes
## to the inventory, a relic or consumable to its list; the slot stays
## empty.
func buy(i: int, from: Shop = shop) -> bool:
	var it: Shop.Item = from.stock[i]
	if it == null or money < price(it):
		return false
	money -= price(it)
	match it.kind:
		Shop.Kind.MODULE:
			inventory.append(it.module)
		Shop.Kind.RELIC:
			relics.append(it.id)
		Shop.Kind.CONSUMABLE:
			consumables.append(it.id)
		Shop.Kind.SUPPORT:
			supports.append(it.id)
	from.stock[i] = null
	return true


func sell_value(m: ModuleInstance) -> int:
	return roundi(Shop.module_price(m, depth) * EconomyConfig.get_config().sell_share)


func sell(m: ModuleInstance) -> void:
	if inventory.has(m):
		inventory.erase(m)
		money += sell_value(m)


func support_sell_value(id: StringName) -> int:
	return roundi(ItemCatalog.get_catalog().support(id).price * Shop.inflation(depth) * EconomyConfig.get_config().sell_share)


func sell_support(i: int) -> void:
	money += support_sell_value(supports[i])
	supports.remove_at(i)


## Moves owned support `i` to the front of the list, into the deck.
func deck_first(i: int) -> void:
	supports.push_front(supports.pop_at(i))


# --- missions -----------------------------------------------------------------

## A won mission (spec v2 5.6): the payout (with relic scrap and interest),
## Second Wind, the consumables used up, one step deeper, and the shop's
## automatic refresh on entering a new region (skipped while locked).
## `stats` is the mech's resolved stats, `buildings` the buildings
## destroyed. Returns the credits earned.
func win_mission(stats: MechStats, buildings: int) -> int:
	var c := EconomyConfig.get_config()
	var r: RandomNumberGenerator = RunRng.stream(&"loot")
	var pay: int = roundi((c.payout_base + c.payout_per_depth * depth) * r.randf_range(1.0 - c.payout_jitter, 1.0 + c.payout_jitter))
	pay += roundi(buildings * c.scrap_per_building * effect(&"scrap"))
	pay += roundi(minf(money * effect(&"interest"), c.interest_cap))
	money += pay
	if effect(&"heal_after_mission") > 0.0:
		RepairBay.heal(stats, mech, effect(&"heal_after_mission"))
	consumables.clear()
	scouted = false
	var before: int = region()
	missions += 1
	depth += 1
	if region() != before and region() % maxi(c.auto_refresh_regions, 1) == 0:
		refresh_shop(false)
	return pay


func scout_price() -> int:
	var c := EconomyConfig.get_config()
	return roundi(c.scout_price * (1.0 + c.scout_depth * depth))


## Buys Scout Intel on the next monster.
func buy_intel() -> bool:
	if scouted or money < scout_price():
		return false
	money -= scout_price()
	scouted = true
	return true


## The mech was destroyed (or the run retired): the run and its save end.
func end_run() -> void:
	active = false
	SaveManager.clear_run()


func to_dict() -> Dictionary:
	return {"rng": RunRng.save_state(), "depth": depth, "money": money, "missions": missions, "mech": mech,
		"loadout": loadout.to_dict(), "inventory": inventory.map(func(m: ModuleInstance) -> Dictionary: return m.to_dict()),
		"relics": relics.map(func(r: StringName) -> String: return String(r)),
		"consumables": consumables.map(func(x: StringName) -> String: return String(x)), "shop": shop.to_dict(),
		"supports": supports.map(func(x: StringName) -> String: return String(x)),
		"used_once": used_once.map(func(x: StringName) -> String: return String(x)), "scouted": scouted}


func from_dict(d: Dictionary) -> void:
	RunRng.load_state(d["rng"])
	depth = int(d["depth"])
	money = int(d["money"])
	missions = int(d["missions"])
	mech = d["mech"] as Dictionary
	loadout = Loadout.from_dict(d["loadout"] as Dictionary)
	inventory = []
	for m: Variant in d["inventory"] as Array:
		inventory.append(ModuleInstance.from_dict(m as Dictionary))
	relics = []
	for x: Variant in d["relics"] as Array:
		relics.append(StringName(str(x)))
	consumables = []
	for x: Variant in d["consumables"] as Array:
		consumables.append(StringName(str(x)))
	supports = []
	for x: Variant in d["supports"] as Array:
		supports.append(StringName(str(x)))
	used_once = []
	for x: Variant in d["used_once"] as Array:
		used_once.append(StringName(str(x)))
	shop = Shop.from_dict(d["shop"] as Dictionary)
	scouted = bool(d["scouted"])
	active = true
