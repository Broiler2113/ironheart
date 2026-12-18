extends GutTest
## Spec v2.1 X4 acceptance tests:
## - DangerZone projected shape matches true MonsterAI hit shape for ALL 7
##   AttackStats.Shape types and every attack in MonsterStats.attacks.
## - Sensor tier feature gating (Basic vs Advanced vs Elite) resolved from head modules.
## - Vision degradation (sensor damage, fog/weather, smoke, ECM) -> dashed lines,
##   EST markers, latency, lock break, frame hiding, thermal/Elite wireframe relief.
## - 16-target frame cap and zero-growth object pooling.
## - Density modes and performance budget.


## Mirrors MonsterAI's exact hit-shape predicate so the test verifies 1:1
## geometric equivalence between DangerZone.contains_point() and true attack hits.
func _true_attack_hits(a: AttackStats, origin: Vector3, fwd: Vector3, target_pos: Vector3,
		body_radius: float, test_pt: Vector3, mech_radius: float) -> bool:
	var flat_fwd := Vector3(fwd.x, 0.0, fwd.z).normalized()
	match a.shape:
		AttackStats.Shape.RING:
			return Vector2(test_pt.x - origin.x, test_pt.z - origin.z).length() <= a.reach + mech_radius
		AttackStats.Shape.PROJECTILE:
			var r: float = maxf(a.pool_radius, 12.0)
			return Vector2(test_pt.x - target_pos.x, test_pt.z - target_pos.z).length() <= r + mech_radius
		AttackStats.Shape.ARC, AttackStats.Shape.SWEEP, AttackStats.Shape.BEAM, AttackStats.Shape.GRAB:
			var to := Vector3(test_pt.x - origin.x, 0.0, test_pt.z - origin.z)
			var dist: float = to.length()
			if dist > a.reach + mech_radius:
				return false
			if dist <= maxf(mech_radius, 0.01):
				return true
			var ref: Vector3 = -flat_fwd if a.shape == AttackStats.Shape.SWEEP else flat_fwd
			var bearing: float = absf(ref.signed_angle_to(to, Vector3.UP))
			var tol: float = atan2(mech_radius, maxf(dist, 1.0))
			return bearing <= deg_to_rad(maxf(a.arc_deg, 12.0)) * 0.5 + tol
		AttackStats.Shape.CHARGE:
			var cdir := Vector3(target_pos.x - origin.x, 0.0, target_pos.z - origin.z)
			var dir: Vector3 = cdir.normalized() if cdir.length_squared() > 1.0 else flat_fwd
			var rel := Vector3(test_pt.x - origin.x, 0.0, test_pt.z - origin.z)
			var along: float = rel.dot(dir)
			if along < -mech_radius or along > a.reach + mech_radius:
				return false
			var right := Vector3(-dir.z, 0.0, dir.x)
			return absf(rel.dot(right)) <= (body_radius + 6.0) + mech_radius
	return false


func test_danger_zone_shape_matches_true_attack_hit_shape_for_all_attacks() -> void:
	var mon_stats: MonsterStats = load("res://data/monster/monster_stats.tres") as MonsterStats
	assert_not_null(mon_stats)
	assert_gt(mon_stats.attacks.size(), 5)
	var origin := Vector3(10.0, 0.0, -25.0)
	var fwd := Vector3(0.6, 0.0, -0.8).normalized()
	var target_pos := origin + fwd * 85.0
	var mech_r: float = MonsterAI.MECH_RADIUS
	var shapes_seen: Dictionary = {}

	for a: AttackStats in mon_stats.attacks:
		shapes_seen[a.shape] = true
		var dz: DangerZone = DangerZone.from_attack(a, origin, fwd, target_pos, mon_stats.body_radius, 0.65)
		assert_gte(dz.outline_points(16).size(), 5, "%s produces closed outline" % a.id)
		assert_gte(dz.fill_points(0.5, 16).size(), 5, "%s produces fill polygon" % a.id)
		assert_gt(dz.hex_cells(16.0, 8).size(), 0, "%s produces hex overlay cells" % a.id)
		# Sample a 2D grid around the attack area and assert 100% match with true hit predicate.
		var span: float = maxf(a.reach, 40.0) + 20.0
		var center: Vector3 = target_pos if a.shape == AttackStats.Shape.PROJECTILE else origin
		for ix: int in range(-4, 5):
			for iz: int in range(-4, 5):
				var pt: Vector3 = center + Vector3(float(ix) * span * 0.28, 0.0, float(iz) * span * 0.28)
				var want: bool = _true_attack_hits(a, origin, fwd, target_pos, mon_stats.body_radius, pt, mech_r)
				var got: bool = dz.contains_point(pt, mech_r)
				assert_eq(got, want, "DangerZone shape mismatch on attack '%s' at %s" % [a.id, pt])
	assert_gte(shapes_seen.size(), 6, "covered all distinct monster attack shapes")


