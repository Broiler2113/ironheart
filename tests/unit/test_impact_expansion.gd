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

	# Step physics frames until collapse settles (max 25 s simulated: 14 at most, and what hinged on it).
	WorkScheduler.enabled = false  # one physics frame stepped 1500 times by hand
	for _f: int in 1500:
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


## Spec v2.8 5: what comes loose falls as one, breaks as many floors under it
## as its own weight does, and all of it lies about in pieces in the end.
func test_a_falling_part_crushes_what_stands_under_it() -> void:
	var city: City = _city()
	var b := Building.new()
	city.add_child(b)
	b.setup({"archetype": load("res://data/city/building_archetype_residential.tres"), "pos": Vector3(900.0, 0.0, 0.0), "nx": 4, "nz": 4, "ny": 9, "seed": 3, "rot": 0.0},
		city.layout, city)
	city.join(b)
	var g: BuildingGrid = b.grid
	var upper := PackedInt32Array()
	for i: int in g.size():
		if g.is_alive(i) and g.coords(i).y >= 3:
			upper.append(i)
	WorkScheduler.enabled = false
	b.collapse(upper)
	assert_eq(b.falling.size(), 1, "one body")
	var f: int = 0
	while b.is_busy() and f < 1500:
		b._physics_process(1.0 / 60.0)
		f += 1
	WorkScheduler.enabled = true
	assert_between(f / 60.0, 0.6 * Building._duration(b.height()), 1.4 * Building._duration(b.height()), "it takes as long as its height asks for")
	assert_eq(b.falling.size(), 0, "nothing is left in the air")
	assert_lt(g.alive_count, floori(g.nx * g.nz * 3 * 0.35), "it broke the floors below it")
	assert_gt(b.wreck.flown, upper.size(), "and went to pieces")
	assert_gt(b.rubble_height, 0.3, "that lie there")


func _block(city: City, x: float, ny: int) -> Building:
	var b := Building.new()
	city.add_child(b)
	b.setup({"archetype": load("res://data/city/building_archetype_residential.tres"), "pos": Vector3(x, 0.0, 0.0), "nx": 4, "nz": 4, "ny": ny, "seed": 3, "rot": 0.0},
		city.layout, city)
	city.join(b)
	return b


## Critic's round of spec v2.8 10: nothing of a broken building hangs in the
## air, a floor that has lost too much takes all above it along, and the heap
## in the street is there again when its chunk comes back.
func test_a_broken_tower_leaves_nothing_in_the_air() -> void:
	var city: City = _city()
	var b := Building.new()
	city.add_child(b)
	b.setup({"archetype": load("res://data/city/building_archetype_tower_stone.tres"), "pos": Vector3(900.0, 0.0, 0.0), "nx": 5, "nz": 5, "ny": 14, "seed": 3, "rot": 0.0},
		city.layout, city)
	city.join(b)
	WorkScheduler.enabled = false
	var lost := PackedInt32Array()
	for i: int in range(3 * 25, 3 * 25 + 25):
		if b.grid.is_alive(i) and lost.size() < 3:
			lost.append(i)
	assert_eq(b._with_it(lost).size(), 3, "a few rooms go alone")
	for i: int in range(3 * 25 + 3, 3 * 25 + 25):
		if b.grid.is_alive(i) and lost.size() < 11:
			lost.append(i)
	assert_gt(b._with_it(lost).size(), 80, "a floor half gone takes all above it along")
	await wait_physics_frames(3)
	Combat.explode(b.get_world_3d().direct_space_state, b.to_global(Vector3(-12.0, 9.0, 0.0)), 16.0, DamageInfo.make(1600.0, DamageInfo.Type.EXPLOSIVE, b.to_global(Vector3(-12.0, 9.0, 0.0)), Vector3.RIGHT, null), Layers.BUILDINGS)
	var f: int = 0
	while f < 2400 and (f < 60 or b.is_busy()):
		b._probed_physics_process(1.0 / 60.0)
		f += 1
	var hung: int = 0
	for slot: int in b.wreck._standing:
		if slot < b.grid.size():
			var holds: Array[Vector3] = b._live_sides(slot)
			if b.grid.center(slot).y < b.grid.cell.y:
				holds.append(Vector3.DOWN)
			var s: Wreckage.Standing = b.wreck._standing[slot]
			var all: int = s.low | s.high << 24
			var feet: int = 0
			for some: int in b.wreck._feet(s, holds):
				feet |= some
			hung += int(s.piece.holding(all, feet) != all)
	assert_gt(b.wreck.standing_count(), 0, "it was hit")
	assert_eq(hung, 0, "every fragment left hangs on to something")
	b._lane = Rect2(10.0, -8.0, 30.0, 16.0)
	var again := Building.new()
	city.add_child(again)
	again.setup({"archetype": b.archetype, "pos": Vector3(1100.0, 0.0, 0.0), "nx": 5, "nz": 5, "ny": 14, "seed": 3, "rot": 0.0, "record": b.record()}, city.layout, city)
	assert_eq(again._lane, b._lane, "the heap along the street comes back")
	WorkScheduler.enabled = true


