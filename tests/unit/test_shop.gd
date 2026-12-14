extends GutTest
## The shop and the run's economy (spec v2 5.6, 8; M15 accept): reroll
## cost, the lock blocking paid and automatic refreshes, unbought stock
## persisting, stock deterministic across save/load, rarity statistics and
## the pity cap, variety rules, buying, selling, payouts and the Repair Bay.

var cfg: EconomyConfig
var _rng: Dictionary
var _path: String


func before_each() -> void:
	cfg = EconomyConfig.get_config()
	_rng = RunRng.save_state()
	_path = SaveManager.run_path
	SaveManager.run_path = "user://test_saves/shop.json"
	RunState.new_run(77)


func after_each() -> void:
	SaveManager.clear_run()
	SaveManager.run_path = _path
	RunRng.load_state(_rng)
	RunState.active = false


func _ids(stock: Array[Shop.Item]) -> Array:
	return stock.map(func(it: Shop.Item) -> Dictionary: return it.to_dict() if it else {})


func test_reroll_cost_formula() -> void:
	assert_eq(Shop.reroll_cost(0, 0), 75)
	assert_eq(Shop.reroll_cost(1, 0), 105)
	assert_eq(Shop.reroll_cost(2, 0), 147)
	assert_eq(Shop.reroll_cost(0, 5), roundi(75 * 1.4))
	assert_eq(Shop.reroll_cost(3, 4), roundi(75.0 * pow(1.4, 3) * 1.32))
	assert_eq(Shop.reroll_cost(0, 0, 0.7), roundi(75 * 0.7), "Cheap Reroll")
	assert_eq(Shop.reroll_cost(0, 0, 0.0), 1, "never below 1")
	RunState.money = 10000
	var before: int = RunState.money
	assert_true(RunState.reroll())
	assert_true(RunState.reroll())
	assert_eq(before - RunState.money, 75 + 105, "each paid reroll costs more")
	while RunState.region() == 0:
		_step(load(Mech.STATS_PATH) as MechStats)
	assert_eq(RunState.shop.rerolls, 0, "an automatic refresh starts a new cycle")
	assert_eq(RunState.reroll_cost(), Shop.reroll_cost(0, RunState.depth))


func test_lock_blocks_paid_and_automatic_refresh() -> void:
	var stats: MechStats = load(Mech.STATS_PATH) as MechStats
	RunState.money = 10000
	var stock: Array = _ids(RunState.shop.stock)
	RunState.shop.locked = true
	assert_false(RunState.reroll(), "no paid reroll while locked")
	assert_eq(RunState.money, 10000, "and nothing is charged")
	while not RunState.complete:
		_step(stats)
	assert_eq(RunState.region(), 2)
	assert_eq(_ids(RunState.shop.stock), stock, "region changes skip the refresh while locked")
	RunState.shop.locked = false
	assert_true(RunState.reroll(), "unlocking allows it again")
	assert_ne(_ids(RunState.shop.stock), stock)


func test_unbought_stock_persists_and_bought_slots_stay_empty() -> void:
	var stats: MechStats = load(Mech.STATS_PATH) as MechStats
	RunState.money = 100000
	var stock: Array = _ids(RunState.shop.stock)
	assert_true(RunState.buy(0))
	assert_false(RunState.buy(0), "a bought slot is empty")
	_step(stats)
	_step(stats)
	assert_eq(RunState.region(), 0)
	assert_null(RunState.shop.stock[0], "not refilled within the region")
	assert_eq(_ids(RunState.shop.stock).slice(1), stock.slice(1), "the rest stays")
	while RunState.region() == 0:
		_step(stats)
	assert_not_null(RunState.shop.stock[0], "a new region refreshes the stock")


func test_stock_is_deterministic_across_save_and_load() -> void:
	RunState.money = 10000
	RunState.reroll()
	RunState.buy(2)
	var stock: Array = _ids(RunState.shop.stock)
	assert_eq(SaveManager.save_run(), OK)
	RunState.reroll()
	var next: Array = _ids(RunState.shop.stock)
	RunState.new_run(1)
	assert_true(SaveManager.load_run())
	assert_eq(_ids(RunState.shop.stock), stock, "the same stock after a reload")
	RunState.reroll()
	assert_eq(_ids(RunState.shop.stock), next, "and the same reroll")
	assert_eq(Shop.generate(5, 3, 2, 0.0, 0, [], false).map(func(it: Shop.Item) -> Dictionary: return it.to_dict()),
		Shop.generate(5, 3, 2, 0.0, 0, [], false).map(func(it: Shop.Item) -> Dictionary: return it.to_dict()),
		"hash(run seed, index) fixes the stock")


