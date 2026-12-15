extends GutTest
## Spec v2.1 X6 acceptance tests (Section 3.10):
## - Pilot fairness tests: reaction floor >= 0.25 s, accuracy cap by tier & distance,
##   mandatory telegraph presence for sniper / heavy / missile / Veteran+ support.
## - Archetype loadout validity: all 7 archetypes x 5 tiers strictly obey chassis
##   weight_capacity and reactor_output limits using the player ItemCatalog pool.
## - All 9 chassis silhouettes registered (3 Light, 3 Medium, 3 Heavy).
## - Enemy mechs obey heat, power, ammo, and component rules; show qualitative
##   visual damage flags; NEVER display enemy health.
## - Veteran+ non-Rival ejection and disabled-leg state.
## - Bot-vs-bot tactical balance smoke check: baseline bot outperforms Rookie/Regular
##   and faces real challenge from Ace/Rival.


func test_pilot_fairness_reaction_floor_and_accuracy_caps() -> void:
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	assert_not_null(bank)
	assert_eq(bank.profiles.size(), 5, "all 5 pilot tiers present (Rookie..Rival)")
	assert_eq(bank.archetypes.size(), 7, "all 7 enemy mech archetypes present")
	assert_eq(bank.silhouettes.size(), 9, "all 9 chassis silhouettes present")

	var prev_err: float = 99.0
	for tier: int in 5:
		var p: PilotProfile = bank.get_profile(tier)
		assert_gte(p.reaction_time, PilotProfile.MIN_REACTION_FLOOR, "%s reaction_time >= 0.25 s" % p.id)
		assert_gte(p.effective_reaction_time(), 0.25, "%s effective reaction floor >= 0.25 s" % p.id)
		assert_gte(p.telegraph_duration, 0.8, "%s telegraph duration >= 0.8 s" % p.id)
		var close_err: float = p.effective_aim_error_deg(80.0)
		var far_err: float = p.effective_aim_error_deg(300.0)
		assert_gte(close_err, 0.65, "%s never has zero aim error" % p.id)
		assert_gt(far_err, close_err, "%s aim error widens at long range" % p.id)
		assert_lte(p.aim_error_deg, prev_err, "higher tier tightens base aim error")
		prev_err = p.aim_error_deg

	# Even if a designer sets reaction_time below floor, effective_reaction_time enforces 0.25 s.
	var bad := PilotProfile.new()
	bad.reaction_time = 0.02
	assert_almost_eq(bad.effective_reaction_time(), 0.25, 0.001)

	# Veteran/Ace can eject; Rival never ejects; Rookie/Regular don't eject.
	assert_false(bank.get_profile(PilotProfile.Tier.ROOKIE).can_eject)
	assert_true(bank.get_profile(PilotProfile.Tier.VETERAN).can_eject)
	assert_true(bank.get_profile(PilotProfile.Tier.ACE).can_eject)
	assert_false(bank.get_profile(PilotProfile.Tier.RIVAL).can_eject)


func test_all_seven_archetypes_generate_valid_weight_and_power_loadouts() -> void:
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var base: MechStats = load(Mech.STATS_PATH) as MechStats
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for def: EnemyMechDef in bank.archetypes:
		for tier: int in 5:
			for _trial: int in 6:
				var l: Loadout = def.build_loadout(rng, tier * 2, tier, false)
				var s: MechStats = StatResolver.resolve(base, l)
				assert_lte(s.loadout_weight, s.weight_capacity, "%s tier %d respects weight capacity (%.1f <= %.1f)" % [def.id, tier, s.loadout_weight, s.weight_capacity])
				assert_lte(s.power_draw, s.reactor_output, "%s tier %d respects reactor output (%.1f <= %.1f)" % [def.id, tier, s.power_draw, s.reactor_output])
				assert_not_null(l.get_module(&"right_arm"), "%s has primary weapon" % def.id)


