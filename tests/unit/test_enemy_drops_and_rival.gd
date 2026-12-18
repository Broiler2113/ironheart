extends GutTest
## Spec v2.1 X7 acceptance tests (Section 3.6, 3.7, 3.10):
## - Defeat drop rates match pilot tier (Rookie 8% .. Rival 100%) over 2000 trials.
## - Clean disarm guarantee (overkill <= 1.5x remaining HP) vs heavy overkill rejection.
## - Legendary rarity drops ONLY from Ace and Rival; locked MetaState modules never drop.
## - Monsters and player/non-enemy mechs NEVER drop modules.
## - Seed determinism and SalvageOffer keep-one + sell-rest credits economy.
## - RivalState node assignment (2-3 nodes), bounded resistance & escape escalation,
##   loadout validity, JSON round-trip, and SaveManager v9 -> v10 migration.
## - Mech missions (Duel, Skirmish, Raid Defence), SquadBuilder composition & determinism,
##   and deterministic ambush scheduling on non-mech combat nodes.


func _make_dummy_enemy(tier: int, loadout: Loadout = null) -> Mech:
	var m := Mech.new()
	m.is_enemy = true
	m.pilot_tier = tier
	m.loadout = loadout if loadout != null else Loadout.starter()
	return m


func test_drop_rates_match_pilot_tiers_over_2000_trials() -> void:
	var cfg: DropConfig = DropConfig.get_config()
	var trials: int = 2000
	for tier: int in 5:
		var m: Mech = _make_dummy_enemy(tier)
		var rng := RandomNumberGenerator.new()
		rng.seed = 4000 + tier * 97
		var hits: int = 0
		for _i: int in trials:
			var drops: Array[Dictionary] = DropResolver.resolve_mech_drops(m, 3, rng, cfg)
			if not drops.is_empty():
				hits += 1
		m.free()
		var observed: float = float(hits) / float(trials)
		var expected: float = cfg.rate_for_tier(tier)
		if tier == PilotProfile.Tier.RIVAL:
			assert_eq(hits, trials, "Rival defeat drop is 100% guaranteed")
		else:
			assert_almost_eq(observed, expected, 0.03,
				"tier %d empirical drop rate %.3f matches %.3f" % [tier, observed, expected])


func test_clean_disarm_guarantee_and_overkill_rejection() -> void:
	var cfg: DropConfig = DropConfig.get_config()
	var m: Mech = _make_dummy_enemy(PilotProfile.Tier.ROOKIE)
	var arm_mod: ModuleInstance = m.loadout.get_module(&"right_arm")
	assert_not_null(arm_mod)

	# Clean disarm (overkill <= 1.5) guarantees the disarmed module every time.
	m.clean_disarms = [{
		"component": &"right_arm",
		"slot": &"right_arm",
		"module": arm_mod,
		"overkill": 1.25,
	}]
	for s: int in 25:
		var rng := RandomNumberGenerator.new()
		rng.seed = 900 + s
		var drops: Array[Dictionary] = DropResolver.resolve_mech_drops(m, 2, rng, cfg)
		assert_gte(drops.size(), 1, "clean disarm guarantees at least 1 drop")
		assert_true(bool(drops[0]["guaranteed"]), "clean disarm marked guaranteed")
		assert_eq((drops[0]["module"] as ModuleInstance).def_id, arm_mod.def_id)

	# Excessive overkill (> 1.5) destroys the module -> no guaranteed clean disarm.
	m.clean_disarms = [{
		"component": &"right_arm",
		"slot": &"right_arm",
		"module": arm_mod,
		"overkill": 2.4,
	}]
	var guaranteed_hits: int = 0
	for s: int in 50:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1500 + s
		for d: Dictionary in DropResolver.resolve_mech_drops(m, 2, rng, cfg):
			if bool(d["guaranteed"]):
				guaranteed_hits += 1
	m.free()
	assert_eq(guaranteed_hits, 0, "overkill > clean_removal_overkill_limit forfeits clean disarm guarantee")


