extends GutTest
## Spec v2 M18: the node map (determinism, shape, connectivity), travelling
## it (choices, pending nodes, regions, the depot, events, the Black
## Market, payouts by node, the apex completing the run, saving), mission
## objectives and bonus objectives, and node difficulty.

var cfg: RunMapConfig = RunMapConfig.get_config()
var stats: MechStats = load(Mech.STATS_PATH) as MechStats
var _run_path: String


func before_each() -> void:
	_run_path = SaveManager.run_path
	SaveManager.run_path = "user://test_saves/run_map.json"
	RunState.new_run(11)


func after_each() -> void:
	SaveManager.clear_run()
	SaveManager.run_path = _run_path
	RunState.active = false
	RunState.mech = {}


func _shape(m: RunMap) -> Array:
	return m.nodes.map(func(n: RunMap.MapNode) -> Array:
		return [n.type, n.region, n.row, n.lane, Array(n.next), n.mission, n.bonus, n.size, n.node_seed, n.event])


func test_same_seed_same_map() -> void:
	assert_eq(_shape(RunMap.generate(5)), _shape(RunMap.generate(5)))
	assert_ne(_shape(RunMap.generate(5)), _shape(RunMap.generate(6)))
	var d: Dictionary = RunState.to_dict()
	var before: Array = _shape(RunState.map)
	RunState.new_run(12)
	RunState.from_dict(d)
	assert_eq(_shape(RunState.map), before, "a loaded run has its map back")


func test_shape_and_connectivity_over_many_seeds() -> void:
	var counts: Dictionary = {}
	for s: int in 300:
		var m: RunMap = RunMap.generate(s)
		var last: int = m.rows.size() - 1
		assert_eq(m.rows[last].size(), 1, "one Apex Hunt")
		assert_eq(m.nodes[m.rows[last][0]].type, RunMap.Type.APEX)
		var per_region: Dictionary = {}
		for i: int in m.nodes.size():
			var n: RunMap.MapNode = m.nodes[i]
			counts[n.type] = int(counts.get(n.type, 0)) + 1
			if n.type != RunMap.Type.APEX:
				per_region[n.region] = maxi(int(per_region.get(n.region, 0)), n.row + 1)
			if n.row == 0:
				assert_eq(n.type, RunMap.Type.HUNT, "the run opens with a Hunt")
			if n.row < cfg.elite_row:
				assert_ne(n.type, RunMap.Type.ELITE)
			if n.row < cfg.service_row:
				assert_true(n.combat())
			if n.row < last:
				assert_false(n.next.is_empty(), "every node goes on")
			for j: int in n.next:
				assert_eq(m.nodes[j].row, n.row + 1, "links go one row on")
		for r: int in last:
			assert_between(m.rows[r].size(), cfg.width.x, cfg.width.y)
		var rows: int = 0
		for g: int in cfg.regions:
			var n_rows: int = int(per_region[g]) - rows
			assert_between(n_rows, cfg.rows.x, cfg.rows.y, "rows in region %d" % g)
			rows += n_rows
		# Every node can be reached from the first row and leads to the apex.
		var reached: Dictionary = {}
		for i: int in m.rows[0]:
			reached[i] = true
		for r: int in last:
			for i: int in m.rows[r]:
				if reached.has(i):
					for j: int in m.nodes[i].next:
						reached[j] = true
		assert_eq(reached.size(), m.nodes.size(), "seed %d: every node is reachable" % s)
	for t: int in RunMap.Type.size():
		assert_gt(int(counts.get(t, 0)), 0, "%s nodes appear" % RunMap.TYPE_NAMES[t])


