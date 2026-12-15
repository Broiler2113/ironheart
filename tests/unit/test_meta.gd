extends GutTest
## M20 (spec v2 5.7): pilot XP and levels, unlocks, the meta save and its
## migration, the New Run choices (chassis, perks, paint) and the Heat
## modifiers on the run, the shop, repairs and the monsters.

var _meta: Dictionary
var _meta_path: String
var _run_path: String
var _cfg: MetaConfig


func before_each() -> void:
	_cfg = MetaConfig.get_config()
	_meta = MetaState.to_dict()
	_meta_path = SaveManager.meta_path
	_run_path = SaveManager.run_path
	SaveManager.meta_path = "user://test_saves/meta_m20.json"
	SaveManager.run_path = "user://test_saves/run_m20.json"
	MetaState.from_dict({"pilot_xp": 0, "unlocks": [], "heat_won": -1, "runs": 0, "wins": 0})


func after_each() -> void:
	DirAccess.remove_absolute(SaveManager.meta_path)
	SaveManager.clear_run()
	SaveManager.meta_path = _meta_path
	SaveManager.run_path = _run_path
	MetaState.from_dict(_meta)
	RunState.new_run(1)
	RunState.active = false


func test_levels_from_xp() -> void:
	assert_eq(_cfg.level_for(0), 0)
	assert_eq(_cfg.level_for(_cfg.level_xp - 1), 0)
	assert_eq(_cfg.level_for(_cfg.level_xp), 1)
	assert_eq(_cfg.level_for(_cfg.level_xp * 3), 2, "each level costs level_xp more than the last")


func test_a_run_earns_xp_and_a_win_opens_the_next_heat() -> void:
	var lost: Dictionary = MetaState.finish_run(false, 0, 5, 3, 1)
	assert_eq(int(lost["xp"]), 5 * _cfg.xp_node + 3 * _cfg.xp_kill + _cfg.xp_region, "a lost run still pays XP")
	assert_eq([MetaState.runs, MetaState.wins, MetaState.max_heat()], [1, 0, 0])
	var won: Dictionary = MetaState.finish_run(true, 2, 0, 0, 0)
	assert_eq(int(won["xp"]), roundi(_cfg.xp_win * (1.0 + 2.0 * _cfg.xp_heat)), "Heat scales the XP")
	assert_eq([MetaState.wins, MetaState.heat_won, MetaState.max_heat()], [1, 2, 3])


func test_unlocks_follow_the_pilot_level() -> void:
	var light: MetaUnlock = _cfg.find(&"chassis_light")
	assert_true(MetaState.has(_cfg.find(&"chassis_standard")), "level 0 unlocks are there from the start")
	assert_false(MetaState.has(light))
	var xp: int = 0
	for n: int in light.level:
		xp += _cfg.level_xp * (n + 1)
	var s: Dictionary = MetaState.finish_run(false, 0, ceili(float(xp) / _cfg.xp_node), 0, 0)
	assert_gte(int(s["level"]), light.level)
	assert_true(MetaState.has(light))
	assert_has((s["new"] as Array).map(func(u: MetaUnlock) -> StringName: return u.id), &"chassis_light", "reported as new")
	assert_false(MetaState.has(_cfg.find(&"heat_1")), "Heat opens by winning, not by level")


func test_meta_save_round_trip() -> void:
	MetaState.pilot_xp = 1234
	MetaState.heat_won = 1
	MetaState.runs = 4
	MetaState.wins = 1
	MetaState.refresh()
	var saved: Dictionary = MetaState.to_dict()
	assert_eq(SaveManager.save_meta(), OK)
	MetaState.from_dict({"pilot_xp": 0, "unlocks": [], "heat_won": -1, "runs": 0, "wins": 0})
	assert_true(SaveManager.load_meta())
	assert_eq(JSON.stringify(MetaState.to_dict()), JSON.stringify(saved))


func test_old_saves_migrate() -> void:
	var meta: Dictionary = SaveManager.migrate({"version": 7, "data": {"pilot_xp": 50, "unlocks": []}})["data"]
	assert_eq([meta["heat_won"], meta["runs"], meta["wins"]], [-1, 0, 0])
	RunState.new_run(3)
	var run: Dictionary = RunState.to_dict()
	for k: String in ["chassis", "perks", "heat", "paint"]:
		run.erase(k)
	var d: Dictionary = SaveManager.migrate({"version": 7, "data": run})["data"]
	RunState.from_dict(d)
	assert_eq([RunState.chassis, RunState.heat, RunState.paint], [RunState.DEFAULT_CHASSIS, 0, RunState.DEFAULT_PAINT])


