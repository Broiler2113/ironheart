extends GutTest
## Spec v2.1 X1 & 4.9: ImpactDirector profile coverage, sane ranges, trauma and
## flash/photosensitivity budgets, subscriber firing on scripted shot sequence,
## distance delay and falloff math, and Impact Lab export.


class SpySubscriber extends ImpactSubscriber:
	var events: Array[ImpactEvent] = []
	var last_context: Dictionary = {}

	func _init() -> void:
		id = &"spy"

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		events.append(event)
		last_context = context


func before_each() -> void:
	ImpactDirector.reset_budgets()
	Settings.camera_shake = 1.0
	Settings.flash_intensity = 1.0
	Settings.flicker = 1.0
	Settings.haptics = 1.0
	Settings.concussion_audio = 1.0
	Settings.reduced_effects = false


func test_every_weapon_attack_and_explosion_has_a_sane_profile() -> void:
	var missing: Array[String] = []
	for f: String in DirAccess.get_files_at("res://data/mech"):
		if f.begins_with("weapon_stats_") and f.ends_with(".tres"):
			var ws: WeaponStats = load("res://data/mech".path_join(f)) as WeaponStats
			if not ImpactDirector.has_profile(ws.id):
				missing.append("weapon:" + String(ws.id))
	for f: String in DirAccess.get_files_at("res://data/monster/attacks"):
		if f.ends_with(".tres"):
			var atk: AttackStats = load("res://data/monster/attacks".path_join(f)) as AttackStats
			if not ImpactDirector.has_profile(atk.id):
				missing.append("attack:" + String(atk.id))
	for exp_id: StringName in [&"explosion_small", &"explosion_medium", &"explosion_heavy", &"explosion_massive",
			&"gas_blast", &"collapse_small", &"collapse_large", &"air_slam", &"footstep_mech", &"footstep_monster",
			&"hit_armor", &"hit_flesh", &"hit_weakpoint", &"hit_building", &"hit_ground", &"hit_glass", &"hit_shield",
			&"player_hit_light", &"player_hit_medium", &"player_hit_heavy", &"player_hit_massive"]:
		if not ImpactDirector.has_profile(exp_id):
			missing.append("env:" + String(exp_id))
	assert_eq(missing.size(), 0, "missing ImpactProfiles: " + ", ".join(missing))

	for pid: StringName in ImpactDirector.all_profile_ids():
		var p: ImpactProfile = ImpactDirector.get_profile(pid)
		assert_true(p.is_sane(), "ImpactProfile '%s' out of sane range" % pid)


func test_trauma_and_photosensitivity_flash_budgets_in_stress_scenario() -> void:
	var spy := SpySubscriber.new()
	ImpactDirector.register_subscriber(spy)
	var flashes_allowed: int = 0
	var trauma_total: float = 0.0
	for _i: int in 25:
		ImpactDirector.trigger(&"explosion", &"explosion_massive", Vector3.ZERO, Vector3.UP)
		if bool(spy.last_context["flash_allowed"]):
			flashes_allowed += 1
		trauma_total += float(spy.last_context["trauma_allowed"])
	ImpactDirector.unregister_subscriber(spy)
	assert_lte(flashes_allowed, ImpactDirector.config.max_flashes_per_sec,
		"photosensitivity cap: at most %d flashes/s (got %d)" % [ImpactDirector.config.max_flashes_per_sec, flashes_allowed])
	assert_lte(flashes_allowed, 3, "hard photosensitivity limit <= 3 flashes per second")
	assert_lte(trauma_total, ImpactDirector.config.max_trauma_per_sec + 0.001,
		"trauma per-second budget enforced")
	assert_gt(ImpactDirector.budget_clamps, 0, "stress test hit budget clamps")

	# After 1.1 seconds the sliding window clears and flashes are allowed again.
	ImpactDirector.step_budgets(1.1)
	assert_eq(ImpactDirector.flashes_last_second, 0, "flash window decays after 1s")
	assert_almost_eq(ImpactDirector.recent_trauma_added, 0.0, 0.001, "trauma window decays after 1s")


func test_scripted_shot_sequence_fires_all_subscribers() -> void:
	var before: Dictionary = {}
	for sub: ImpactSubscriber in ImpactDirector.subscribers:
		before[sub.id] = sub.handled_count
	for w: StringName in [&"rotary", &"autocannon", &"shotgun", &"marksman", &"plasma", &"missiles", &"flamethrower", &"punch"]:
		ImpactDirector.trigger(&"shot", w, Vector3(0.0, 15.0, 0.0), Vector3.FORWARD)
	for sub: ImpactSubscriber in ImpactDirector.subscribers:
		assert_eq(sub.handled_count - int(before[sub.id]), 8,
			"subscriber '%s' received all 8 scripted shots" % sub.id)


