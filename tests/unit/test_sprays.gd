extends GutTest
## Blood sprays (spec v2.3 8.5): every severing, weak-point hit and death
## uses a SprayProfile; the blood share of the effect budget holds 15,000
## sustained and at most 60,000 at peak on Medium, and quality tiers scale
## the drops; Off removes every spray, Reduced halves them and drops strands,
## curtains and storms; the wind pushes drops and mist; jets pulse and die;
## where a spray lands leaves blood that bakes into the stain layer and stays
## when its chunk streams out and back.

var monster: Monster
var _gore: int
var _quality: int
var _wind: Vector2


func before_each() -> void:
	_gore = Settings.gore
	_quality = Settings.quality
	_wind = WeatherManager.wind
	var ground := StaticBody3D.new()
	ground.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(800.0, 2.0, 800.0)
	cs.shape = box
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	add_child_autofree(ground)
	_set_gore(Settings.Gore.FULL)


func after_each() -> void:
	WeatherManager.wind = _wind
	Settings.quality = _quality
	_set_gore(_gore)
	VfxManager.clear()


func _set_gore(level: int) -> void:
	Settings.gore = level
	Settings.changed.emit()


func _grew(before: Dictionary, id: StringName) -> int:
	var key := StringName("spray_" + String(id))
	return int(VfxManager.spawned.get(key, 0)) - int(before.get(key, 0))


func _monster() -> Monster:
	var debris := Node3D.new()
	add_child_autofree(debris)
	var m := Monster.new()
	m.debris_parent = debris
	add_child_autofree(m)
	await wait_physics_frames(2)
	m.ai.frozen = true
	return m


func test_every_profile_loads_and_builds() -> void:
	for id: StringName in SprayProfile.IDS:
		var p: SprayProfile = SprayProfile.get_profile(id)
		assert_not_null(p, "%s.tres exists" % id)
		var fx: Node3D = p.build(1.0, p.duration <= 0.0)
		assert_gt(int(fx.get_meta(&"particles")), 0, "%s has particles" % id)
		fx.free()
	var arc: SprayProfile = SprayProfile.get_profile(&"arterial")
	assert_almost_eq(arc.speed() * arc.speed() / arc.gravity, arc.arc_length, 0.01, "the launch speed carries the arc")
	assert_almost_eq(arc.arc_length * 2.0, 40.0, 0.5, "a Large monster's arcs reach about 40 m (scale 2 doubles them)")
	var chunks: Node3D = autofree(SprayProfile.get_profile(&"chunk_shower").build(1.0, true))
	assert_not_null(chunks.get_node_or_null(^"Chunks/Drip"), "chunks drip blood")


func test_wounds_severings_and_deaths_use_profiles() -> void:
	var m: Monster = await _monster()
	var before: Dictionary = VfxManager.spawned.duplicate()
	var eye: Area3D = null
	for a: Area3D in m.body.hitboxes[&"head"]:
		if int(a.get_meta(&"zone_kind", -1)) == DamageInfo.Hit.WEAK:
			eye = a
	Combat.hit(eye, DamageInfo.make(100.0, DamageInfo.Type.KINETIC, eye.global_position, Vector3.FORWARD, null))
	assert_eq(_grew(before, &"exit"), 1, "a weak-point hit sprays out the far side")
	before = VfxManager.spawned.duplicate()
	for i: int in 30:
		Combat.hit(eye, DamageInfo.make(7.0, DamageInfo.Type.KINETIC, eye.global_position, Vector3.FORWARD, null))
	assert_between(_grew(before, &"exit"), 1, 5, "bullets add up to a spray")
	before = VfxManager.spawned.duplicate()
	m.kill_part(&"left_arm")
	assert_eq(_grew(before, &"arterial"), 2, "a severing jets from the stump and the cut end")
	assert_eq(_grew(before, &"curtain"), 1)
	assert_eq(_grew(before, &"chunk_shower"), 1)
	before = VfxManager.spawned.duplicate()
	m.model.phase = 4
	m.kill_part(&"core")
	assert_true(m.dead)
	assert_eq(_grew(before, &"arterial"), 1, "death jets from the core")
	assert_eq(_grew(before, &"curtain"), 1)
	assert_eq(_grew(before, &"blood_storm"), 1 if m.stats.size_class == &"large" else 0, "a Large death rains blood")