func test_what_falls_on_a_building_breaks_it_by_its_weight_and_speed() -> void:
	var city: City = _city()
	var lost: Array[int] = []
	for blow: Vector2 in [Vector2(1.0, 4.0), Vector2(1.0, 12.0), Vector2(6.0, 12.0)]:  # cells' weight, m/s
		var b: Building = _block(city, 900.0 + lost.size() * 80.0, 8)
		var was: int = b.grid.alive_count
		var spent: float = b.rammed(PackedVector3Array([b.to_global(b.grid.center(b.grid.idx(0, 5, 1)))]), Vector3(blow.y, 0.0, 0.0), b.cell_mass() * blow.x)
		assert_lte(spent, 0.5 * b.cell_mass() * blow.x * blow.y * blow.y + 1.0, "it breaks no more than its energy pays for")
		lost.append(was - b.grid.alive_count)
	assert_eq(lost[0], 0, "a slow lump cracks a room")
	assert_gt(lost[1], 0, "a fast one breaks it")
	assert_gt(lost[2], lost[1], "with a section behind it, it goes on into the next")


func test_a_tower_falls_to_the_side_it_was_cut_on_and_onto_its_neighbour() -> void:
	var city: City = _city()
	var tall: Building = _block(city, 900.0, 14)
	var low: Building = _block(city, 900.0 - tall.footprint_size().x - 8.0, 7)
	var there: int = low.grid.alive_count
	for y: int in 2:
		for z: int in tall.grid.nz:
			for x: int in 2:
				tall.grid.kill(tall.grid.idx(x, y, z))
	var upper := PackedInt32Array()
	for i: int in tall.grid.size():
		if tall.grid.is_alive(i):
			upper.append(i)
	WorkScheduler.enabled = false
	tall.collapse(upper)
	var f: int = 0
	while tall.is_busy() and f < 2400:
		tall._physics_process(1.0 / 60.0)
		f += 1
	WorkScheduler.enabled = true
	assert_eq(tall.falling.size(), 0, "it came down")
	assert_lt(low.grid.alive_count, floori(there * 0.8), "and took a good part of the other with it")


func test_a_breached_storage_tank_goes_off_and_sets_off_the_next() -> void:
	var city: City = _city()
	var tanks: Array[Building] = []
	for x: float in [900.0, 914.0]:
		var b := Building.new()
		city.add_child(b)
		b.setup({"archetype": load("res://data/city/building_archetype_tank.tres"), "pos": Vector3(x, 0.0, 0.0), "nx": 2, "nz": 2, "ny": 3, "seed": 3, "rot": 0.0},
			city.layout, city)
		city.join(b)
		tanks.append(b)
	await wait_physics_frames(3)
	var side: Vector3 = tanks[0].to_global(tanks[0].grid.center(0))
	tanks[0].take_hit(DamageInfo.make(5.0, DamageInfo.Type.KINETIC, side, Vector3.RIGHT, null), tanks[0])
	await wait_physics_frames(40)
	assert_eq(tanks[0].grid.alive_count, 12, "a scratch leaves it whole")
	tanks[0].take_hit(DamageInfo.make(400.0, DamageInfo.Type.KINETIC, side, Vector3.RIGHT, null), tanks[0])
	assert_eq(tanks[0].grid.alive_count, 11, "a hole")
	await wait_physics_frames(40)
	assert_between(tanks[0].grid.alive_count, 1, 3, "then it bursts, down to its foot")
	await wait_physics_frames(40)
	assert_lt(tanks[1].grid.alive_count, 4, "and so does its neighbour")


