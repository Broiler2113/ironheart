extends Node
## The current roguelike run (spec v2 section 5): depth and money, the
## loadout, owned modules, relics and consumables, the shop, plus the
## random streams in RunRng. SaveManager writes it after each mission, shop
## action and node choice. The mech's damage (MechIntegrity.to_dict)
## carries from a won mission to the next. The run travels a RunMap (5.2):
## each node chosen is pending until cleared (a mission won, the depot
## used, the market left, the event resolved), and each cleared node is
## one step deeper; the Apex Hunt won completes the run.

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
## The node map, rebuilt from the run seed (seeded like the map stream);
## the nodes chosen in order, the last one not cleared yet while pending;
## a Black Market node's shop while there; the Apex Hunt won.
var map: RunMap = null
var path: Array[int] = []
var pending: bool = false
var market: Shop = null
var complete: bool = false
## The relic an Elite Hunt or an Event just gave (not saved).
var last_relic: StringName = &""
## Picked on the New Run screen (spec v2 5.7, MetaUnlock ids): the chassis,
## the pilot perks, the Heat level (0 = none) and the paint.
var chassis: StringName = DEFAULT_CHASSIS
var perks: Array[StringName] = []
var heat: int = 0
var paint: StringName = DEFAULT_PAINT
## Installed cockpit layout and owned cockpits (spec v2.1 2.1).
var cockpit_id: StringName = CockpitBank.DEFAULT_ID
var owned_cockpits: Array[StringName] = [CockpitBank.DEFAULT_ID]
## Persistent run rival pilot (spec v2.1 3.6, 5).
var rival: RivalState = null

const DEFAULT_CHASSIS: StringName = &"chassis_standard"
const DEFAULT_PAINT: StringName = &"paint_gunmetal"


func new_run(p_seed: int, p_chassis: StringName = DEFAULT_CHASSIS, p_perks: Array[StringName] = [], p_heat: int = 0,
		p_paint: StringName = DEFAULT_PAINT) -> void:
	RunRng.start(p_seed)
	active = true
	depth = 0
	missions = 0
	relics = []
	chassis = p_chassis
	perks = p_perks.duplicate()
	heat = p_heat
	paint = p_paint
	cockpit_id = CockpitBank.DEFAULT_ID
	owned_cockpits = [CockpitBank.DEFAULT_ID]
	money = roundi(EconomyConfig.get_config().starting_money * effect(&"start_money_mult"))
	mech = {}
	loadout = Loadout.starter()
	inventory = []
	consumables = []
	supports = ItemCatalog.get_catalog().starter_deck.duplicate()
	used_once = []
	scouted = false
	map = RunMap.generate(hash([p_seed, &"map"]))
	rival = RivalState.create(p_seed, map)
	path = []
	pending = false
	market = null
	complete = false
	shop = Shop.new()
	refresh_shop(false)


func record_player_damage(dmg_type: int, amount: float) -> void:
	if rival != null and amount > 0.0:
		rival.record_player_damage(dmg_type, amount)


## The region of the node reached last (0 before the first).
func region() -> int:
	return map.nodes[path.back()].region if not path.is_empty() else 0


## The nodes the run can go to next: none while a node is pending.
func choices() -> PackedInt32Array:
	if pending or complete:
		return PackedInt32Array()
	return map.rows[0] if path.is_empty() else map.nodes[path.back()].next


## The pending node, null when there is none.
func current() -> RunMap.MapNode:
	return map.nodes[path.back()] if pending else null


## Goes to node `i` (one of choices()). Entering a new region refreshes the
## shop (skipped while locked); a Black Market stocks its own shop.
func choose(i: int) -> bool:
	if not choices().has(i):
		return false
	var before: int = region()
	path.append(i)
	pending = true
	var c := EconomyConfig.get_config()
	if region() != before and region() % maxi(c.auto_refresh_regions, 1) == 0:
		refresh_shop(false)
	if map.nodes[i].type == RunMap.Type.MARKET:
		market = Shop.new()
		market.black_market = true
		market.refresh(hash([RunRng.run_seed, &"market", i]), depth, effect(&"luck"), relics, false, owned_cockpits)
	return true


## A generator for node `n`'s `what` (its weather): the briefing's
## forecast and the mission draw the same.
func node_rng(n: RunMap.MapNode, what: StringName) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([n.node_seed, what])
	return r


## The pending node is done: one step deeper.
func clear_node() -> void:
	pending = false
	market = null
	scouted = false
	depth += 1


