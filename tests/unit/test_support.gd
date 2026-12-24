extends GutTest
## Spec v2 10 / M16: the support deck (cooldowns, charges, cooldown cuts,
## the Hail Mary once per run), the catalog, the tactical table's map,
## supports in the shop and the save.


func before_each() -> void:
	SaveManager.run_path = "user://test_saves/support_run.json"
	RunState.new_run(5)


func after_each() -> void:
	SaveManager.clear_run()
	RunState.active = false


func _deck(ids: Array[StringName], size: int = 3, used: Array[StringName] = []) -> SupportDeck:
	var d := SupportDeck.new()
	d.setup(ids, size, used)
	return d


func test_catalog() -> void:
	var cat := ItemCatalog.get_catalog()
	assert_eq(cat.supports.size(), 12, "the twelve vertical-slice supports")
	var ids: Array[StringName] = []
	for d: SupportDef in cat.supports:
		assert_false(ids.has(d.id), "%s is unique" % d.id)
		ids.append(d.id)
		assert_gt(d.price, 0.0, "%s has a price" % d.id)
		assert_true(d.call_delay > 0.0, "%s takes time to arrive" % d.id)
	for id: StringName in cat.starter_deck:
		assert_not_null(cat.support(id), "starter %s exists" % id)
	assert_true(cat.support(&"hail_mary").once_per_run)
	assert_true(cat.support(&"danger_close").danger_close)


func test_cooldown() -> void:
	var d: SupportDeck = _deck([&"artillery"])
	assert_true(d.ready(0))
	assert_eq(d.use(0).id, &"artillery")
	assert_false(d.ready(0))
	assert_null(d.use(0), "nothing while it cools down")
	assert_eq(d.status(0), "%ds" % roundi(d.slots[0].def.cooldown))
	d.update(d.slots[0].def.cooldown - 0.1)
	assert_false(d.ready(0))
	d.update(0.2)
	assert_true(d.ready(0))
	assert_eq(d.status(0), "READY")


func test_charges() -> void:
	var d: SupportDeck = _deck([&"repair_drone"])
	var def: SupportDef = d.slots[0].def
	assert_eq(def.charges, 2)
	assert_eq(d.status(0), "READY x2")
	for i: int in def.charges:
		assert_not_null(d.use(i * 0))
		d.update(def.cooldown)
	assert_false(d.ready(0), "out of charges")
	assert_eq(d.status(0), "SPENT")


func test_cooldown_cuts() -> void:
	var d: SupportDeck = _deck([&"artillery", &"carpet_bomb"])
	d.use(0)
	d.use(1)
	d.reduce(0.25)
	assert_almost_eq(d.slots[0].cooldown_left, d.slots[0].def.cooldown * 0.75, 0.001)
	assert_almost_eq(d.slots[1].cooldown_left, d.slots[1].def.cooldown * 0.75, 0.001)


func test_hail_mary_once_per_run() -> void:
	var d: SupportDeck = _deck([&"hail_mary", &"artillery"])
	assert_true(d.ready(0))
	assert_not_null(d.use(0))
	assert_true(d.spent)
	assert_false(d.ready(1), "the Hail Mary spends the whole deck for the mission")
	assert_eq(d.status(1), "SPENT")
	var next: SupportDeck = _deck([&"hail_mary", &"artillery"], 3, d.used_once)
	assert_false(next.ready(0), "never again this run")
	assert_true(next.ready(1), "the rest of the deck is back next mission")


func test_deck_size_and_the_relic() -> void:
	assert_eq(_deck([&"artillery", &"napalm", &"emp_shell", &"flare_shells"]).slots.size(), 3)
	var base: MechStats = load(Mech.STATS_PATH) as MechStats
	var s: MechStats = StatResolver.resolve(base, Loadout.starter(), [&"extra_support_slot"] as Array[StringName])
	assert_eq(s.support_slots, base.support_slots + 1)


func test_the_tactical_map_inverts_the_radar() -> void:
	var origin := Vector3(120.0, 0.0, -40.0)
	var size := Vector2(CockpitScreen.SIZE)
	var k: float = size.y * 0.5 / CockpitScreen.RADAR_RANGE
	for yaw: float in [0.0, 0.7, -2.4]:
		var world := Vector3(180.0, 0.0, -170.0)
		var px: Vector2 = Vector2(size.x * 0.5, size.y * 0.55) + CockpitScreen._local(world, origin, yaw) * k
		assert_almost_eq(CockpitScreen.radar_world(px, origin, yaw).distance_to(world), 0.0, 0.01)


func test_the_shop_sells_supports() -> void:
	var seen: int = 0
	for i: int in 200:
		for it: Shop.Item in Shop.generate(9, i, 3, 0.0, 0, [], false):
			seen += int(it.kind == Shop.Kind.SUPPORT)
	assert_gt(seen, 20, "supports turn up in the shop")
	var it := Shop.Item.new()
	it.kind = Shop.Kind.SUPPORT
	it.id = &"napalm"
	it.price = 400
	RunState.shop.stock[0] = it
	RunState.money = 1000
	assert_true(RunState.buy(0))
	assert_eq(RunState.supports[RunState.supports.size() - 1], &"napalm")
	assert_eq(RunState.money, 600)
	RunState.deck_first(RunState.supports.size() - 1)
	assert_eq(RunState.supports[0], &"napalm", "moved into the deck")
	RunState.sell_support(0)
	assert_false(RunState.supports.has(&"napalm"))
	assert_gt(RunState.money, 600)


func test_save_round_trip_and_migration() -> void:
	RunState.supports.append(&"hail_mary")
	RunState.used_once.append(&"hail_mary")
	assert_eq(SaveManager.save_run(), OK)
	RunState.new_run(6)
	assert_true(SaveManager.load_run())
	assert_true(RunState.supports.has(&"hail_mary"))
	assert_eq(RunState.used_once, [&"hail_mary"] as Array[StringName])
	var old: Dictionary = {"version": 4, "data": {}}
	var d: Dictionary = SaveManager.migrate(old)["data"]
	assert_eq(d["supports"], ["artillery", "repair_drone"])
	assert_eq(d["used_once"], [])


func test_aircraft_climb_over_the_towers_on_their_way() -> void:
	var u: SupportUnit = autofree(SupportUnit.new())
	u._start = Vector3(0.0, SupportUnit.ALTITUDE, 0.0)
	u._roofs = [Vector2(600.0, 230.0), Vector2(700.0, 120.0)] as Array[Vector2]
	assert_eq(u._altitude(0.0), SupportUnit.ALTITUDE)
	assert_eq(u._altitude(600.0), 230.0)
	assert_gte(u._altitude(700.0), 120.0)
	for x: int in range(0, 1200, 20):
		assert_almost_eq(u._altitude(x + 20.0), u._altitude(x), 20.0 * SupportUnit.CLIMB + 0.01, "no jumps")