func test_travel_choices_pending_and_regions() -> void:
	assert_eq(RunState.choices(), RunState.map.rows[0])
	assert_false(RunState.choose(RunState.map.rows[1][0]), "only a next node")
	var first: int = RunState.choices()[0]
	assert_true(RunState.choose(first))
	assert_true(RunState.choices().is_empty(), "no choice while a node is pending")
	assert_eq(RunState.current(), RunState.map.nodes[first])
	RunState.win_mission(stats, 0)
	assert_null(RunState.current())
	assert_eq(RunState.depth, 1)
	assert_eq(RunState.choices(), RunState.map.nodes[first].next)
	var regions: Array[int] = []
	while not RunState.complete:
		RunState.choose(RunState.choices()[0])
		regions.append(RunState.region())
		if RunState.current().combat():
			RunState.win_mission(stats, 0)
		else:
			RunState.clear_node()
	assert_eq(regions.back(), cfg.regions - 1)
	for i: int in regions.size() - 1:
		assert_true(regions[i + 1] - regions[i] in [0, 1], "regions in order")
	assert_true(RunState.choices().is_empty(), "nothing after the apex")


## Travels straight to the first node of `type` (made the only way in).
func _go(type: RunMap.Type) -> int:
	for i: int in RunState.map.nodes.size():
		if RunState.map.nodes[i].type == type:
			RunState.path.clear()
			RunState.pending = false
			RunState.map.rows[0] = PackedInt32Array([i])
			assert_true(RunState.choose(i))
			return i
	fail_test("no %s node" % RunMap.TYPE_NAMES[type])
	return -1


func _first_map_with(type: RunMap.Type) -> void:
	for s: int in 50:
		RunState.new_run(s)
		if RunState.map.nodes.any(func(n: RunMap.MapNode) -> bool: return n.type == type):
			return


func test_repair_depot_heals_for_free() -> void:
	_first_map_with(RunMap.Type.DEPOT)
	RunState.damage_mech(0.5)
	var hp: float = RepairBay.hp(stats, RunState.mech, &"torso")
	assert_almost_eq(hp, RepairBay.max_hp(stats, &"torso") * 0.5, 1.0, "events can wear the mech down")
	var money: int = RunState.money
	_go(RunMap.Type.DEPOT)
	RunState.use_depot()
	assert_almost_eq(RepairBay.hp(stats, RunState.mech, &"torso"), hp + RepairBay.max_hp(stats, &"torso") * cfg.depot_heal, 1.0)
	assert_eq(RunState.money, money, "free")
	assert_false(RunState.pending)


func test_damage_never_destroys() -> void:
	RunState.damage_mech(2.0)
	for p: StringName in RepairBay.parts(stats):
		assert_gt(RepairBay.hp(stats, RunState.mech, p), 0.0, "%s survives" % p)


func test_events_resolve_from_the_loot_stream() -> void:
	_first_map_with(RunMap.Type.EVENT)
	var i: int = _go(RunMap.Type.EVENT)
	var d: Dictionary = RunState.to_dict()
	var text: String = RunState.resolve_event(0)
	var after: Array = [RunState.money, RunState.relics.duplicate(), RunState.mech.duplicate(true)]
	assert_ne(text, "")
	assert_false(RunState.pending, "an event clears its node")
	RunState.from_dict(d)
	assert_eq(RunState.resolve_event(0), text, "the same outcome after a reload")
	assert_eq([RunState.money, RunState.relics, RunState.mech], after)
	var e: EventDef = cfg.event(RunState.map.nodes[i].event)
	for k: int in e.choices.size():
		assert_ne(e.choices[k].label, "")
		assert_true(e.choices[k].win_text != "" and (e.choices[k].chance >= 1.0 or e.choices[k].lose_text != ""))


func test_event_cost_must_be_paid() -> void:
	RunState.new_run(1)
	RunState.map.nodes[0].type = RunMap.Type.EVENT
	RunState.map.nodes[0].event = &"broker"
	RunState.path.assign([0])
	RunState.pending = true
	RunState.money = 100
	assert_eq(RunState.resolve_event(0), "", "300 cr crate refused at 100 cr")
	assert_true(RunState.pending)
	RunState.money = 1000
	assert_ne(RunState.resolve_event(0), "")
	assert_eq(RunState.money, 700)


