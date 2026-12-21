extends GutTest
## Spec v2.2 Q1 (2.9) as v2.3 3.3 keeps it: hit proxy radius and fade, proxy
## damage, hits on broken parts, aim magnetism bounds, lead intercept, torso
## lag cap, part-level lock for every size class, projectile radius and
## speeds, burst bloom.


func test_effective_radius_follows_min_angular_size() -> void:
	var cfg: HitProxyConfig = HitProxy.config()
	assert_almost_eq(cfg.min_angular_deg_standard, 0.7, 0.001)
	assert_almost_eq(cfg.min_angular_deg_large, 0.0, 0.001, "Large monsters are not inflated")
	# 0.7 degrees at 400 m is 4.9 m: bigger than a 2 m true radius.
	assert_almost_eq(HitProxy.effective_radius(2.0, 0.7, 400.0), deg_to_rad(0.7) * 400.0, 0.01)
	assert_almost_eq(HitProxy.effective_radius(2.0, 0.0, 400.0), 2.0, 0.001)
	assert_almost_eq(HitProxy.effective_radius(8.0, 0.7, 400.0), 8.0, 0.001, "never smaller than the true radius")


func test_inflation_fades_out_up_close() -> void:
	var cfg: HitProxyConfig = HitProxy.config()
	assert_almost_eq(HitProxy.effective_radius(0.1, 5.0, cfg.fade_near - 1.0), 0.1, 0.0001, "no inflation under fade_near")
	var mid: float = HitProxy.effective_radius(0.1, 5.0, (cfg.fade_near + cfg.fade_far) * 0.5)
	assert_gt(mid, 0.1)
	assert_lt(mid, deg_to_rad(5.0) * (cfg.fade_near + cfg.fade_far) * 0.5)


func test_proxy_damage_is_below_a_precise_hit() -> void:
	var m: float = HitProxy.config().proxy_damage_mult
	assert_almost_eq(m, 0.75, 0.001)


func test_find_picks_the_first_proxy_on_the_line_before_the_limit() -> void:
	var near := Node3D.new()
	var far := Node3D.new()
	autofree(near)
	autofree(far)
	var caps: Array = [
		[far, Vector3(0, 0, -300), Vector3(0, 20, -300), 4.0, 0.0],
		[near, Vector3(0, 0, -100), Vector3(0, 20, -100), 4.0, 0.0],
	]
	var hit: Dictionary = HitProxy.find(caps, Vector3(1, 5, 0), Vector3(1, 5, -400), Vector3.ZERO, 1.0)
	assert_eq(hit.get("target"), near)
	assert_true(HitProxy.find(caps, Vector3(1, 5, 0), Vector3(1, 5, -400), Vector3.ZERO, 0.2).is_empty(),
		"a wall hit at 80 m (fraction 0.2) blocks the proxy behind it")
	assert_true(HitProxy.find(caps, Vector3(9, 5, 0), Vector3(9, 5, -400), Vector3.ZERO, 1.0).is_empty(), "a clean miss")


func test_magnetism_turns_at_most_max_deg_and_never_for_off() -> void:
	var cfg: AimAssistConfig = AimAssist.config()
	assert_eq(cfg.max_deg.size(), 4)
	assert_almost_eq(cfg.max_deg[2], 1.5, 0.001, "Medium bends at most 1.5 degrees")
	assert_almost_eq(cfg.cone_deg_standard, 2.0, 0.001)
	assert_almost_eq(cfg.cone_deg_large, 1.0, 0.001)
	var aim := Vector3.FORWARD
	var want: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(5.0))
	for lvl: int in 4:
		var out: Vector3 = AimAssist.turn_toward(aim, want, deg_to_rad(cfg.max_deg[lvl]))
		assert_lte(rad_to_deg(aim.angle_to(out)), cfg.max_deg[lvl] + 0.001)
	assert_eq(AimAssist.bend(aim, Vector3.ZERO, Vector3.ZERO, aim, 0), aim, "Off leaves the shot alone")
	var close: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(0.5))
	assert_almost_eq(AimAssist.turn_toward(aim, close, deg_to_rad(1.5)).angle_to(close), 0.0, 0.0001)


func test_default_levels_low_mouse_medium_pad() -> void:
	var s: Script = load("res://autoload/settings.gd") as Script
	var fresh: Node = s.new() as Node
	autofree(fresh)
	assert_eq(int(fresh.get(&"aim_assist_mouse")), 1)
	assert_eq(int(fresh.get(&"aim_assist_pad")), 2)


func test_lead_intercept_hits_within_half_a_metre() -> void:
	var cases: Array = [
		[Vector3.ZERO, Vector3.ZERO, Vector3(0, 20, -300), Vector3(22, 0, 0), 700.0],
		[Vector3(5, 10, 0), Vector3(0, 0, -28), Vector3(-80, 15, -450), Vector3(-12, 0, 18), 600.0],
		[Vector3.ZERO, Vector3(30, 0, 0), Vector3(200, 0, -200), Vector3(0, 0, 25), 280.0],
	]
	for c: Array in cases:
		var origin: Vector3 = c[0]
		var shooter_vel: Vector3 = c[1]
		var target: Vector3 = c[2]
		var target_vel: Vector3 = c[3]
		var speed: float = c[4]
		var aim: Vector3 = MechWeapons.intercept(origin, shooter_vel, target, target_vel, speed)
		var vel: Vector3 = (aim - origin).normalized() * speed + shooter_vel
		# The round's closest approach to the target over its flight.
		var best: float = INF
		var t: float = 0.0
		while t < 3.0:
			best = minf(best, (origin + vel * t).distance_to(target + target_vel * t))
			t += 0.0005
		assert_lt(best, 0.5, "intercept miss %.2f m for %s" % [best, str(c)])