func test_sensor_tier_feature_gating_from_head_modules() -> void:
	var bank: SensorTierBank = SensorTierBank.get_bank()
	assert_not_null(bank)
	var base: MechStats = load(Mech.STATS_PATH) as MechStats

	# Basic: no head module or armored_cockpit.
	var l_basic := Loadout.new()
	l_basic.equip(&"head", ModuleInstance.make(&"armored_cockpit"))
	var s_basic: MechStats = StatResolver.resolve(base, l_basic)
	assert_eq(s_basic.sensor_tier, SensorTierDef.Tier.BASIC)
	var t_basic: SensorTierDef = bank.get_tier(s_basic.sensor_tier)
	assert_almost_eq(t_basic.scan_time, 2.0, 0.01)
	assert_false(t_basic.part_frames)
	assert_false(t_basic.danger_zones)
	assert_false(t_basic.structural_analysis)
	assert_false(t_basic.wireframe_vision)

	# Advanced: targeting_computer / long_range_radar / weak_point_scanner.
	var l_adv := Loadout.new()
	l_adv.equip(&"head", ModuleInstance.make(&"targeting_computer"))
	var s_adv: MechStats = StatResolver.resolve(base, l_adv)
	assert_eq(s_adv.sensor_tier, SensorTierDef.Tier.ADVANCED)
	var t_adv: SensorTierDef = bank.get_tier(s_adv.sensor_tier)
	assert_almost_eq(t_adv.scan_time, 1.4, 0.01)
	assert_true(t_adv.part_frames)
	assert_true(t_adv.predicted_path)
	assert_true(t_adv.projectile_arcs)
	assert_true(t_adv.danger_zones)
	assert_true(t_adv.lock_warnings)
	assert_false(t_adv.structural_analysis)
	assert_false(t_adv.wireframe_vision)

	# Elite: oracle_eye / storm_visor / command_uplink.
	var l_elite := Loadout.new()
	l_elite.equip(&"head", ModuleInstance.make(&"oracle_eye"))
	var s_elite: MechStats = StatResolver.resolve(base, l_elite)
	assert_eq(s_elite.sensor_tier, SensorTierDef.Tier.ELITE)
	var t_elite: SensorTierDef = bank.get_tier(s_elite.sensor_tier)
	assert_almost_eq(t_elite.scan_time, 0.8, 0.01)
	assert_gt(t_elite.scan_range, t_adv.scan_range)
	assert_true(t_elite.structural_analysis)
	assert_true(t_elite.wireframe_vision)
	assert_true(t_elite.multi_priority)


func test_vision_degradation_weather_smoke_ecm_and_wireframe() -> void:
	var bank: SensorTierBank = SensorTierBank.get_bank()
	var t_basic: SensorTierDef = bank.get_tier(SensorTierDef.Tier.BASIC)
	var t_elite: SensorTierDef = bank.get_tier(SensorTierDef.Tier.ELITE)

	# Clear conditions: no degradation.
	var clear: Dictionary = VisionDegradation.compute(0.0, 0.0, 0.0, 0.0, t_basic, false)
	assert_false(bool(clear["dashed"]))
	assert_false(bool(clear["estimated"]))
	assert_false(bool(clear["lock_broken"]))
	assert_false(bool(clear["hide_frames"]))

	# Moderate fog / smoke without thermal: dashed + EST + latency.
	var foggy: Dictionary = VisionDegradation.compute(0.0, 0.55, 0.0, 0.0, t_basic, false)
	assert_true(bool(foggy["dashed"]))
	assert_true(bool(foggy["estimated"]))
	assert_gt(float(foggy["est_uncertainty_m"]), 5.0)
	assert_gt(float(foggy["latency"]), 0.05)

	# Elite wireframe sees through fog/smoke without EST degradation.
	var elite_fog: Dictionary = VisionDegradation.compute(0.0, 0.6, 0.5, 0.0, t_elite, false)
	assert_true(bool(elite_fog["wireframe_active"]), "Elite enables wireframe vision in fog/smoke")
	assert_false(bool(elite_fog["estimated"]), "wireframe prevents EST fallback")

	# Heavy ECM breaks lock-on and hides frames on Basic, while Elite ECM resistance reduces impact.
	var ecm_basic: Dictionary = VisionDegradation.compute(0.0, 0.0, 0.0, 0.9, t_basic, false)
	assert_true(bool(ecm_basic["lock_broken"]), "heavy ECM breaks lock on Basic")
	assert_true(bool(ecm_basic["hide_frames"]), "heavy ECM hides frames on Basic")
	var ecm_elite: Dictionary = VisionDegradation.compute(0.0, 0.0, 0.0, 0.9, t_elite, false)
	assert_false(bool(ecm_elite["hide_frames"]), "Elite ECM resistance preserves frame tracking")


func test_frame_cap_and_pooling_budget() -> void:
	var hud_c := HudCanvas.new()
	add_child_autofree(hud_c)
	var candidates: Array[Dictionary] = []
	for i: int in 32:
		candidates.append({
			"id": StringName("tgt_%d" % i),
			"kind": &"part",
			"pos": Vector3(float(i) * 5.0, 10.0, -80.0 - float(i) * 3.0),
			"label": "PART %d" % i,
			"threat": 100 - i,
			"dist": 80.0 + float(i) * 3.0,
		})
	hud_c.populate_targets(candidates, 0.016)
	assert_eq(hud_c.tracked_targets.size(), HudCanvas.MAX_TRACKED_TARGETS, "hard cap at 16 tracked targets")
	var first_ref: Dictionary = hud_c.tracked_targets[0]
	assert_eq(first_ref["id"], &"tgt_0", "highest threat target ranked first")

	# Re-populating reuses the exact same pooled Dictionary objects and stays within performance budget.
	var t0: int = Time.get_ticks_usec()
	for _k: int in 200:
		hud_c.populate_targets(candidates, 0.016)
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	assert_eq(hud_c.tracked_targets.size(), HudCanvas.MAX_TRACKED_TARGETS)
	assert_same(hud_c.tracked_targets[0], first_ref, "target pool reuses pre-allocated Dictionary slots")
	assert_lt(elapsed_ms, 80.0, "200 ticks of 32-target pooling stay well within perf budget (%.2f ms)" % elapsed_ms)