func test_black_market_has_its_own_risky_shop() -> void:
	_first_map_with(RunMap.Type.MARKET)
	_go(RunMap.Type.MARKET)
	var stock: Array = RunState.shop.to_dict()["stock"]
	assert_not_null(RunState.market)
	assert_eq(RunState.market.stock.size(), EconomyConfig.get_config().shop_slots + 1)
	assert_true(RunState.market.stock.back().cursed, "a sixth, cursed slot")
	assert_ne(RunState.market.to_dict()["stock"], stock, "not the run's shop")
	RunState.money = 100000
	assert_true(RunState.buy(5, RunState.market))
	var d: Dictionary = RunState.to_dict()
	RunState.from_dict(JSON.parse_string(JSON.stringify(d)) as Dictionary)
	assert_null(RunState.market.stock[5], "saved with the purchase")
	RunState.clear_node()
	assert_null(RunState.market, "gone once left")
	assert_eq(RunState.shop.to_dict()["stock"], stock)


func test_payout_by_node_type_bonus_and_apex() -> void:
	var pays: Dictionary = {}
	for type: RunMap.Type in [RunMap.Type.HUNT, RunMap.Type.ELITE, RunMap.Type.APEX]:
		RunState.new_run(3)
		RunState.map.nodes[0].type = type
		RunState.choose(0)
		pays[type] = RunState.win_mission(stats, 0)
		assert_eq(RunState.complete, type == RunMap.Type.APEX)
	assert_gt(int(pays[RunMap.Type.ELITE]), int(pays[RunMap.Type.HUNT]))
	assert_gt(int(pays[RunMap.Type.APEX]), int(pays[RunMap.Type.ELITE]))
	assert_gt(RunState.payout_estimate(0), 0)
	RunState.new_run(3)
	RunState.choose(0)
	var a: int = RunState.win_mission(stats, 0)
	RunState.new_run(3)
	RunState.choose(0)
	var bonus: int = RunState.bonus_pay()
	assert_eq(RunState.win_mission(stats, 0, bonus), a + bonus, "a met bonus adds bonus_pay")


func test_node_difficulty_scales_the_monster() -> void:
	var n: RunMap.MapNode = RunState.map.nodes[0]
	n.size = 0
	var hunt: MonsterStats = MonsterGenerator.for_node(n)
	n.type = RunMap.Type.ELITE
	var elite: MonsterStats = MonsterGenerator.for_node(n)
	assert_almost_eq(elite.parts[0].max_hp, hunt.parts[0].max_hp * cfg.elite_hp_mult, 0.01)
	assert_almost_eq(elite.attacks[0].damage, hunt.attacks[0].damage * cfg.elite_damage_mult, 0.01)
	n.type = RunMap.Type.CONTRACT
	n.mission = &"survive"
	var survive: MonsterStats = MonsterGenerator.for_node(n)
	assert_almost_eq(survive.attack_interval[0], hunt.attack_interval[0] / cfg.mission(&"survive").aggression, 0.001, "relentless")
	for m: RunMap in [RunMap.generate(1), RunMap.generate(2)]:
		for x: RunMap.MapNode in m.nodes:
			if x.type == RunMap.Type.ELITE:
				assert_gt(x.size, 0, "an Elite is never the smallest class")
			if x.type == RunMap.Type.APEX:
				assert_eq(x.size, cfg.apex_size)
	RunState.choose(0)
	assert_eq(MonsterGenerator.for_mission().display_name, MonsterGenerator.for_node(RunState.map.nodes[0]).display_name,
		"the mission fields the node's monster")


func test_old_saves_migrate_to_the_map() -> void:
	var d: Dictionary = RunState.to_dict()
	for k: String in ["path", "pending", "market", "complete"]:
		d.erase(k)
	var up: Dictionary = SaveManager.migrate({"version": 6, "data": d})["data"]
	RunState.from_dict(up)
	assert_eq(RunState.choices(), RunState.map.rows[0], "an old run starts the map")


