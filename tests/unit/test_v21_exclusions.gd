extends GutTest
## Spec v2.1 X9 final polish & hard-exclusion verification (Sections 0, 1.5, 1.9, 4.7, 7, 8, 9):
## - Default HUD density is FULL_ANALYSIS; Minimal & Standard available.
## - Reduced Effects preset suppresses shake, flash, flicker, haptics, concussion.
## - Photosensitivity cap strictly <= 3 full flashes/s under stress.
## - Zero enemy health widgets in release HUD; zero floating damage numbers in code.
## - Flat screen-space overlay removed; F3 DebugOverlay gated to debug builds only.
## - No time_scale / hit-stop; no collateral penalty; monsters never drop modules.
## - Complete v2.1 roster: 6 cockpits, 5 pilot tiers, 7 enemy archetypes, 9 silhouettes,
##   3 sensor tiers, >= 60 ImpactProfiles.


class _CaptureSub extends ImpactSubscriber:
	var last_context: Dictionary = {}

	func handle(event: ImpactEvent, profile: ImpactProfile, falloff: float, facing: float, context: Dictionary) -> void:
		super.handle(event, profile, falloff, facing, context)
		last_context = context.duplicate()


func test_default_hud_density_and_accessibility_presets() -> void:
	var fresh_settings: Node = (Settings.get_script() as GDScript).new() as Node
	assert_eq(int(fresh_settings.get(&"hud_density")), Settings.HudDensity.FULL_ANALYSIS,
		"default HUD density is Full Analysis (spec v2.1 section 8)")
	fresh_settings.free()

	assert_lte(ImpactDirector.config.max_flashes_per_sec, 3,
		"photosensitivity hard cap <= 3 flashes per second (spec v2.1 1.9)")

	var saved_red: bool = Settings.reduced_effects
	Settings.reduced_effects = true
	ImpactDirector.reset_budgets()
	var sub := _CaptureSub.new()
	ImpactDirector.register_subscriber(sub)
	ImpactDirector.trigger(&"explosion", &"explosion_massive", Vector3(0.0, 0.0, -30.0))
	assert_eq(sub.handled_count, 1)
	assert_lte(float(sub.last_context.get("shake_scale", 1.0)), 0.36, "Reduced Effects clamps shake")
	assert_lte(float(sub.last_context.get("flash_scale", 1.0)), 0.36, "Reduced Effects clamps flash")
	assert_lte(float(sub.last_context.get("flicker_scale", 1.0)), 0.36, "Reduced Effects clamps flicker")
	assert_lte(float(sub.last_context.get("concussion_scale", 1.0)), 0.36, "Reduced Effects clamps concussion")
	ImpactDirector.unregister_subscriber(sub)
	Settings.reduced_effects = saved_red


func test_hard_exclusions_and_complete_v21_roster() -> void:
	# 1. Zero enemy health widgets in release HUD.
	assert_false(HudWidgetRegistry.has_enemy_health_widget(), "no release HUD widget reveals enemy health")

	# 2. No floating damage numbers utility in game code.
	var re_dmg_num := RegEx.create_from_string("(?i)(class_name\\s+DamageNumber|func\\s+spawn_damage_number)")
	var hits: Array[String] = []
	_scan_dir("res://scripts", re_dmg_num, hits)
	_scan_dir("res://autoload", re_dmg_num, hits)
	assert_eq(hits.size(), 0, "no floating damage number classes/helpers: " + ", ".join(hits))

	var borrowed: Array[String] = []  # the screens borrow a show's style, none of its names
	_scan_dir("res://scripts", RegEx.create_from_string("(?i)\\b(magi|melchior|balthasar|nerv|seele|evangelion)\\b"), borrowed)
	assert_eq(borrowed.size(), 0, "no names from Evangelion: " + ", ".join(borrowed))

	# 3. No collateral penalty: destroying buildings never reduces mission payout.
	RunState.new_run(42)
	var base_stats: MechStats = RunState.mech_stats()
	var pay_zero: int = RunState.win_mission(base_stats, 0, 0)
	RunState.new_run(42)
	var pay_many: int = RunState.win_mission(base_stats, 25, 0)
	assert_gte(pay_many, pay_zero, "destroying buildings never incurs a collateral penalty")

	# 4. Monsters never drop modules.
	var mon := Monster.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	assert_eq(DropResolver.resolve_mech_drops(mon, 5, rng).size(), 0, "monsters never drop modules")
	mon.free()

	# 5. Full v2.1 data roster sanity.
	assert_eq(CockpitBank.get_bank().cockpits.size(), 6, "all 6 cockpit variants registered")
	assert_eq(SensorTierBank.get_bank().tiers.size(), 3, "all 3 sensor tiers registered")
	var ebank: EnemyMechBank = EnemyMechBank.get_bank()
	assert_eq(ebank.profiles.size(), 5, "all 5 pilot profiles registered")
	assert_eq(ebank.archetypes.size(), 7, "all 7 enemy mech archetypes registered")
	assert_eq(ebank.silhouettes.size(), 9, "all 9 chassis silhouettes registered")
	assert_gte(ImpactDirector.all_profile_ids().size(), 60, "full ImpactProfile bank loaded")


func _scan_dir(dir: String, re: RegEx, out: Array[String]) -> void:
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			var p: String = dir.path_join(f)
			if re.search(FileAccess.get_file_as_string(p)) != null:
				out.append(p)
	for d: String in DirAccess.get_directories_at(dir):
		_scan_dir(dir.path_join(d), re, out)