func test_blood_budget_and_tiers() -> void:
	var b := PerfBudgets.get_budgets()
	var share: float = float(VfxManager.budget.cfg.shares[&"blood"])
	assert_almost_eq(share * b.particles_sustained, 15000.0, 1.0, "15,000 blood particles sustained")
	assert_lte(share * b.particles_peak, 60000.0, "at most 60,000 at peak")
	var counts: Array[int] = []
	for q: int in [Settings.Quality.LOW, Settings.Quality.MEDIUM, Settings.Quality.HIGH]:
		Settings.quality = q
		Settings.apply()
		Settings.changed.emit()
		var fx: Node3D = VfxManager.spray(&"fan", Vector3(0.0, 10.0, 0.0), Vector3.UP, 2.0)
		counts.append(int(fx.get_meta(&"particles")))
	assert_lt(counts[0], counts[1], "Low draws fewer drops than Medium")
	assert_lt(counts[1], counts[2], "High more")
	VfxManager.clear()
	var refused: int = 0
	for i: int in 40:
		if VfxManager.spray(&"blood_storm", Vector3(i * 3.0, 0.0, 0.0), Vector3.DOWN, 2.0) == null:
			refused += 1
	assert_gt(refused, 0, "storms past the blood share are refused")
	var k: int = EffectBudget.CATEGORIES.find(&"blood")
	assert_lte(VfxManager.budget.by_category[k], share * VfxManager.budget.peak + 1.0, "the blood share never overflows")


func test_gore_settings() -> void:
	_set_gore(Settings.Gore.OFF)
	for id: StringName in SprayProfile.IDS:
		assert_null(VfxManager.spray(id, Vector3(0.0, 10.0, 0.0), Vector3.UP), "%s: Off removes all" % id)
	_set_gore(Settings.Gore.REDUCED)
	for id: StringName in SprayProfile.IDS:
		var p: SprayProfile = SprayProfile.get_profile(id)
		var fx: Node3D = VfxManager.spray(id, Vector3(0.0, 10.0, 0.0), Vector3.UP, 2.0)
		if p.kind in SprayProfile.FULL_ONLY:
			assert_null(fx, "%s: Reduced drops strands, curtains and storms" % id)
			continue
		assert_not_null(fx, id)
		for c: Node in fx.get_children():
			var layer := c as GPUParticles3D
			if layer.name == &"Chunks":
				assert_false(layer.emitting, "%s: no %s on Reduced" % [id, layer.name])
			else:
				assert_lte(layer.amount_ratio, VfxManager.REDUCED_RATIO + 0.001, "%s halves its %s" % [id, layer.name])
	_set_gore(Settings.Gore.FULL)
	for id: StringName in SprayProfile.IDS:
		assert_not_null(VfxManager.spray(id, Vector3(id.length() * 20.0, 10.0, 0.0), Vector3.UP), "%s on Full" % id)


func test_wind_pushes_drops_and_more_the_mist() -> void:
	WeatherManager.wind = Vector2(10.0, 0.0)
	var fx: Node3D = VfxManager.spray(&"fan", Vector3(0.0, 10.0, 0.0), Vector3.UP)
	var p: SprayProfile = SprayProfile.get_profile(&"fan")
	var drops := (fx.get_node(^"Drops") as GPUParticles3D).process_material as ParticleProcessMaterial
	var mist := (fx.get_node(^"Mist") as GPUParticles3D).process_material as ParticleProcessMaterial
	assert_almost_eq(drops.gravity.x, 10.0 * p.wind, 0.001)
	assert_almost_eq(mist.gravity.x, 30.0 * p.wind, 0.001, "mist drifts three times as far")
	assert_lt(drops.gravity.y, -1.0, "and still falls")