# --- objectives -----------------------------------------------------------------

func test_defend_site_wears_down_only_near() -> void:
	var o := MissionObjective.new(cfg.mission(&"defend"))
	o.update(10.0, o.def.radius + 1.0)
	assert_eq(o.site_hp, o.def.site_hp, "far: untouched")
	o.update(1.0, o.def.radius - 1.0)
	assert_almost_eq(o.site_hp, o.def.site_hp - o.def.site_dps, 0.01)
	while o.state == MissionObjective.State.RUNNING:
		o.update(1.0, 0.0)
	assert_eq(o.state, MissionObjective.State.LOST)
	assert_eq(o.reason, &"site_destroyed")
	assert_eq(o.status(), "DEFEND THE SITE  0%")


func test_evacuation_progress_stalls_and_overruns() -> void:
	var def: MissionDef = cfg.mission(&"evacuation")
	var o := MissionObjective.new(def)
	o.update(def.duration * 0.5, 500.0)
	assert_almost_eq(o.progress, 0.5, 0.001)
	o.update(def.overrun_time * 0.5, 0.0)
	assert_almost_eq(o.progress, 0.5, 0.001, "stalled while the monster is near")
	assert_string_contains(o.status(), "STALLED")
	o.update(def.duration * 0.5, 500.0)
	assert_eq(o.state, MissionObjective.State.WON, "the convoys get out")
	var lost := MissionObjective.new(def)
	lost.update(def.overrun_time + 0.1, 0.0)
	assert_eq(lost.state, MissionObjective.State.LOST)
	assert_eq(lost.reason, &"evac_overrun")


func test_intercept_and_survive() -> void:
	var o := MissionObjective.new(cfg.mission(&"intercept"))
	o.update(60.0, o.def.radius + 50.0)
	assert_eq(o.state, MissionObjective.State.RUNNING)
	assert_eq(o.status(), "LANDMARK  50 M")
	o.update(0.1, o.def.radius - 0.5)
	assert_eq(o.reason, &"landmark_reached")
	var s := MissionObjective.new(cfg.mission(&"survive"))
	s.update(s.def.duration - 61.0, 0.0)
	assert_eq(s.status(), "EXTRACTION IN 1:01")
	s.update(61.0, 0.0)
	assert_eq(s.state, MissionObjective.State.WON)
	var h := MissionObjective.new(cfg.mission(&"hunt"))
	h.update(10000.0, 0.0)
	assert_eq(h.state, MissionObjective.State.RUNNING, "a hunt ends only with the kill")


func test_bonus_objectives() -> void:
	assert_true(MissionObjective.bonus_met(&"sever", cfg.sever_count, 999.0, 3, 0.0))
	assert_false(MissionObjective.bonus_met(&"sever", cfg.sever_count - 1, 0.0, 0, 1.0))
	assert_true(MissionObjective.bonus_met(&"fast", 0, cfg.fast_time, 1, 0.0))
	assert_false(MissionObjective.bonus_met(&"fast", 9, cfg.fast_time + 1.0, 0, 1.0))
	assert_true(MissionObjective.bonus_met(&"no_repair", 0, 999.0, 0, 0.0))
	assert_false(MissionObjective.bonus_met(&"no_repair", 9, 0.0, 1, 1.0))
	assert_true(MissionObjective.bonus_met(&"site_full", 0, 999.0, 3, 1.0))
	assert_false(MissionObjective.bonus_met(&"site_full", 9, 0.0, 0, 0.99))
	for m: MissionDef in cfg.missions:
		for b: StringName in m.bonuses:
			assert_ne(MissionObjective.bonus_text(b), "", "%s has a text" % b)
			if b == &"site_full":
				assert_eq(m.kind, MissionDef.Kind.DEFEND, "only a site can be kept whole")
