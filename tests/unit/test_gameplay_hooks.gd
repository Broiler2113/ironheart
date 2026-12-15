extends GutTest
## Spec v2.1 X5 acceptance tests:
## - Sync ratio gain/loss rules and threshold effects (<60% aim latency <= 80 ms +
##   HUD glitch, 100..120% +5% dmg & cooldown, >120% +10% dmg & boost + glow;
##   ZERO time effects).
## - Emergency power countdown (reactor < 30% -> 5:00 reserve at reduced output;
##   0 -> 5 s shutdown; repairing reactor > 30% ends it; overdrive -> 8 s reserve).
## - Analysis scan timing by sensor tier (Basic 2.0 s, Advanced 1.4 s, Elite 0.8 s)
##   and smoke/ECM interruption.
## - Banner priority queue, anti-spam cooldowns, and localisation-ready HudStrings.
## - Briefing consensus determinism and Scout Intel agreement improvement.


func test_sync_ratio_gains_losses_and_threshold_effects() -> void:
	var s := SyncSystem.new()
	s.configure()
	assert_almost_eq(s.ratio, 80.0, 0.01, "starts at 80% each mission")
	assert_eq(s.aim_latency_sec(), 0.0)
	assert_eq(s.damage_mult(), 1.0)
	assert_false(s.hud_glow())

	# Gains: perfect block (+4), perfect dodge (+3), weak-point streak (+1 up to +5 cap), sever (+6), kill (+8), undamaged 10s (+2).
	s.on_perfect_block()
	assert_almost_eq(s.ratio, 84.0, 0.01)
	s.on_perfect_dodge()
	assert_almost_eq(s.ratio, 87.0, 0.01)
	for _i: int in 8:
		s.on_weak_point_hit()
	assert_almost_eq(s.ratio, 92.0, 0.01, "weak-point streak capped at +5 per streak")
	s.on_sever()
	assert_almost_eq(s.ratio, 98.0, 0.01)
	s.update(10.0, true, 120.0, true)
	assert_almost_eq(s.ratio, 100.0, 0.01, "10 s undamaged adds +2")
	assert_almost_eq(s.damage_mult(), 1.05, 0.001, "100..120%: +5% weapon damage")
	assert_almost_eq(s.cooldown_mult(), 1.05, 0.001, "100..120%: +5% cooldown recovery")
	assert_false(s.hud_glow(), "HUD glow only above 120%")

	s.on_kill()
	s.on_kill()
	s.on_kill()
	assert_gt(s.ratio, 120.0)
	assert_almost_eq(s.damage_mult(), 1.10, 0.001, ">120%: +10% damage")
	assert_almost_eq(s.boost_recharge_mult(), 1.10, 0.001, ">120%: +10% boost recharge")
	assert_true(s.hud_glow(), ">120%: HUD glow enabled")

	# Clamps at 150%.
	for _i: int in 10:
		s.on_kill()
	assert_almost_eq(s.ratio, 150.0, 0.01, "clamped at 150%")

	# Losses: overheat (-10), system failure (-5), damage scaled, idle at range (-1 / 5s).
	s.ratio = 70.0
	s.on_overheat()
	assert_almost_eq(s.ratio, 60.0, 0.01)
	s.on_system_failure()
	assert_almost_eq(s.ratio, 55.0, 0.01)
	s.on_damage(200.0)
	assert_almost_eq(s.ratio, 52.0, 0.01)
	s.update(5.0, true, 300.0, false)
	assert_almost_eq(s.ratio, 51.0, 0.01, "idle at range loses 1 per 5s")
	assert_gt(s.aim_latency_sec(), 0.0, "<60% adds aim smoothing lag")
	assert_lte(s.aim_latency_sec(), 0.08, "aim lag capped at 80 ms")
	assert_gt(s.hud_glitch_strength(), 0.0, "<60% causes HUD glitching")
	s.ratio = 0.0
	assert_almost_eq(s.aim_latency_sec(), 0.08, 0.001)