func test_distance_delay_and_falloff_math() -> void:
	# Spec 4.6: distance / (343 * 4), capped at 1.5s. 1000 m -> ~0.729 s.
	assert_almost_eq(ImpactDirector.compute_distance_delay(0.0), 0.0, 0.001)
	assert_almost_eq(ImpactDirector.compute_distance_delay(1000.0), 1000.0 / (343.0 * 4.0), 0.005)
	assert_almost_eq(ImpactDirector.compute_distance_delay(5000.0), 1.5, 0.001, "capped at 1.5s")
	assert_almost_eq(ImpactDirector.compute_falloff(0.0, 400.0), 1.0, 0.001)
	assert_almost_eq(ImpactDirector.compute_falloff(200.0, 400.0), 0.25, 0.001)
	assert_almost_eq(ImpactDirector.compute_falloff(500.0, 400.0), 0.0, 0.001)
	assert_gt(ImpactDirector.compute_facing(Vector3(0.0, 0.0, -50.0), Vector3.ZERO, Vector3.FORWARD),
		ImpactDirector.compute_facing(Vector3(0.0, 0.0, 50.0), Vector3.ZERO, Vector3.FORWARD),
		"front impact scores higher than rear impact")


func test_reduced_effects_and_impact_lab() -> void:
	var spy := SpySubscriber.new()
	ImpactDirector.register_subscriber(spy)
	Settings.reduced_effects = true
	ImpactDirector.trigger(&"shot", &"siege_cannon", Vector3.ZERO, Vector3.FORWARD)
	var red_shake: float = float(spy.last_context["shake_scale"])
	var red_flash: float = float(spy.last_context["flash_scale"])
	ImpactDirector.unregister_subscriber(spy)
	assert_lt(red_shake, 0.5, "reduced effects scales shake down")
	assert_lt(red_flash, 0.5, "reduced effects scales flash down")

	var lab: ImpactLab = (load("res://scenes/dev/impact_lab.tscn") as PackedScene).instantiate() as ImpactLab
	add_child_autofree(lab)
	var ev: ImpactEvent = lab.trigger_test_impact()
	assert_not_null(ev, "ImpactLab triggers a test impact event")
	var tmp_path: String = "user://test_impact_export.tres"
	assert_eq(lab.export_profile(tmp_path), OK, "ImpactLab exports tuned profile to .tres")
	assert_true(FileAccess.file_exists(tmp_path))
	DirAccess.remove_absolute(tmp_path)


func test_shockwave_pulse_carries_speed_and_one_aftershock_batch_per_site() -> void:
	var sw := ShockwaveManager.new()
	add_child_autofree(sw)
	sw.setup(null)
	Events.shockwave_pulse.emit(Vector3(10.0, 0.0, 10.0), 60.0, 2000.0, 50.0, 2)
	assert_eq(float(sw.active_rings[0]["speed"]), 50.0, "ring expands at the profile's speed")
	assert_eq(sw.aftershocks.size(), 2, "profile aftershock count scheduled")
	Events.shockwave_pulse.emit(Vector3(20.0, 0.0, 10.0), 60.0, 2000.0, 0.0, 2)
	assert_eq(float(sw.active_rings[1]["speed"]), ShockwaveManager.RING_SPEED, "speed 0 falls back to RING_SPEED")
	assert_eq(sw.aftershocks.size(), 2, "a site with pending aftershocks gets no second batch")
	Events.shockwave_pulse.emit(Vector3(400.0, 0.0, 10.0), 60.0, 2000.0, 0.0, 1)
	assert_eq(sw.aftershocks.size(), 3, "a different site gets its own")


func test_enemy_mech_knockback_comes_from_the_weapon_impulse() -> void:
	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var dummy := Node3D.new()
	add_child_autofree(dummy)
	var enemy: Mech = Mech.spawn_enemy(self, bank.get_archetype(&"sniper"), bank.get_profile(PilotProfile.Tier.VETERAN), Vector3.ZERO, 7, 2, dummy)
	autofree(enemy)
	var cfg: ImpactConfig = ImpactDirector.config
	for w: StringName in [&"rotary", &"siege_cannon"]:
		enemy._push = Vector3.ZERO
		ImpactDirector.trigger(&"hit", &"hit_armor", Vector3(0.0, 10.0, -5.0), Vector3.FORWARD, 100.0, &"armor", null, {"target": enemy, "weapon": w})
		var want: float = ImpactDirector.get_profile(w).physics_impulse * cfg.impulse_to_speed * enemy.stats.stagger_mult
		assert_almost_eq(enemy._push.length(), want, 0.01, "%s shoves the struck mech by its impulse" % w)
	enemy._push = Vector3.ZERO
	ImpactDirector.trigger(&"hit", &"hit_armor", Vector3.ZERO, Vector3.FORWARD, 100.0, &"armor", null, {"target": enemy, "weapon": &""})
	assert_eq(enemy._push, Vector3.ZERO, "no weapon profile, no shove")


func test_reduced_effects_and_energy_clamp_come_from_config() -> void:
	var spy := SpySubscriber.new()
	ImpactDirector.register_subscriber(spy)
	Settings.reduced_effects = true
	ImpactDirector.trigger(&"shot", &"siege_cannon", Vector3.ZERO, Vector3.FORWARD, 1.0e6)
	var cfg: ImpactConfig = ImpactDirector.config
	assert_almost_eq(float(spy.last_context["shake_scale"]), cfg.reduced_effects_mult, 0.001)
	assert_almost_eq(float(spy.last_context["energy_scale"]), cfg.energy_scale_max, 0.001)
	ImpactDirector.unregister_subscriber(spy)