func test_rarity_frequencies_match_weights() -> void:
	for depth: int in [0, 10]:
		var w: PackedFloat32Array = Shop.rarity_weights(depth, 0.0, 0)
		var total: float = 0.0
		for x: float in w:
			total += x
		var counts: Array[int] = [0, 0, 0, 0, 0]
		var n: int = 0
		for g: int in 2000:
			for it: Shop.Item in Shop.generate(1, g, depth, 0.0, 0, [], false):
				if it.kind == Shop.Kind.MODULE:
					counts[it.rarity()] += 1
					n += 1
		for i: int in w.size():
			assert_almost_eq(float(counts[i]) / n, w[i] / total, 0.02, "depth %d rarity %d (%d modules)" % [depth, i, n])


func test_luck_and_pity_shift_weights_to_rare() -> void:
	var w0: PackedFloat32Array = Shop.rarity_weights(0, 0.0, 0)
	var lucky: PackedFloat32Array = Shop.rarity_weights(0, 0.15, 0)
	assert_lt(lucky[0], w0[0])
	assert_gt(lucky[2], w0[2])
	assert_eq(lucky[4], 0.0, "no legendaries at depth 0, even lucky")
	assert_gt(Shop.rarity_weights(0, 0.0, 3)[2], w0[2])


func test_pity_caps_the_dry_streak() -> void:
	var s := Shop.new()
	var streak: int = 0
	var longest: int = 0
	for g: int in 10000:
		s.refresh(9, 0, 0.0, [], false)
		var rare: bool = s.stock.any(func(it: Shop.Item) -> bool: return it.kind == Shop.Kind.MODULE and it.rarity() >= ItemCatalog.Rarity.RARE)
		streak = 0 if rare else streak + 1
		longest = maxi(longest, streak)
	assert_lte(longest, cfg.pity_max, "never more than pity_max shops without a Rare+")
	assert_gt(longest, 0)


func test_variety_rules() -> void:
	for g: int in 3000:
		var stock: Array[Shop.Item] = Shop.generate(3, g, g % 12, 0.3, g % 6, [], g % 5 == 0)
		var per_slot: Dictionary = {}
		var other: int = 0
		var legendary: int = 0
		for it: Shop.Item in stock.slice(0, cfg.shop_slots):
			if it.kind != Shop.Kind.MODULE:
				other += 1
				continue
			per_slot[it.module.def().slot] = int(per_slot.get(it.module.def().slot, 0)) + 1
			legendary += int(it.rarity() == ItemCatalog.Rarity.LEGENDARY)
		assert_gte(other, 1, "at least one relic or consumable")
		assert_lte(legendary, cfg.max_legendary)
		for k: Variant in per_slot:
			assert_lte(int(per_slot[k]), cfg.max_same_slot)
		if g % 5 == 0:
			assert_eq(stock.size(), cfg.shop_slots + 1, "the Black Market's sixth slot")
			var bm: Shop.Item = stock[cfg.shop_slots]
			assert_true(bm.cursed and bm.rarity() >= ItemCatalog.Rarity.EPIC)
			assert_true(bm.module.affixes().any(func(a: AffixDef) -> bool: return a.cursed))


func test_owned_relics_are_not_offered_again() -> void:
	var owned: Array[StringName] = []
	for r: RelicDef in ItemCatalog.get_catalog().relics:
		owned.append(r.id)
	for g: int in 300:
		for it: Shop.Item in Shop.generate(2, g, 3, 0.0, 0, owned, false):
			assert_ne(it.kind, Shop.Kind.RELIC)


func test_buy_and_sell() -> void:
	RunState.money = 0
	assert_false(RunState.buy(0), "not without the money")
	var i: int = RunState.shop.stock.find(RunState.shop.stock.filter(func(x: Shop.Item) -> bool: return x.kind == Shop.Kind.MODULE)[0])
	var it: Shop.Item = RunState.shop.stock[i]
	RunState.money = 10000
	RunState.relics.assign([&"haggler"])
	assert_eq(RunState.price(it), roundi(it.price * 0.9), "Haggler: -10%")
	assert_true(RunState.buy(i))
	assert_eq(RunState.money, 10000 - roundi(it.price * 0.9))
	assert_true(RunState.inventory.has(it.module))
	var m: ModuleInstance = it.module
	var value: int = RunState.sell_value(m)
	assert_eq(value, roundi(Shop.module_price(m, RunState.depth) * 0.5), "sells for half")
	var money: int = RunState.money
	RunState.sell(m)
	assert_eq(RunState.money, money + value)
	assert_false(RunState.inventory.has(m))