func test_arterial_jets_pulse_and_die_away() -> void:
	var p: SprayProfile = SprayProfile.get_profile(&"arterial")
	assert_between(p.pulse_hz, 1.0, 2.0, "heartbeat pulses (spec 1 to 2 Hz)")
	assert_between(p.duration, 10.0, 20.0, "decaying over 10 to 20 s")
	var early: float = 0.0
	var late: float = 0.0
	for i: int in 40:
		var t: float = i * 0.05
		early = maxf(early, EffectLibrary.pulse_pressure(t, p.duration, p.pulse_hz, p.decay))
		late = maxf(late, EffectLibrary.pulse_pressure(p.duration * 0.8 + t, p.duration, p.pulse_hz, p.decay))
	assert_gt(early, 0.9)
	assert_lt(late, early * 0.2, "pressure dies away")
	var holder := Node3D.new()
	add_child_autofree(holder)
	var jet: Node3D = VfxManager.spray(&"arterial", Vector3(0.0, 20.0, 0.0), Vector3.FORWARD, 1.0, holder, Vector3.INF, 0.3)
	assert_eq(jet.get_parent(), holder, "a jet follows what it comes out of")
	await wait_seconds(0.5)
	assert_false((jet.get_node(^"Drops") as GPUParticles3D).emitting, "and stops when its time is up")


func test_a_gout_lands_on_the_glass_where_it_crosses_it() -> void:
	var mech := Mech.new()
	add_child_autofree(mech)
	await wait_seconds(0.5)  # it settles on its feet
	var was: Node3D = GameState.mech
	GameState.mech = mech
	WeatherManager.wind = Vector2.ZERO
	var cab: Cockpit = mech.cockpit
	var pane: GlassRegion = cab.glass_regions[0]
	var mark: Vector3 = pane.local_center + pane.local_basis * Vector3(0.6, -0.3, 0.0)
	# From 30 m ahead and 10 m up, there in a second.
	var from: Vector3 = cab.to_global(mark + Vector3(4.0, 10.0, -30.0))
	VfxManager.gouts._add(from, cab.to_global(mark) - from + Vector3.UP * BloodGouts.GRAVITY * 0.5, 0.3, 3.0, 0.0)
	assert_true(cab.glass_state.is_clean())
	await wait_seconds(1.3)
	GameState.mech = was
	assert_false(cab.glass_state.splats.is_empty(), "it lands on the glass")
	if not cab.glass_state.splats.is_empty():
		var s: Vector4 = cab.glass_state.splats[0]
		assert_almost_eq((s.x - 0.5) * pane.size.x, 0.6, 0.1, "right where it came in")
		assert_almost_eq((0.5 - s.y) * pane.size.y, -0.3, 0.1)
		assert_eq(cab.glass_state.splat_ways[0].w, 0.0, "on that pane")
		assert_gt(cab.glass_state.splat_ways[0].y, 0.0, "drawn out downwards, the way it fell")


func test_landings_leave_blood_that_persists() -> void:
	var before: int = int(VfxManager.spawned.get(&"decal_blood", 0)) + int(VfxManager.spawned.get(&"decal_pool", 0))
	VfxManager.spray(&"fan", Vector3(5.0, 15.0, 5.0), Vector3(0.3, 1.0, 0.0).normalized(), 1.0)
	await wait_seconds(4.0)
	var placed: Array[Decal] = []
	for d: Decal in VfxManager._decals:
		if d.visible and String(d.get_meta(&"kind", &"")) in ["blood", "pool", "streak"]:
			placed.append(d)
	assert_gt(int(VfxManager.spawned.get(&"decal_blood", 0)) + int(VfxManager.spawned.get(&"decal_pool", 0)), before, "the spray came down")
	assert_false(placed.is_empty())
	var painted: int = VfxManager.stains.painted
	for d: Decal in placed:
		VfxManager._bake(d)
	assert_gt(VfxManager.stains.painted, painted, "its splats bake into the stain layer")
	var k := Vector2i(0, 0)
	var h: int = VfxManager.stains.hash_tile(k)
	assert_ne(h, 0)
	VfxManager.stains.stream_out(k)
	VfxManager.stains.stream_in(k)
	assert_eq(VfxManager.stains.hash_tile(k), h, "and stay after the chunk streams out and back")