## Repair Depot: a free share of every part's HP back.
func use_depot() -> void:
	RepairBay.heal(mech_stats(), mech, RunMapConfig.get_config().depot_heal)
	clear_node()


## Resolves choice `k` of the pending Event (draws from the loot stream)
## and returns what happened; "" when its cost cannot be paid.
func resolve_event(k: int) -> String:
	var ch: EventChoice = RunMapConfig.get_config().event(current().event).choices[k]
	if money < ch.cost:
		return ""
	money -= ch.cost
	var text: String = ch.lose_text
	if RunRng.stream(&"loot").randf() < ch.chance:
		text = ch.win_text
		money += ch.money
		if ch.heal > 0.0:
			RepairBay.heal(mech_stats(), mech, ch.heal)
		if ch.relic and _give_relic():
			text += " (%s)" % ItemCatalog.get_catalog().relic(last_relic).display_name
	else:
		money = maxi(money - ch.lose_money, 0)
		if ch.lose_damage > 0.0:
			damage_mech(ch.lose_damage)
	clear_node()
	return text


## A relic the run does not hold yet, from the loot stream.
func _give_relic() -> bool:
	var pool: Array = ItemCatalog.get_catalog().relics.filter(func(r: RelicDef) -> bool: return not relics.has(r.id))
	if pool.is_empty():
		return false
	last_relic = (pool[RunRng.stream(&"loot").randi_range(0, pool.size() - 1)] as RelicDef).id
	relics.append(last_relic)
	return true


## Every part (and the structure) loses `share` of its max HP, never all.
func damage_mech(share: float) -> void:
	var s: MechStats = mech_stats()
	var m := MechIntegrity.new(s, GameState.difficulty.repair_charges + int(s.extra_repair_charges))
	m.load_dict(mech)
	for c: StringName in m.ids:
		m.hp[c] = maxf(float(m.hp[c]) - share * m.max_hp(c), 1.0)
	m.structure = maxf(m.structure - share * s.structure_max, 1.0)
	mech = m.to_dict()


## The mech's stats with the run's loadout, relics, consumables, chassis
## and perks.
func mech_stats() -> MechStats:
	return StatResolver.resolve(load(Mech.STATS_PATH) as MechStats, loadout, relics, consumables, extras())


## The chassis and perks (their stat changes count like a relic's).
func extras() -> Array[RelicDef]:
	var cfg := MetaConfig.get_config()
	var out: Array[RelicDef] = []
	for id: StringName in [chassis] + perks:
		var u: MetaUnlock = cfg.find(id)
		if u:
			out.append(u)
	return out


## Heat levels 1 to `heat`.
func heat_levels() -> Array[MetaUnlock]:
	var out: Array[MetaUnlock] = MetaConfig.get_config().of(MetaUnlock.Kind.HEAT)
	return out.slice(0, heat)


func paint_color() -> Color:
	var u: MetaUnlock = MetaConfig.get_config().find(paint)
	return u.color if u else MechBody.HULL_COLOR


## A mission's base payout at this depth for node `i` (no roll, no bonus).
func payout_estimate(i: int) -> int:
	var c := EconomyConfig.get_config()
	return roundi((c.payout_base + c.payout_per_depth * depth) * RunMapConfig.get_config().payout_mult[map.nodes[i].type])


func bonus_pay() -> int:
	var m := RunMapConfig.get_config()
	return roundi(m.bonus_pay * (1.0 + m.bonus_depth * depth))


## An effect over every relic held, the chassis, the perks and the Heat
## levels: `*_mult` effects multiply (1 with none), the rest add up.
func effect(id: StringName) -> float:
	var mult: bool = String(id).ends_with("_mult")
	var v: float = 1.0 if mult else 0.0
	var defs: Array[RelicDef] = extras()
	defs.append_array(heat_levels())
	for r: StringName in relics:
		defs.append(ItemCatalog.get_catalog().relic(r))
	for d: RelicDef in defs:
		if d.effects.has(id):
			v = v * d.effects[id] if mult else v + d.effects[id]
	return v


## Installs an owned module in `slot` (null empties the slot); whatever
## comes out goes back to the inventory.
func install(slot: StringName, m: ModuleInstance) -> void:
	if m:
		inventory.erase(m)
	inventory.append_array(loadout.equip(slot, m))


# --- shop (spec v2 8) ---------------------------------------------------------