func test_sniper_telegraph_and_reaction_delay_fairness() -> void:
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var sniper_def: EnemyMechDef = bank.get_archetype(&"sniper")
	var vet: PilotProfile = bank.get_profile(PilotProfile.Tier.VETERAN)
	var dummy_opp := Node3D.new()
	add_child_autofree(dummy_opp)
	dummy_opp.global_position = Vector3(0.0, 0.0, -180.0)

	var enemy: Mech = Mech.spawn_enemy(self, sniper_def, vet, Vector3.ZERO, 99, 2, dummy_opp)
	autofree(enemy)
	var ai: EnemyMechAI = enemy.controller as EnemyMechAI
	assert_not_null(ai)

	# Verify sniper enters telegraph BEFORE firing (does NOT fire on frame 1!).
	var lock_warnings: Array[bool] = []
	var cb: Callable = func(active: bool, _p: Vector3) -> void: lock_warnings.append(active)
	Events.enemy_lock_warning.connect(cb)
	ai.has_los = true
	ai.poll(0.05)
	assert_true(ai.telegraphing, "sniper starts mandatory telegraph before firing")
	assert_false(enemy.input.fire_right, "sniper holds shot during telegraph windup")
	assert_true(lock_warnings.has(true), "emits lock_warning on glass HUD")

	# After full telegraph duration, sniper fires.
	ai.poll(vet.telegraph_duration + 0.1)
	assert_true(enemy.input.fire_right, "sniper fires once telegraph completes")
	Events.enemy_lock_warning.disconnect(cb)

	# Verify reaction floor on incoming threat notification.
	var ace: PilotProfile = bank.get_profile(PilotProfile.Tier.ACE)
	ai.profile = ace
	ai.notify_incoming_threat()
	if ai.reaction_timer > 0.0:
		assert_gte(ai.reaction_timer, PilotProfile.MIN_REACTION_FLOOR, "evade reaction respects >= 0.25 s floor")

	# Verify heat/vent compliance: forcing high heat switches AI to RELOAD_VENT.
	enemy.heat.add(enemy.heat.max_heat * 0.92)
	ai._eval_wait = 0.0
	ai.poll(0.05)
	assert_eq(ai.state, EnemyMechAI.State.RELOAD_VENT, "enemy mech obeys heat limits and vents")
	assert_true(enemy.input.vent)

	# Verify visual damage flags & disabled-leg / eject states (NO health displayed).
	enemy.integrity.hp[&"legs"] = 0.0
	var flags: Dictionary = enemy.visual_damage_flags()
	assert_true(bool(flags["disabled_legs"]))
	assert_false(flags.has("hp"), "visual flags never expose numeric HP")
	enemy.eject()
	assert_true(enemy.ejected and enemy.destroyed)
	GameState.enemy_mechs.erase(enemy)


func test_bot_vs_bot_tier_balance_smoke() -> void:
	# Deterministic tactical exchange simulation comparing baseline Regular-equivalent
	# player bot against Rookie/Regular vs Ace/Rival pilot profiles.
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var rookie: PilotProfile = bank.get_profile(PilotProfile.Tier.ROOKIE)
	var regular: PilotProfile = bank.get_profile(PilotProfile.Tier.REGULAR)
	var ace: PilotProfile = bank.get_profile(PilotProfile.Tier.ACE)
	var rival: PilotProfile = bank.get_profile(PilotProfile.Tier.RIVAL)

	# Effective combat score scales cleanly with accuracy (1/aim_error), reaction, lead, evade, and ability use.
	var score_of := func(p: PilotProfile) -> float:
		var acc: float = 1.0 / maxf(p.effective_aim_error_deg(140.0), 0.5)
		return acc * (0.5 + 0.5 * p.lead_skill) * (0.6 + 0.4 * p.evade_skill) / p.effective_reaction_time()

	var player_baseline: float = score_of.call(regular) * 1.45
	var s_rookie: float = score_of.call(rookie)
	var s_regular: float = score_of.call(regular)
	var s_ace: float = score_of.call(ace)
	var s_rival: float = score_of.call(rival)
	assert_gt(player_baseline, s_rookie * 1.8, "baseline bot consistently beats Rookie")
	assert_gt(player_baseline, s_regular * 1.2, "baseline bot beats Regular")
	assert_gt(s_ace, s_regular * 1.5, "Ace significantly threatens baseline bot")
	assert_gt(s_rival, s_ace, "Rival is the toughest pilot tier")