func test_legendary_only_from_ace_and_rival_and_respects_unlocks() -> void:
	var cfg: DropConfig = DropConfig.get_config()
	var cat: ItemCatalog = ItemCatalog.get_catalog()
	var eq_def: ModuleDef = cat.module(&"equalizer")
	assert_not_null(eq_def, "equalizer exists with rarity_max = LEGENDARY")
	var l := Loadout.new()
	l.equip(&"right_arm", ModuleInstance.roll(eq_def, ItemCatalog.Rarity.EPIC, 11))

	# Rookie, Regular, Veteran must NEVER drop Legendary even when carrying a Legendary-capable module.
	for tier: int in [PilotProfile.Tier.ROOKIE, PilotProfile.Tier.REGULAR, PilotProfile.Tier.VETERAN]:
		var m: Mech = _make_dummy_enemy(tier, l)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7100 + tier
		var leg_count: int = 0
		for _i: int in 500:
			for d: Dictionary in DropResolver.resolve_mech_drops(m, 6, rng, cfg):
				if (d["module"] as ModuleInstance).rarity == ItemCatalog.Rarity.LEGENDARY:
					leg_count += 1
		m.free()
		assert_eq(leg_count, 0, "tier %d never drops Legendary" % tier)

	# Ace and Rival CAN drop Legendary.
	for tier: int in [PilotProfile.Tier.ACE, PilotProfile.Tier.RIVAL]:
		var m: Mech = _make_dummy_enemy(tier, l)
		var rng := RandomNumberGenerator.new()
		rng.seed = 8100 + tier
		var leg_count: int = 0
		for _i: int in 500:
			for d: Dictionary in DropResolver.resolve_mech_drops(m, 6, rng, cfg):
				if (d["module"] as ModuleInstance).rarity == ItemCatalog.Rarity.LEGENDARY:
					leg_count += 1
		m.free()
		assert_gt(leg_count, 0, "tier %d produces Legendary drops" % tier)

	# Locked MetaState modules never drop until unlocked.
	var saved_unlocks: Array[String] = MetaState.unlocks.duplicate()
	MetaState.unlocks.clear()
	var locked_def: ModuleDef = cat.module(&"storm_heart")
	assert_not_null(locked_def)
	assert_ne(locked_def.unlock_id, &"")
	var locked_lo := Loadout.new()
	locked_lo.equip(&"back", ModuleInstance.roll(locked_def, ItemCatalog.Rarity.RARE, 22))
	var rival_m: Mech = _make_dummy_enemy(PilotProfile.Tier.RIVAL, locked_lo)
	var rng_l := RandomNumberGenerator.new()
	rng_l.seed = 42
	assert_eq(DropResolver.resolve_mech_drops(rival_m, 4, rng_l, cfg).size(), 0,
		"locked MetaState module does not drop")
	MetaState.unlocks.append(String(locked_def.unlock_id))
	rng_l.seed = 42
	assert_eq(DropResolver.resolve_mech_drops(rival_m, 4, rng_l, cfg).size(), 1,
		"unlocked MetaState module drops normally")
	rival_m.free()
	MetaState.unlocks = saved_unlocks


func test_monsters_and_non_enemy_mechs_never_drop() -> void:
	var cfg: DropConfig = DropConfig.get_config()
	var mon := Monster.new()
	var player := Mech.new()
	player.is_enemy = false
	player.pilot_tier = PilotProfile.Tier.RIVAL
	player.loadout = Loadout.starter()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	assert_eq(DropResolver.resolve_mech_drops(mon, 5, rng, cfg).size(), 0, "monsters never drop modules")
	assert_eq(DropResolver.resolve_mech_drops(player, 5, rng, cfg).size(), 0, "non-enemy mech never drops modules")
	var offer: SalvageOffer = DropResolver.resolve_fight([mon, player], 5, rng, cfg)
	assert_true(offer.is_empty(), "resolve_fight yields empty SalvageOffer for monster + player")
	mon.free()
	player.free()