func test_payout_relics_and_consumables() -> void:
	var stats: MechStats = load(Mech.STATS_PATH) as MechStats
	RunState.money = 0
	var pay: int = RunState.win_mission(stats, 0)
	assert_between(pay, roundi(cfg.payout_base * 0.8), roundi(cfg.payout_base * 1.2), "early missions pay 800 to 1,200")
	assert_eq(RunState.depth, 1)
	RunState.relics.assign([&"deep_pockets", &"scrap_collector"])
	RunState.money = 1000
	RunState.consumables.assign([&"ammo_pack"])
	var pay2: int = RunState.win_mission(stats, 10)
	var base2: float = cfg.payout_base + cfg.payout_per_depth
	assert_between(pay2, roundi(base2 * 0.8) + 150 + 100, roundi(base2 * 1.2) + 150 + 100, "scrap and interest")
	assert_eq(RunState.consumables.size(), 0, "used up by the mission")
	RunState.consumables.assign([&"power_cell", &"armor_patch"])
	var s: MechStats = StatResolver.resolve(stats, RunState.loadout, RunState.relics, RunState.consumables)
	assert_eq(s.reactor_output, stats.reactor_output + 25.0)
	assert_eq(s.components[0].max_hp, stats.components[0].max_hp + 120.0)


func test_repair_bay() -> void:
	var stats: MechStats = load(Mech.STATS_PATH) as MechStats
	var integrity := MechIntegrity.new(stats, 3)
	integrity.apply(&"torso", 600.0, DamageInfo.Type.KINETIC)
	var mech: Dictionary = JSON.parse_string(JSON.stringify(integrity.to_dict())) as Dictionary
	var lost: float = RepairBay.missing(stats, mech, &"torso")
	assert_gt(lost, 0.0)
	assert_eq(RepairBay.cost(stats, mech, &"torso", 0), ceili(lost * cfg.repair_hp_price))
	assert_gt(RepairBay.cost(stats, mech, &"torso", 5), RepairBay.cost(stats, mech, &"torso", 0), "dearer deeper")
	assert_eq(RepairBay.cost(stats, mech, &"legs", 0), 0)
	var parts: int = 0
	for p: StringName in RepairBay.parts(stats):
		parts += RepairBay.cost(stats, mech, p, 0)
	assert_eq(RepairBay.full_cost(stats, mech, 0), roundi(parts * cfg.full_repair_discount), "a full repair is cheaper")
	RepairBay.repair(stats, mech, &"torso")
	assert_eq(RepairBay.missing(stats, mech, &"torso"), 0.0)
	var back := MechIntegrity.new(stats, 3)
	back.load_dict(mech)
	assert_eq(back.hp[&"torso"], stats.components.filter(func(c: MechComponentStats) -> bool: return c.id == &"torso")[0].max_hp)
	assert_false(back.plate_gone(&"torso"))
	RepairBay.repair_all(stats, mech)
	assert_eq(RepairBay.full_cost(stats, mech, 0), 0)
	assert_eq(RepairBay.full_cost(stats, {}, 3), 0, "an undamaged mech costs nothing")


func test_old_saves_migrate_to_a_shop() -> void:
	var old: Dictionary = {"version": 3, "data": {"rng": {}, "depth": 2, "money": 10, "mech": {}, "loadout": {}, "inventory": [],
		"relics": []}}
	var d: Dictionary = SaveManager.migrate(old)["data"]
	assert_eq(int(d["missions"]), 2)
	assert_eq(d["consumables"], [])
	assert_eq(Shop.from_dict(d["shop"] as Dictionary).stock.size(), 0)


func test_losing_ends_the_run() -> void:
	assert_eq(SaveManager.save_run(), OK)
	RunState.end_run()
	assert_false(RunState.active)
	assert_false(SaveManager.has_run(), "a destroyed mech ends the run and its save")


## Travels to the first next node and clears it (a mission won).
func _step(stats: MechStats) -> void:
	RunState.choose(RunState.choices()[0])
	if RunState.current().combat():
		RunState.win_mission(stats, 0)
	else:
		RunState.clear_node()