func test_emergency_power_reactor_and_overdrive_timing() -> void:
	var ep := EmergencyPower.new()
	ep.configure()
	assert_false(ep.is_active())
	assert_eq(ep.output_mult(), 1.0)

	# Overdrive activates 8 s reserve while reactor is healthy.
	ep.update(0.1, 1.0, true, 7.9)
	assert_eq(ep.mode, EmergencyPower.Mode.OVERDRIVE_RESERVE)
	assert_almost_eq(ep.display_left(), 7.9, 0.05)
	assert_eq(ep.output_mult(), 1.0)
	ep.update(0.1, 1.0, false, 0.0)
	assert_eq(ep.mode, EmergencyPower.Mode.NORMAL)

	# Reactor below 30% triggers 5:00 (300 s) reserve at reduced output.
	ep.update(1.0, 0.25, false, 0.0)
	assert_eq(ep.mode, EmergencyPower.Mode.REACTOR_RESERVE)
	assert_almost_eq(ep.display_left(), 299.0, 0.1)
	assert_lt(ep.output_mult(), 1.0, "reactor emergency runs at reduced output")
	assert_true(ep.formatted_countdown().begins_with("04:59"))

	# Repairing reactor above 30% ends emergency power immediately.
	ep.update(0.5, 0.45, false, 0.0)
	assert_eq(ep.mode, EmergencyPower.Mode.NORMAL)
	assert_false(ep.is_active())

	# Running down to 0 triggers 5 s full shutdown.
	ep.update(1.0, 0.2, false, 0.0)
	ep.update(300.0, 0.2, false, 0.0)
	assert_true(ep.is_shutdown(), "reaching 0 triggers 5 s shutdown")
	assert_eq(ep.output_mult(), 0.0)
	assert_almost_eq(ep.display_left(), 5.0, 0.05)
	ep.update(5.1, 0.5, false, 0.0)
	assert_false(ep.is_shutdown(), "recovers after 5 s shutdown")


func test_analysis_scan_timing_by_tier_and_interruption() -> void:
	var bank: SensorTierBank = SensorTierBank.get_bank()
	var expected: Array = [
		[SensorTierDef.Tier.BASIC, 2.0],
		[SensorTierDef.Tier.ADVANCED, 1.4],
		[SensorTierDef.Tier.ELITE, 0.8],
	]
	for pair: Array in expected:
		var tier: SensorTierDef = bank.get_tier(int(pair[0]))
		var want_t: float = float(pair[1])
		var scan := AnalysisScan.new()
		assert_false(scan.update(want_t * 0.5, &"monster", true, tier, false))
		assert_almost_eq(scan.progress, 0.5, 0.02)
		# ECM/smoke disruption interrupts scan progress.
		assert_false(scan.update(0.2, &"monster", true, tier, true))
		assert_true(scan.interrupted)
		assert_lt(scan.progress, 0.5)
		# Holding steady completes scan cleanly.
		assert_true(scan.update(want_t, &"monster", true, tier, false))
		assert_true(scan.is_scanned(&"monster"))


func test_banner_queue_and_localisation_strings() -> void:
	assert_ne(HudStrings.primary(&"HUD_EMERGENCY_POWER"), "")
	assert_ne(HudStrings.secondary(&"HUD_EMERGENCY_POWER"), "")
	var hud_c := HudCanvas.new()
	add_child_autofree(hud_c)
	hud_c.push_banner(&"low", "LOW", "", Color.YELLOW, 1, 3.0)
	hud_c.push_banner(&"mid", "MID", "", Color.ORANGE, 5, 3.0)
	hud_c.push_banner(&"high", "HIGH", "", Color.RED, 9, 3.0)
	assert_eq(hud_c.active_banners.size(), 2, "at most 2 banners visible at once")
	assert_eq(hud_c.active_banners[0]["key"], &"high")
	assert_eq(hud_c.active_banners[1]["key"], &"mid")


func test_briefing_consensus_determinism_and_scouting() -> void:
	var mon: MonsterStats = load("res://data/monster/monster_stats.tres") as MonsterStats
	var a1: Dictionary = BriefingConsensus.evaluate(12345, mon, false)
	var a2: Dictionary = BriefingConsensus.evaluate(12345, mon, false)
	assert_eq(a1["modules"], a2["modules"], "briefing consensus is deterministic from mission seed")
	assert_eq((a1["modules"] as Array).size(), 3, "three analysis modules A, B, C")

	var unscouted_conf: float = 0.0
	var scouted_conf: float = 0.0
	var scouted_agree: float = 0.0
	for s: int in 25:
		var u: Dictionary = BriefingConsensus.evaluate(1000 + s, mon, false)
		var sc: Dictionary = BriefingConsensus.evaluate(1000 + s, mon, true)
		for m: Dictionary in u["modules"] as Array:
			unscouted_conf += float(m["confidence"])
		for m: Dictionary in sc["modules"] as Array:
			scouted_conf += float(m["confidence"])
		scouted_agree += float(sc["agreement"])
	assert_gt(scouted_conf, unscouted_conf, "Scout Intel increases module confidence")
	assert_almost_eq(scouted_agree / 25.0, 1.0, 0.01, "Scout Intel brings all 3 modules into full agreement")