func test_run_setup_saves_and_loads() -> void:
	RunState.new_run(3, &"chassis_heavy", [&"perk_medic"] as Array[StringName], 2, &"paint_olive")
	assert_eq(SaveManager.save_run(), OK)
	RunState.new_run(4)
	assert_true(SaveManager.load_run())
	assert_eq([RunState.chassis, RunState.perks, RunState.heat, RunState.paint],
		[&"chassis_heavy", [&"perk_medic"] as Array[StringName], 2, &"paint_olive"])


func test_chassis_perks_and_paint_change_the_mech() -> void:
	RunState.new_run(5)
	var base: MechStats = RunState.mech_stats()
	RunState.new_run(5, &"chassis_light", [&"perk_mechanic"] as Array[StringName], 0, &"paint_crimson")
	var light: MechStats = RunState.mech_stats()
	assert_almost_eq(light.cruise_speed / base.cruise_speed, 1.1, 0.001)
	assert_almost_eq(RepairBay.max_hp(light, &"torso") / RepairBay.max_hp(base, &"torso"), 0.85, 0.001)
	assert_eq(int(light.extra_repair_charges), int(base.extra_repair_charges) + 1, "Mechanic adds a repair charge")
	assert_eq(RunState.paint_color(), _cfg.find(&"paint_crimson").color)


func test_perk_effects() -> void:
	RunState.new_run(5, RunState.DEFAULT_CHASSIS, [&"perk_seed_money", &"perk_bargainer"] as Array[StringName])
	assert_eq(RunState.money, roundi(EconomyConfig.get_config().starting_money * 1.2))
	assert_almost_eq(RunState.effect(&"reroll_mult"), 0.75, 0.001)


func test_heat_levels_stack() -> void:
	RunState.new_run(9, RunState.DEFAULT_CHASSIS, [] as Array[StringName], 1)
	assert_almost_eq(RunState.effect(&"monster_hp_mult"), 1.15, 0.001)
	assert_almost_eq(RunState.effect(&"monster_speed_mult"), 1.0, 0.001, "Heat 2 is not on yet")
	RunState.new_run(9, RunState.DEFAULT_CHASSIS, [] as Array[StringName], 8)
	assert_almost_eq(RunState.effect(&"monster_hp_mult"), 1.15 * 1.15, 0.001, "Heat 1 and 8 both")
	assert_almost_eq(RunState.effect(&"luck"), -0.33, 0.001)
	assert_eq(RunState.money, roundi(EconomyConfig.get_config().starting_money * 0.7), "Lean start")


func test_heat_toughens_the_monsters() -> void:
	RunState.new_run(9)
	var n: RunMap.MapNode = RunState.map.nodes[0]
	var calm: MonsterStats = MonsterGenerator.for_node(n)
	RunState.heat = 8
	var hot: MonsterStats = MonsterGenerator.for_node(n)
	assert_almost_eq(hot.parts[0].max_hp / calm.parts[0].max_hp, 1.15 * 1.15, 0.001)
	assert_almost_eq(hot.attacks[0].damage / calm.attacks[0].damage, 1.15, 0.001)
	assert_almost_eq(hot.walk_speed / calm.walk_speed, 1.1, 0.001)
	assert_almost_eq(hot.adapt_build / calm.adapt_build, 1.5, 0.001)
	assert_eq(hot.adapt_cap, calm.adapt_cap, "full adaptation still cuts damage by the same 50%")


func test_heat_thins_the_shop_and_raises_repairs() -> void:
	var w: PackedFloat32Array = Shop.rarity_weights(3, 0.0, 0)
	var thin: PackedFloat32Array = Shop.rarity_weights(3, -0.33, 0)
	assert_almost_eq(thin[2] + thin[3] + thin[4], (w[2] + w[3] + w[4]) * 0.67, 0.001)
	assert_almost_eq(thin[0] + thin[1] + thin[2] + thin[3] + thin[4], w[0] + w[1] + w[2] + w[3] + w[4], 0.001, "same total")
	RunState.new_run(9)
	var stats: MechStats = RunState.mech_stats()
	var integrity := MechIntegrity.new(stats, 0)
	integrity.apply(&"torso", 400.0, DamageInfo.Type.KINETIC)
	var damaged: Dictionary = integrity.to_dict()
	var cost: int = RepairBay.cost(stats, damaged, &"torso", 0)
	RunState.heat = 5
	assert_almost_eq(float(RepairBay.cost(stats, damaged, &"torso", 0)), cost * 1.25, 1.0)