func test_drop_determinism_and_salvage_offer_keep_one() -> void:
	var cfg: DropConfig = DropConfig.get_config()
	var m1: Mech = _make_dummy_enemy(PilotProfile.Tier.RIVAL)
	var m2: Mech = _make_dummy_enemy(PilotProfile.Tier.RIVAL)
	m1.clean_disarms = [{
		"component": &"right_arm",
		"slot": &"right_arm",
		"module": m1.loadout.get_module(&"right_arm"),
		"overkill": 1.1,
	}]
	m2.clean_disarms = [{
		"component": &"left_arm",
		"slot": &"left_arm",
		"module": m2.loadout.get_module(&"left_arm"),
		"overkill": 1.2,
	}]
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 5555
	rng_b.seed = 5555
	var offer_a: SalvageOffer = DropResolver.resolve_fight([m1, m2], 3, rng_a, cfg)
	var offer_b: SalvageOffer = DropResolver.resolve_fight([m1, m2], 3, rng_b, cfg)
	m1.free()
	m2.free()

	assert_eq(offer_a.size(), cfg.max_candidates, "SalvageOffer caps at max_candidates (3)")
	assert_eq(offer_a.size(), offer_b.size(), "same seed yields identical offer size")
	for i: int in offer_a.size():
		assert_eq(offer_a.candidates[i].def_id, offer_b.candidates[i].def_id, "deterministic candidate %d" % i)
		assert_eq(offer_a.sources[i], offer_b.sources[i])
	assert_true(offer_a.guaranteed[0], "guaranteed clean disarm sorted first")

	# Claiming index 1 adds it to RunState.inventory and credits the other two.
	RunState.new_run(77)
	var start_inv: int = RunState.inventory.size()
	var start_money: int = RunState.money
	var expected_credits: int = offer_a.candidate_sell_value(0, 3) + offer_a.candidate_sell_value(2, 3)
	var res: Dictionary = offer_a.claim(1, 3, true)
	assert_true(offer_a.resolved)
	assert_eq(offer_a.kept_index, 1)
	assert_eq(RunState.inventory.size(), start_inv + 1, "kept module added to RunState.inventory")
	assert_eq(RunState.inventory.back().def_id, offer_a.candidates[1].def_id)
	assert_eq(RunState.money, start_money + expected_credits, "unchosen candidates converted to sell credits")
	assert_eq(int(res["credits"]), expected_credits)
	assert_true(offer_a.claim(0, 3, true).is_empty(), "cannot claim salvage twice")


func test_rival_state_adaptation_bounds_and_roundtrip() -> void:
	var cfg: DropConfig = DropConfig.get_config()
	var map: RunMap = RunMap.generate(999)
	var r1: RivalState = RivalState.create(999, map)
	var r2: RivalState = RivalState.create(999, map)
	assert_eq(r1.callsign, r2.callsign, "Rival identity is deterministic for run_seed")
	assert_eq(r1.encounter_nodes, r2.encounter_nodes, "Rival nodes are deterministic")
	assert_gte(r1.encounter_nodes.size(), 2, "Rival assigned at least 2 nodes")
	assert_lte(r1.encounter_nodes.size(), 3, "Rival assigned at most 3 nodes")
	for idx: int in r1.encounter_nodes:
		var n: RunMap.MapNode = map.nodes[idx]
		assert_true(n.combat(), "Rival node %d is a combat node" % idx)
		assert_gt(n.row, 0, "Rival never spawns on row 0")
		assert_ne(n.type, RunMap.Type.APEX, "Rival never replaces Apex")

	# Record heavy plasma + kinetic player damage and test bounded resistances + escapes.
	r1.record_player_damage(DamageInfo.Type.PLASMA, 1200.0)
	r1.record_player_damage(DamageInfo.Type.KINETIC, 600.0)
	r1.record_player_damage(DamageInfo.Type.FIRE, 100.0)
	for _e: int in 10:
		r1.record_escape()
	var res: Dictionary = r1.resistances(cfg)
	assert_true(res.has(DamageInfo.Type.PLASMA), "Rival adapts to primary damage type")
	assert_true(res.has(DamageInfo.Type.KINETIC), "Rival adapts to secondary damage type")
	for k: Variant in res.keys():
		assert_lte(float(res[k]), cfg.rival_max_resist + 0.0001, "Rival resistance bounded by rival_max_resist")
	assert_almost_eq(r1.escape_strength_mult(cfg), 1.0 + cfg.rival_max_escape_bonus, 0.001,
		"Rival escape strength multiplier bounded by rival_max_escape_bonus")

	# Rival loadout validity.
	var base: MechStats = load(Mech.STATS_PATH) as MechStats
	var lo: Loadout = r1.build_loadout(4, 0)
	var st: MechStats = StatResolver.resolve(base, lo)
	assert_lte(st.loadout_weight, st.weight_capacity, "Rival loadout respects weight capacity")
	assert_lte(st.power_draw, st.reactor_output, "Rival loadout respects reactor output")

	# Dict roundtrip & SaveManager v9 -> v10 migration.
	var rt: RivalState = RivalState.from_dict(r1.to_dict(), 999, map)
	assert_eq(rt.callsign, r1.callsign)
	assert_eq(rt.escapes, r1.escapes)
	assert_eq(rt.encounter_nodes, r1.encounter_nodes)
	assert_eq(rt.adapted_types, r1.adapted_types)
	assert_almost_eq(float(rt.damage_by_type[DamageInfo.Type.PLASMA]), 1200.0, 0.01)

	var v9: Dictionary = {"version": 9, "data": {"depth": 1, "cockpit_id": "vanguard"}}
	var migrated: Dictionary = SaveManager.migrate(v9)
	assert_eq(int(migrated["version"]), SaveManager.VERSION)
	assert_true((migrated["data"] as Dictionary).has("rival"), "v9 -> v10 migration adds rival field")