func test_torso_lag_is_capped_at_80_ms() -> void:
	var base: MechStats = load("res://data/mech/mech_stats.tres") as MechStats
	assert_lte(base.torso_response * base.heavy_torso_mult, 0.08, "heavy builds stay under the cap")
	for mult: float in [1.0, base.heavy_torso_mult]:
		var s: MechStats = base.duplicate() as MechStats
		s.torso_response *= mult
		var aim := TorsoAim.new()
		aim.configure(s)
		var rate: float = 1.5  # rad/s, a steady sweep
		for _f: int in 180:
			aim.add_input(rate / 60.0, 0.0)
			aim.update(1.0 / 60.0)
		var lag: float = (aim.target_yaw - aim.yaw) / rate
		assert_lte(lag, 0.081, "torso trails a sweep by %.0f ms" % (lag * 1000.0))
		assert_gt(lag, 0.0)


func test_torso_flick_does_not_overshoot() -> void:
	var aim := TorsoAim.new()
	aim.configure(load("res://data/mech/mech_stats.tres") as MechStats)
	aim.add_input(0.5, 0.0)
	var peak: float = 0.0
	for _f: int in 60:
		aim.update(1.0 / 60.0)
		peak = maxf(peak, aim.yaw)
	assert_lte(peak, 0.5 + 0.0001)
	assert_almost_eq(aim.yaw, 0.5, 0.01)


func test_kinetic_guns_are_fast_and_every_gun_has_a_radius() -> void:
	var speeds: Dictionary = {"rotary": 700.0, "autocannon": 600.0, "burst_rifle": 800.0, "marksman": 800.0}
	for id: String in speeds:
		var w: WeaponStats = load("res://data/mech/weapon_stats_%s.tres" % id) as WeaponStats
		assert_gte(w.projectile_speed, float(speeds[id]), "%s speed" % id)
	for id: String in ["rotary", "burst_rifle", "marksman"]:
		assert_almost_eq((load("res://data/mech/weapon_stats_%s.tres" % id) as WeaponStats).projectile_radius, 0.15, 0.001)
	for id: String in ["autocannon", "siege_cannon"]:
		assert_almost_eq((load("res://data/mech/weapon_stats_%s.tres" % id) as WeaponStats).projectile_radius, 0.35, 0.001)
	assert_almost_eq((load("res://data/mech/weapon_stats_shotgun.tres") as WeaponStats).projectile_radius, 0.2, 0.001)


func test_burst_rifle_starts_tight_and_blooms() -> void:
	var w := ArmWeapon.new(load("res://data/mech/weapon_stats_burst_rifle.tres") as WeaponStats)
	var cones: Array[float] = []
	for _f: int in 240:
		if w.update(1.0 / 60.0, true, false, false, true, 1.0) > 0:
			cones.append(w.shot_spread_deg)
	assert_gt(cones.size(), 6)
	assert_almost_eq(cones[0], w.stats.spread_min_deg, 0.001, "first shot at the tight cone")
	assert_gt(cones[cones.size() - 1], cones[0], "sustained fire blooms")
	assert_lte(cones[cones.size() - 1], w.stats.spread_max_deg + 0.001)


func test_broken_part_hit_goes_to_a_live_part() -> void:
	var mon := Monster.new()
	add_child_autofree(mon)
	await wait_physics_frames(1)
	mon.ai.frozen = true
	var jaw_box: Area3D = (mon.body.hitboxes[&"jaw"] as Array)[0] as Area3D
	mon.kill_part(&"jaw")
	assert_false(mon.model.alive(&"jaw"))
	var before: float = mon.overall_health()
	var info := DamageInfo.make(400.0, DamageInfo.Type.KINETIC, jaw_box.global_position, Vector3.FORWARD, null)
	var kind: int = mon.take_hit(info, jaw_box)
	assert_ne(kind, DamageInfo.Hit.NONE, "the hit lands on a live part")
	assert_true(info.proxy, "and counts as a proxy hit")
	assert_lt(mon.overall_health(), before)
	var hb: Area3D = mon.proxy_hitbox(jaw_box.global_position)
	assert_ne(hb.get_meta(&"part_id"), &"jaw")
	assert_ne(int(hb.get_meta(&"zone_kind", -1)), DamageInfo.Hit.WEAK, "never a weak point")


func test_monster_proxy_capsule_covers_the_body() -> void:
	var mon := Monster.new()
	add_child_autofree(mon)
	await wait_physics_frames(1)
	mon.ai.frozen = true
	var cap: Array = mon.proxy_capsule()
	assert_gt(float(cap[2]), 1.0)
	var mid: Vector3 = mon.global_position + Vector3.UP * mon.stats.height * 0.5
	var p: Vector3 = Geometry3D.get_closest_point_to_segment(mid, cap[0] as Vector3, cap[1] as Vector3)
	assert_lt(p.distance_to(mid), float(cap[2]), "the body's middle is inside its proxy")


func test_part_level_lock_for_every_size_class() -> void:
	for size: int in 2:
		var s: MonsterStats = MonsterGenerator.generate(4100 + size, size, 1)
		var mon := Monster.new()
		mon.stats = s
		add_child_autofree(mon)
		await wait_physics_frames(1)
		mon.ai.frozen = true
		assert_gt(mon.target_candidates().size(), 3, "%s monsters lock by part" % s.size_class)