func test_low_buildings_each_fall_in_their_own_way() -> void:
	var city: City = _city()
	WorkScheduler.enabled = false
	for kind: String in ["house", "shed", "cottage"]:
		var b := Building.new()
		city.add_child(b)
		b.setup({"archetype": load("res://data/city/building_archetype_%s.tres" % kind), "pos": Vector3(900.0, 0.0, 0.0), "nx": 4, "nz": 4,
			"ny": 1 if kind == "shed" else 2, "seed": 3, "rot": 0.0}, city.layout, city)
		city.join(b)
		var all: int = b.grid.alive_count
		b._struck = Vector3(9.0, 1.0, 0.5)
		b._on_cells_destroyed(PackedInt32Array(), b.to_global(b._struck))
		b.collapse(PackedInt32Array(range(b.grid.size()).slice(0, ceili(all * 0.5))))
		var top: FallingPart = b.falling[0]
		var most: float = 0.0
		var t: float = 0.0
		while not b.falling.is_empty() and t < 8.0:
			b._physics_process(1.0 / 60.0)
			t += 1.0 / 60.0
			if is_instance_valid(top) and top.racks != Vector3.ZERO:
				most = maxf(most, top.basis.y.x)
				assert_almost_eq(top.basis.x.y, 0.0, 0.001, "a frame's floors stay level")
		assert_between(t, 1.0, 6.0, "%s takes its time" % kind)
		if kind == "cottage":
			assert_eq(most, 0.0, "bricks do not rack")
			assert_between(b.grid.alive_count, 1, 12, "stubs of its walls stay")
			assert_true(b.stubs.keys().all(func(i: int) -> bool: return b.grid.coords(i).x < 3), "none where it was hit")
			b.run_integrity()
			assert_true(b.falling.is_empty(), "and they do not fall again")
		else:
			assert_gt(most, 0.5, "%s leans to the side it was hit on" % kind)
			assert_eq(b.grid.alive_count, 0, "%s goes whole" % kind)
		b.queue_free()
	WorkScheduler.enabled = true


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


## Spec v2.8 2: the cells are only the building's arithmetic. Whatever is drawn
## of a kit has its fragments, or a cell-sized box would vanish in one frame.
func test_no_kit_piece_breaks_as_a_whole() -> void:
	var kits: Dictionary[String, bool] = {}
	for f: String in DirAccess.get_files_at("res://data/city"):
		if f.begins_with("building_archetype_"):
			var arch := load("res://data/city/" + f.trim_suffix(".remap")) as BuildingArchetype
			var b: Building = autofree(Building.new())
			b.prepare({"archetype": arch, "nx": 5, "ny": 6, "nz": 5, "seed": 2}, 5.0)
			for p: int in Building.PART_COUNT:
				if b._bufs[p].is_empty():
					continue
				for v: int in FractureSet.VARIANTS:
					var piece: FractureSet.Piece = FractureSet.piece(arch.kit, b._piece_name(p), v)
					assert_gte(piece.at.size(), 5, "%s %s %d" % [arch.kit, b._piece_name(p), v])
			kits[arch.kit] = true
	assert_gte(kits.size(), 12, "every kit was looked at")


## And a ruin that was unloaded comes back fragment by fragment.
func test_a_busy_frame_loses_no_rubble() -> void:
	var city: City = _city()
	var b: Building = _block(city, 900.0, 2)
	b.plow(b.global_position, Vector3.FORWARD, 60.0, 10.0)
	assert_eq(b.grid.alive_count, 0, "all of it is gone at one blow")
	assert_gt(b._bites.size(), 0, "and has yet to break")
	b._settle()
	assert_true(b._mmi.any(func(m: MultiMeshInstance3D) -> bool: return m != null), "its pieces wait for that")


func test_a_ruin_comes_back_as_it_was() -> void:
	var city: City = _city()
	var b: Building = _block(city, 900.0, 6)
	WorkScheduler.enabled = false
	b.take_hit(DamageInfo.make(600.0, DamageInfo.Type.EXPLOSIVE, b.to_global(Vector3(0.0, 9.0, b.footprint_size().y * 0.5)), Vector3.FORWARD, null), null)
	var info: DamageInfo = DamageInfo.make(900.0, DamageInfo.Type.EXPLOSIVE, b.to_global(Vector3(4.0, 7.0, b.footprint_size().y * 0.5)), Vector3.FORWARD, null)
	info.radius = 9.0
	b.take_hit(info, null)
	for _f: int in 900:
		b._physics_process(1.0 / 60.0)
		if not b.is_busy():
			break
	WorkScheduler.enabled = true
	var was: Dictionary = b.record()
	assert_true(was.has("prop"), "what stands on its roof is remembered")
	var wreck: Dictionary = was["wreck"]
	assert_gt((wreck["stands"] as Dictionary).size(), 0, "some of it stands broken")
	assert_gt((wreck["batches"] as Dictionary).size(), 0, "and some lies about")
	var again := Building.new()
	city.add_child(again)
	again.setup({"archetype": b.archetype, "pos": b.position, "nx": 4, "nz": 4, "ny": 6, "seed": 3, "rot": 0.0, "record": was}, city.layout, city)
	var now: Dictionary = again.record()
	assert_eq(now["alive"], was["alive"], "the same rooms")
	assert_eq(now["heap"], was["heap"], "the same heap")
	assert_eq(now["prop"], was["prop"], "the same on its roof")
	assert_eq(now["wreck"]["stands"], wreck["stands"], "the same fragments stand")
	assert_eq(now["wreck"]["batches"], wreck["batches"], "the same lie where they fell")