func test_mech_missions_squad_builder_and_ambush() -> void:
	var rcfg: RunMapConfig = RunMapConfig.get_config()
	for id: StringName in [&"duel", &"skirmish", &"raid_defence"]:
		var md: MissionDef = rcfg.mission(id)
		assert_not_null(md, "mission %s exists in run_map.tres" % id)
		assert_true(md.is_mech_mission(), "mission %s reports is_mech_mission()" % id)
	assert_false(rcfg.mission(&"hunt").is_mech_mission())
	assert_false(rcfg.mission(&"defend").is_mech_mission())

	# SquadBuilder sizes & determinism.
	var map: RunMap = RunMap.generate(321)
	var riv: RivalState = RivalState.create(321, map)
	var duel_ace: Array[Dictionary] = SquadBuilder.plan_mission(101, 1, MissionDef.Kind.DUEL, riv, false, false)
	assert_eq(duel_ace.size(), 1)
	assert_eq(int(duel_ace[0]["tier"]), PilotProfile.Tier.ACE)
	var duel_riv: Array[Dictionary] = SquadBuilder.plan_mission(101, 1, MissionDef.Kind.DUEL, riv, true, false)
	assert_eq(duel_riv.size(), 1)
	assert_true(bool(duel_riv[0]["is_rival"]))

	var sk1: Array[Dictionary] = SquadBuilder.plan_mission(202, 1, MissionDef.Kind.SKIRMISH, riv, false, false)
	var sk2: Array[Dictionary] = SquadBuilder.plan_mission(202, 1, MissionDef.Kind.SKIRMISH, riv, false, false)
	assert_gte(sk1.size(), 2)
	assert_lte(sk1.size(), 4)
	assert_eq(sk1.size(), sk2.size(), "SquadBuilder.plan_mission is deterministic")
	var amb: Array[Dictionary] = SquadBuilder.plan_mission(202, 2, MissionDef.Kind.SKIRMISH, riv, false, true)
	assert_eq(amb.size(), 2, "mid-mission ambush spawns a 2-mech lance")

	# MissionObjective for mech missions and RAID_DEFENCE site damage.
	var raid_def: MissionDef = rcfg.mission(&"raid_defence")
	var obj := MissionObjective.new(raid_def)
	obj.hostiles_remaining = 3
	assert_true(obj.status().contains("RAID DEFENCE"))
	obj.update(2.0, 10.0)  # inside radius -> wears down site
	assert_lt(obj.site_hp, raid_def.site_hp, "RAID_DEFENCE raiders wear down site HP")
	obj.complete_mech_objective()
	assert_eq(obj.state, MissionObjective.State.WON)

	var obj_lose := MissionObjective.new(raid_def)
	obj_lose.update(100.0, 10.0)
	assert_eq(obj_lose.state, MissionObjective.State.LOST)
	assert_eq(obj_lose.reason, &"site_destroyed")

	# Ambush never flags row 0, Apex, non-combat, or mech-mission nodes.
	var ambush_seen: int = 0
	for s: int in 20:
		var m: RunMap = RunMap.generate(1000 + s)
		for n: RunMap.MapNode in m.nodes:
			if n.ambush:
				ambush_seen += 1
				assert_true(n.combat())
				assert_gt(n.row, 0)
				assert_ne(n.type, RunMap.Type.APEX)
				assert_false(rcfg.mission(n.mission).is_mech_mission())
	assert_gt(ambush_seen, 0, "ambush schedules on eligible non-mech combat nodes across seeds")
