extends GutTest
## Spec v2.1 X8 acceptance tests (Sections 4.5, 4.6, 4.9):
## - Fracture pattern quality: >= 50% mass in large chunks + many small shards.
## - Staged collapse timeline ordering: crack -> groan -> shed -> fall -> dust_pulse -> settle,
##   plus kilometre-scale dust column and 1-3 low-energy aftershocks.
## - Shockwave propagation subscribers: cars hop, windows burst in cascade,
##   lamp posts & trees sway, birds scatter, ground tremor adds camera trauma,
##   and active debris chunks are displaced.
## - Sound as impact: distance delay formula & 1.5 s cap, music ducking (-6 dB
##   with fast recovery), concussion low-pass & ring honoring Settings.concussion_audio,
##   heavy telegraph contrast beats dipping music & ambient, and LF rumble layer.


func test_fracture_patterns_have_large_chunk_mass_and_small_shards() -> void:
	var baked: FracturePatterns = (load("res://data/city/city_layout.tres") as CityLayout).fracture
	assert_not_null(baked)
	assert_gte(baked.patterns.size(), 8)
	for p: int in baked.patterns.size():
		var share: float = baked.large_chunk_mass_share(p)
		var smalls: int = baked.small_shard_count(p)
		assert_gte(share, 0.50, "pattern %d keeps >=50%% mass in large chunks (%.2f)" % [p, share])
		assert_gte(smalls, 4, "pattern %d has multiple small shards (%d)" % [p, smalls])


func _city() -> City:
	var city := City.new()
	add_child_autofree(city)
	city.build()
	return city


func test_broken_windows_stay_broken() -> void:
	var city: City = _city()
	var b: Building = city.tallest()
	assert_eq(b.burst_windows_in_band(b.global_position, 0.0, 200.0, 5), 5)
	var again: Building = autofree(Building.new())
	again.prepare({"archetype": b.archetype, "nx": b.grid.nx, "ny": b.grid.ny, "nz": b.grid.nz, "seed": 1, "record": b.record()}, city.layout.cell_size)
	assert_eq(again.burst_count(), 5, "its chunk's record keeps them")


func test_shockwave_subscribers() -> void:
	var city: City = _city()
	assert_not_null(city.shockwaves, "City owns ShockwaveManager")

	# Place a temporary mech marker inside the city so ground tremor triggers.
	var prev_mech: Node3D = GameState.mech
	var dummy_mech := Node3D.new()
	add_child_autofree(dummy_mech)
	var tower: Building = city.tallest()
	assert_not_null(tower)
	dummy_mech.global_position = tower.global_position + Vector3(35.0, 0.0, 0.0)
	GameState.mech = dummy_mech

	# Place one car, one lamp, one tree, and one active debris chunk right near the blast origin
	# so all shockwave subscribers are deterministically inside the ring radius.
	var origin: Vector3 = tower.global_position
	var by_kind: Dictionary = {}
	for ps: PropStats in city.layout.props:
		by_kind[ps.kind] = ps
	var field: PropField = city.prop_field
	var at: Transform3D = field.global_transform.affine_inverse()
	var car: Prop = field.add(by_kind[PropStats.Kind.CAR] as PropStats, city, Color(0.7, 0.2, 0.2), 11, at * (origin + Vector3(18.0, 0.0, 8.0)), 0.0)
	var lamp: Prop = field.add(by_kind[PropStats.Kind.LAMP] as PropStats, city, Color(0.4, 0.4, 0.4), 12, at * (origin + Vector3(-20.0, 0.0, 6.0)), 0.0)
	var tree: Prop = field.add(by_kind[PropStats.Kind.TREE] as PropStats, city, Color(0.2, 0.4, 0.2), 13, at * (origin + Vector3(12.0, 0.0, -24.0)), 0.0)
	field.build()

	city.debris.spawn(origin + Vector3(22.0, 2.0, 0.0), Vector3(1.5, 1.5, 1.5), Vector3.ZERO, Color.GRAY)

	var traumas: Array[float] = []
	var t_cb: Callable = func(amount: float, _at: Vector3) -> void: traumas.append(amount)
	Events.camera_trauma.connect(t_cb)

	city.shockwaves.reset_counters()
	Events.shockwave_pulse.emit(origin, 180.0, 2400.0, 0.0, 0)
	for _step: int in 30:
		city.shockwaves.step(0.05)

	Events.camera_trauma.disconnect(t_cb)
	assert_gte(city.shockwaves.rings_launched, 1, "shockwave pulse launched ring")
	assert_gte(city.shockwaves.cars_hopped, 1, "shockwave made cars hop")
	assert_gte(car.hop_count, 1, "car prop recorded hop")
	assert_gte(city.shockwaves.props_swayed, 2, "shockwave swayed lamp posts and trees")
	assert_gte(lamp.sway_count, 1, "lamp recorded sway")
	assert_gte(tree.sway_count, 1, "tree recorded sway")
	assert_gte(city.shockwaves.windows_burst, 1, "shockwave burst building windows in cascade")
	assert_gte(city.shockwaves.birds_scattered, 1, "shockwave scattered birds")
	assert_gte(city.shockwaves.debris_displaced, 1, "shockwave displaced active debris")
	assert_gte(city.shockwaves.tremors_triggered, 1, "shockwave sent ground tremor")
	assert_false(traumas.is_empty(), "ground tremor emitted camera_trauma")
	GameState.mech = prev_mech