func refresh_shop(paid: bool) -> bool:
	return shop.refresh(RunRng.run_seed, depth, effect(&"luck"), relics, paid, owned_cockpits)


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
		Shop.Kind.COCKPIT:
			if not owned_cockpits.has(it.id):
				owned_cockpits.append(it.id)
	from.stock[i] = null
	return true


func install_cockpit(id: StringName) -> bool:
	if not owned_cockpits.has(id):
		return false
	cockpit_id = id
	return true


func cockpit_sell_value(id: StringName) -> int:
	var cdef: CockpitDef = CockpitBank.get_bank().get_def(id)
	var base: int = cdef.price if cdef else 400
	return roundi(float(base) * EconomyConfig.get_config().sell_share)


func sell_cockpit(id: StringName) -> bool:
	if id == cockpit_id or not owned_cockpits.has(id) or owned_cockpits.size() <= 1:
		return false
	owned_cockpits.erase(id)
	money += cockpit_sell_value(id)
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

## A won mission (spec v2 5.6): the payout by node type and depth (with
## the bonus objective, relic scrap and interest), an Elite's relic
## chance, Second Wind, the consumables used up, and the node cleared (the
## Apex Hunt completes the run). `stats` is the mech's resolved stats,
## `buildings` the buildings destroyed, `bonus` a met bonus objective's
## credits (bonus_pay()). Returns the credits earned.
func win_mission(stats: MechStats, buildings: int, bonus: int = 0) -> int:
	var c := EconomyConfig.get_config()
	var m := RunMapConfig.get_config()
	var n: RunMap.MapNode = current()
	var r: RandomNumberGenerator = RunRng.stream(&"loot")
	var pay: int = roundi((c.payout_base + c.payout_per_depth * depth) * r.randf_range(1.0 - c.payout_jitter, 1.0 + c.payout_jitter)
		* (m.payout_mult[n.type] if n else 1.0))
	pay += bonus
	pay += roundi(buildings * c.scrap_per_building * effect(&"scrap"))
	pay += roundi(minf(money * effect(&"interest"), c.interest_cap))
	money += pay
	if effect(&"heal_after_mission") > 0.0:
		RepairBay.heal(stats, mech, effect(&"heal_after_mission"))
	consumables.clear()
	last_relic = &""
	if n and n.type == RunMap.Type.ELITE and r.randf() < m.elite_relic_chance:
		_give_relic()
	missions += 1
	complete = n != null and n.type == RunMap.Type.APEX
	clear_node()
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


## Pilot XP for the run that just ended (MetaState.finish_run), saved.
## Returns the summary.
func record() -> Dictionary:
	var s: Dictionary = MetaState.finish_run(complete, heat, path.size() - (1 if pending else 0), missions, region())
	SaveManager.save_meta()
	return s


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
		"used_once": used_once.map(func(x: StringName) -> String: return String(x)), "scouted": scouted,
		"path": path, "pending": pending, "market": market.to_dict() if market else {}, "complete": complete,
		"chassis": String(chassis), "perks": perks.map(func(x: StringName) -> String: return String(x)), "heat": heat,
		"paint": String(paint), "cockpit_id": String(cockpit_id),
		"owned_cockpits": owned_cockpits.map(func(x: StringName) -> String: return String(x)),
		"rival": rival.to_dict() if rival else {}}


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
	map = RunMap.generate(hash([RunRng.run_seed, &"map"]))
	rival = RivalState.from_dict(d.get("rival", {}) as Dictionary, RunRng.run_seed, map)
	path.assign((d["path"] as Array).map(func(x: Variant) -> int: return int(x)))
	pending = bool(d["pending"])
	market = Shop.from_dict(d["market"] as Dictionary) if not (d["market"] as Dictionary).is_empty() else null
	complete = bool(d["complete"])
	chassis = StringName(str(d["chassis"]))
	perks.assign((d["perks"] as Array).map(func(x: Variant) -> StringName: return StringName(str(x))))
	heat = int(d["heat"])
	paint = StringName(str(d["paint"]))
	cockpit_id = StringName(str(d.get("cockpit_id", String(CockpitBank.DEFAULT_ID))))
	owned_cockpits = []
	var oc: Variant = d.get("owned_cockpits", [String(cockpit_id)])
	if oc is Array:
		for x: Variant in oc as Array:
			owned_cockpits.append(StringName(str(x)))
	if not owned_cockpits.has(cockpit_id):
		owned_cockpits.append(cockpit_id)
	active = true