func test_staged_collapse_order_dust_and_aftershocks() -> void:
	var city: City = _city()
	var tower: Building = city.tallest()
	var g: BuildingGrid = tower.grid
	var cells := PackedInt32Array()
	for i: int in g.size():
		if g.is_alive(i):
			cells.append(i)
	city.shockwaves.reset_counters()
	tower.collapse(cells)
	assert_eq(tower.collapse_stage, &"crack", "collapse starts in crack stage")

	# Step physics frames until collapse settles (max 10 s simulated).
	WorkScheduler.enabled = false  # one physics frame stepped 600 times by hand
	for _f: int in 600:
		if not tower.is_busy() and tower.collapse_stage == &"settle":
			break
		tower._physics_process(1.0 / 60.0)
	WorkScheduler.enabled = true

	assert_eq(tower.collapse_history, Building.COLLAPSE_STAGES,
		"staged collapse executed in exact order: crack -> groan -> shed -> fall -> dust_pulse -> settle")
	assert_gte(city.shockwaves.dust_columns_spawned, 1, "collapse spawned tall dust column")
	assert_gte(city.shockwaves.aftershocks.size(), 1, "collapse scheduled 1-3 aftershocks")
	assert_lte(city.shockwaves.aftershocks.size(), 3, "collapse scheduled at most 3 aftershocks")

	# Step shockwave manager to fire scheduled aftershocks.
	for _s: int in 140:
		city.shockwaves.step(0.05)
	assert_gte(city.shockwaves.aftershocks_fired, 1, "scheduled aftershocks fired")


func test_distance_delay() -> void:
	assert_almost_eq(ImpactDirector.compute_distance_delay(0.0), 0.0, 0.0001)
	assert_almost_eq(ImpactDirector.compute_distance_delay(1000.0), 1000.0 / (343.0 * 4.0), 0.005)
	assert_almost_eq(ImpactDirector.compute_distance_delay(6000.0), 1.5, 0.001)


func test_delayed_queue_dispatches() -> void:
	AudioManager._delayed.clear()
	AudioManager.play_delayed_3d(&"building_crack", Vector3(400.0, 0.0, 0.0), 100.0, 0.3)
	assert_eq(AudioManager.pending_delayed_count(), 1)
	AudioManager._update_delayed(0.4)
	assert_eq(AudioManager.pending_delayed_count(), 0)


func test_music_duck_holds_then_recovers() -> void:
	AudioManager._duck_db = 0.0
	AudioManager._duck_left = 0.0
	AudioManager._contrast_db = 0.0
	AudioManager._contrast_left = 0.0
	AudioManager.duck_music(-6.0, 0.4)
	assert_almost_eq(AudioManager.current_music_duck_db(), -6.0, 0.05)
	AudioManager._update_impact_mix(0.2)
	assert_almost_eq(AudioManager.current_music_duck_db(), -6.0, 0.05, "duck holds during duration")
	AudioManager._update_impact_mix(0.25)
	AudioManager._update_impact_mix(0.5)
	assert_almost_eq(AudioManager.current_music_duck_db(), 0.0, 0.1, "duck recovers swiftly after duration")


func test_heavy_telegraph_contrast_beat() -> void:
	AudioManager._duck_db = 0.0
	AudioManager._duck_left = 0.0
	AudioManager._contrast_db = 0.0
	AudioManager._contrast_left = 0.0
	Events.monster_telegraph.emit(&"stomp", Vector3.ZERO)
	assert_lte(AudioManager.current_music_duck_db(), -5.5, "heavy telegraph dips music ~6 dB")
	assert_lte(AudioManager.current_ambient_dip_db(), -5.5, "heavy telegraph dips ambient ~6 dB")
	AudioManager._contrast_db = 0.0
	AudioManager._contrast_left = 0.0


func test_concussion_honours_setting() -> void:
	var saved_conc: float = Settings.concussion_audio
	var saved_red: bool = Settings.reduced_effects
	Settings.reduced_effects = false
	Settings.concussion_audio = 1.0
	AudioManager._concussion_left = 0.0
	AudioManager.set_glass_damage(1.0)
	var open_hz: float = AudioManager.external_cutoff()
	AudioManager.trigger_concussion(1.5)
	AudioManager._update_impact_mix(0.05)
	assert_gt(AudioManager.concussion_strength(), 0.8, "concussion activates at full setting")
	assert_lt(AudioManager.external_cutoff(), open_hz * 0.25, "concussion clamps external low-pass")

	# Disabled via Settings.concussion_audio = 0.0 -> suppressed.
	AudioManager._concussion_left = 0.0
	Settings.concussion_audio = 0.0
	AudioManager.trigger_concussion(1.5)
	assert_almost_eq(AudioManager.concussion_strength(), 0.0, 0.001, "concussion_audio = 0 suppresses concussion")
	Settings.concussion_audio = saved_conc
	Settings.reduced_effects = saved_red
	AudioManager._concussion_left = 0.0
	AudioManager.set_glass_damage(0.0)


func test_x8_sound_events_and_rumble_layer() -> void:
	for id: StringName in [&"concussion_ring", &"impact_rumble", &"building_groan", &"glass_burst", &"debris_ping"]:
		assert_true(AudioManager.has_event(id), "AudioManager bank has %s" % id)
	var large_p: ImpactProfile = ImpactDirector.get_profile(&"collapse_large")
	assert_not_null(large_p)
	assert_eq(large_p.audio_rumble, &"impact_rumble", "collapse_large uses LF impact_rumble layer")
