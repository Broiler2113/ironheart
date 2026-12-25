extends GutTest
## VfxManager and quality tiers: the gore setting keeps every organic effect
## and decal out when Off and thins them when Reduced; pools, the particle
## budget and the decal pool respect their caps; each quality tier carries
## the values documented in docs/TUNING.md into the renderer and the VFX
## manager; fountain pressure pulses and dies away; blood decals dry along
## the FluidProfile, big splats leave a streak, oil is not gore; billboards
## keep their particle scale and drops stretch along their velocity.

const TIER_FIELDS: Array[String] = ["sdfgi", "ssao", "ssr", "volumetric_fog", "glow", "fog", "shadow_distance",
	"shadow_atlas_size", "shadow_splits", "dof", "msaa", "particle_mult", "debris_cap", "decal_cap",
	"texture_mipmap_bias", "mesh_lod_threshold", "render_scale", "tree_detail", "mirror", "fineness"]

var _gore: int
var _quality: int
var _holder: Node3D


func before_each() -> void:
	_gore = Settings.gore
	_quality = Settings.quality
	_holder = Node3D.new()
	add_child_autofree(_holder)


func after_each() -> void:
	Settings.gore = _gore
	Settings.quality = _quality
	Settings.changed.emit()
	VfxManager.clear()


func _apply(gore: int, quality: int = -1) -> void:
	Settings.gore = gore
	if quality >= 0:
		Settings.quality = quality
	Settings.changed.emit()


func _all_effects() -> Array[StringName]:
	var out: Array[StringName] = []
	for e: StringName in EffectLibrary.SPECS:
		out.append(e)
	for e: StringName in EffectLibrary.CONTINUOUS:
		out.append(e)
	return out


func _spawn_everything() -> Dictionary:
	var before: Dictionary = VfxManager.spawned.duplicate()
	for e: StringName in EffectLibrary.SPECS:
		VfxManager.spawn(e, Vector3.ZERO)
	for e: StringName in EffectLibrary.CONTINUOUS:
		VfxManager.attach(e, _holder, Vector3.ZERO, Vector3.UP, 0.5)
	var grew: Dictionary = {}
	for e: StringName in VfxManager.spawned:
		if int(VfxManager.spawned[e]) > int(before.get(e, 0)):
			grew[e] = true
	return grew


func test_gore_off_removes_all_organic_gore() -> void:
	_apply(Settings.Gore.OFF)
	assert_eq(VfxManager.gore_scale(), 0.0, "the one gore flag every system reads")
	for e: StringName in _all_effects():
		assert_false(EffectLibrary.is_organic(VfxManager.resolve(e)), "%s resolves to something organic" % e)
	var grew: Dictionary = _spawn_everything()
	for e: StringName in grew:
		assert_false(EffectLibrary.is_organic(e), "%s was spawned with gore Off" % e)
	assert_true(grew.has(&"pale_sparks"), "blood is replaced by sparks")
	assert_false(grew.has(&"wound_ooze"), "ooze has no substitute")
	assert_null(VfxManager.decal(&"blood", Vector3.ZERO, Vector3.UP, 4.0))
	assert_null(VfxManager.blood_pool(Vector3.ZERO, 10.0, 1.0))
	assert_null(VfxManager.blood_splat(Vector3(0.0, 10.0, 0.0), Vector3.DOWN, 4.0))
	assert_not_null(VfxManager.decal(&"scorch", Vector3.ZERO, Vector3.UP, 4.0), "non-organic decals still place")


func test_full_and_reduced_gore() -> void:
	_apply(Settings.Gore.FULL)
	assert_eq(VfxManager.gore_scale(), 1.0)
	for e: StringName in EffectLibrary.ORGANIC:
		assert_eq(VfxManager.resolve(e), e)
	assert_not_null(VfxManager.blood_pool(Vector3.ZERO, 10.0, 1.0))
	_apply(Settings.Gore.REDUCED)
	assert_eq(VfxManager.gore_scale(), VfxManager.REDUCED_RATIO)
	for e: StringName in EffectLibrary.ORGANIC:
		assert_eq(VfxManager.resolve(e), &"" if e in EffectLibrary.GIBS else e, "Reduced keeps fluids, thinned, and drops gibs")
	VfxManager.spawn(&"blood_spray", Vector3.ZERO)
	var pool: Array = VfxManager._pools[&"blood_spray"]["nodes"]
	var thinned: int = 0
	for fx: Node3D in pool:
		for c: Node in fx.get_children():
			if c is GPUParticles3D and is_equal_approx((c as GPUParticles3D).amount_ratio, VfxManager.REDUCED_RATIO):
				thinned += 1
	assert_gt(thinned, 0, "spawned blood emits a fraction of its particles")
	assert_null(VfxManager.decal(&"blood", Vector3.ZERO, Vector3.UP, 4.0), "no persistent decals on Reduced")
	assert_eq(VfxManager.active_decals(), 0, "switching away from Full hides placed blood")


func test_blood_dries_and_oil_is_not_gore() -> void:
	_apply(Settings.Gore.FULL)
	var blood: FluidProfile = FluidProfile.get_profile(&"blood")
	assert_eq(blood.color_at(0.0), blood.fresh)
	assert_eq(blood.color_at(blood.venous_time), blood.venous, "spread blood darkens to venous")
	assert_eq(blood.color_at(blood.venous_time + blood.dry_time), blood.dried)
	assert_almost_eq(blood.roughness_at(999.0), blood.dry_roughness, 0.001, "dry blood is matte")
	var d: Decal = VfxManager.decal(&"blood", Vector3.ZERO, Vector3.UP, 4.0)
	assert_eq(d.modulate, blood.fresh, "fresh blood is bright arterial red")
	assert_not_null(d.texture_normal, "sourced splats carry their edge normal map")
	var wet_orm: Texture2D = d.texture_orm
	VfxManager._time += blood.venous_time + blood.dry_time + 1.0
	VfxManager._dry()
	assert_eq(d.modulate, blood.dried)
	assert_ne(d.texture_orm, wet_orm, "drying swaps the gloss")
	assert_false(d.get_meta(&"wet"), "dried blood stops ageing")
	var streak: Decal = VfxManager.decal(&"streak", Vector3.ZERO, Vector3.UP, 8.0, Vector3.RIGHT)
	assert_almost_eq(streak.global_basis.x.normalized().dot(Vector3.RIGHT), 1.0, 0.001, "a streak runs along the spray")
	assert_gte(streak.size.x, streak.size.z)
	_apply(Settings.Gore.REDUCED)
	assert_not_null(VfxManager.decal(&"oil", Vector3.ZERO, Vector3.UP, 4.0), "hydraulic oil is not gore")
	_apply(Settings.Gore.OFF)
	assert_not_null(VfxManager.decal(&"oil", Vector3.ZERO, Vector3.UP, 4.0))


func test_acid_in_flight_wears_its_own_colour() -> void:
	var colors: PackedColorArray = EffectLibrary.glob(&"acid").surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	assert_eq(colors.size(), 4)
	assert_almost_eq(colors[0].g, FluidProfile.get_profile(&"acid").fresh.g, 0.01)


func test_acid_spreads_boils_and_dries_to_a_burn() -> void:
	_apply(Settings.Gore.FULL)
	var pool := AcidPool.new()
	pool.radius = 14.0
	pool.life = 4.0
	_holder.add_child(pool)
	var spill := pool.find_children("*", "Decal", true, false)[0] as Decal
	var small: float = spill.size.x
	assert_eq(pool.find_children("*", "GPUParticles3D", true, false).size(), 2, "it spits and fumes")
	pool._probed_physics_process(1.0)
	assert_gt(spill.size.x, small * 2.0, "it has run out")
	assert_eq(spill.modulate.a, 1.0)
	var burns: int = int(VfxManager.spawned.get(&"decal_acid", 0))
	pool._probed_physics_process(2.0)
	assert_eq(int(VfxManager.spawned[&"decal_acid"]), burns + 1, "a burn where it dries")
	assert_between(spill.modulate.a, 0.1, 0.9)
	pool._probed_physics_process(1.5)
	assert_true(pool.is_queued_for_deletion())


func test_pools_and_budgets_respect_caps() -> void:
	_apply(Settings.Gore.FULL, Settings.Quality.LOW)
	var q: QualityPreset = Settings.quality_preset()
	var size: int = int((EffectLibrary.SPECS[&"sparks"] as Dictionary)["pool"])
	for i: int in size * 3:
		VfxManager.spawn(&"sparks", Vector3.ZERO)
	assert_eq((VfxManager._pools[&"sparks"]["nodes"] as Array).size(), size, "a pool never grows past its size")
	for i: int in 1200:
		VfxManager.spawn(&"explosion", Vector3.ZERO)
	assert_lte(VfxManager.active_particles(), int(VfxManager.budget.peak), "particle budget holds")
	assert_gt(VfxManager.budget.refused, 0, "past it new effects are refused")
	assert_eq(VfxManager.decal_capacity(), q.decal_cap)
	var baked: int = VfxManager.baked_decals
	for i: int in q.decal_cap + 20:
		VfxManager.blood_pool(Vector3(float(i), 0.0, 0.0), 6.0, 1.0)
	assert_eq(VfxManager.active_decals(), q.decal_cap, "decals recycle the oldest past the cap")
	assert_eq(VfxManager.baked_decals - baked, 20, "the recycled ones stay on the map as baked quads")
	_apply(Settings.Gore.FULL, Settings.Quality.ULTRA)
	assert_eq(VfxManager.decal_capacity(), Settings.quality_preset().decal_cap, "the decal pool follows the tier")


func test_quality_tiers_change_the_documented_parameters() -> void:
	var doc: String = FileAccess.get_file_as_string("res://docs/TUNING.md")
	var presets: Array[QualityPreset] = []
	for tier: int in 4:
		var q: QualityPreset = Settings.quality_preset(tier)
		presets.append(q)
		var row: PackedStringArray = _doc_row(doc, q.display_name)
		assert_eq(row.size(), TIER_FIELDS.size(), "TUNING.md documents %s" % q.display_name)
		if row.size() != TIER_FIELDS.size():
			continue
		for i: int in TIER_FIELDS.size():
			var v: Variant = q.get(TIER_FIELDS[i])
			if v is bool:
				assert_eq(row[i], "on" if v else "off", "%s %s" % [q.display_name, TIER_FIELDS[i]])
			else:
				assert_almost_eq(float(row[i]), float(v), 0.001, "%s %s" % [q.display_name, TIER_FIELDS[i]])
		var env := Environment.new()
		var sun := DirectionalLight3D.new()
		var view := SubViewport.new()
		var attrs := CameraAttributesPractical.new()
		EnvironmentBuilder.apply_quality(env, sun, view, q, attrs)
		assert_eq(attrs.dof_blur_far_enabled, q.dof)
		assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q.shadow_splits == 4 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
		assert_eq(env.sdfgi_enabled, q.sdfgi)
		assert_eq(env.ssao_enabled, q.ssao)
		assert_eq(env.ssr_enabled, q.ssr)
		assert_eq(env.volumetric_fog_enabled, q.volumetric_fog)
		assert_eq(env.glow_enabled, q.glow)
		assert_eq(env.fog_enabled, q.fog)
		assert_eq(sun.directional_shadow_max_distance, q.shadow_distance)
		assert_almost_eq(view.texture_mipmap_bias, q.texture_mipmap_bias, 0.001)
		assert_almost_eq(view.mesh_lod_threshold, q.mesh_lod_threshold, 0.001)
		assert_almost_eq(view.scaling_3d_scale, q.render_scale, 0.001)
		assert_eq(view.scaling_3d_mode, Viewport.SCALING_3D_MODE_FSR2 if q.render_scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR)
		sun.free()
		view.free()
		_apply(Settings.gore, tier)
		assert_eq(VfxManager._particle_mult, q.particle_mult, "VFX use the tier's particle multiplier")
		assert_eq(VfxManager.decal_capacity(), q.decal_cap)
	# The spec's tier table.
	var low: QualityPreset = presets[0]
	assert_true(not low.sdfgi and not low.ssao and not low.ssr and not low.volumetric_fog)
	assert_eq(low.particle_mult, 0.35, "spec v2.3 7.6: Low x0.35")
	assert_eq(low.debris_cap, 60)
	assert_eq(Settings.Quality.MEDIUM, 1)
	assert_true(presets[1].ssao and presets[1].fog and presets[1].volumetric_fog and presets[1].mirror > 0.0)
	assert_eq(presets[1].render_scale, 0.75, "spec v2.3 2.1: Medium renders at 0.75 and upscales")
	assert_eq(presets[1].particle_mult, 1.0, "Medium is the reference")
	var high: QualityPreset = presets[2]
	assert_true(high.sdfgi and high.ssr and high.ssao and high.volumetric_fog and high.glow)
	assert_eq(high.particle_mult, 1.5)
	var ultra: QualityPreset = presets[3]
	assert_gt(ultra.shadow_atlas_size, high.shadow_atlas_size)
	assert_eq(ultra.particle_mult, 2.5)
	assert_gt(ultra.debris_cap, high.debris_cap)
	for tier: int in 3:
		assert_lt(presets[tier].shadow_distance, presets[tier + 1].shadow_distance, "shadow reach grows with the tier")


func _doc_row(doc: String, tier: String) -> PackedStringArray:
	for line: String in doc.split("\n"):
		if line.begins_with("| %s |" % tier):
			var cells: PackedStringArray = []
			for c: String in line.split("|").slice(2, -1):
				cells.append(c.strip_edges())
			return cells
	return PackedStringArray()


func test_fountain_pressure_pulses_and_dies_away() -> void:
	var lo: float = INF
	var hi: float = 0.0
	var early: float = 0.0
	var late: float = 0.0
	for i: int in 100:
		var t: float = float(i) / 100.0
		var p: float = EffectLibrary.pulse_pressure(t, 9.0)
		lo = minf(lo, p)
		hi = maxf(hi, p)
		early += p
		late += EffectLibrary.pulse_pressure(t + 7.0, 9.0)
	assert_gt(hi, lo * 2.0, "surges with the heartbeat")
	assert_gt(early, late * 3.0, "pressure decays")
	assert_eq(EffectLibrary.pulse_pressure(9.5, 9.0), 0.0, "spent at the end")
	assert_gt(EffectLibrary.pulse_pressure(30.25, 0.0), 0.0, "no duration: keeps pumping")


func test_a_facades_panes_share_one_emitter() -> void:
	VfxManager.clear()
	for i: int in 30:
		VfxManager.spawn(&"glass_shards", Vector3(i, 10, 0), Vector3.FORWARD)
	var nodes: Array = (VfxManager._pool(&"glass_shards") as Dictionary)["nodes"]
	assert_eq(nodes.size(), 1, "no pool to run out of")
	var p := (nodes[0] as Node).get_child(0) as GPUParticles3D
	assert_gt(p.amount, 30 * 12, "room for every pane of a facade")
	assert_false(p.emitting, "it only throws what it is told to")


func test_what_burns_lights_the_world_but_not_the_cabin() -> void:
	var flash: float = Settings.flash_intensity
	Settings.flash_intensity = 1.0
	for jet: StringName in [&"flame_jet", &"fire_breath"]:
		var p: GPUParticles3D = VfxManager.attach(jet, _holder)
		var light := p.get_node(^"Light") as OmniLight3D
		assert_eq(light.light_cull_mask & Layers.RENDER_CABIN, 0, "%s: its light stops at the cockpit's walls" % jet)
		var low: float = INF
		for i: int in 60:
			VfxManager._probed_process(1.0 / 60.0)
			if i > 20:
				low = minf(low, light.light_energy)
		assert_true(light.visible, "%s burns" % jet)
		assert_gt(low, float(light.get_meta(&"energy")) * VfxManager.fire_light() * 0.7, "%s trembles, it does not flicker" % jet)
		p.emitting = false
		for i: int in 30:
			VfxManager._probed_process(1.0 / 60.0)
		assert_false(light.visible, "%s is out with its flame" % jet)
	VfxManager.spawn(&"muzzle_blast", Vector3.ZERO)
	VfxManager._probed_process(0.01)
	var full: float = ((VfxManager._flashes[-1] as Dictionary)["light"] as OmniLight3D).light_energy
	Settings.flash_intensity = 0.25
	VfxManager.spawn(&"muzzle_blast", Vector3.ZERO)
	VfxManager._probed_process(0.01)
	assert_lt(((VfxManager._flashes[-1] as Dictionary)["light"] as OmniLight3D).light_energy, full * 0.3, "the flash setting dims it")
	Settings.flash_intensity = flash


func test_what_a_moving_gun_lets_off_starts_with_its_speed() -> void:
	var run := Vector3(28.0, 0.0, 0.0)
	VfxManager.spawn(&"muzzle_blast", Vector3.ZERO, Vector3.FORWARD, 1.0, run)
	var fx: Node3D = VfxManager._riding.keys()[0] as Node3D
	var kinds: Dictionary = {}
	for p: GPUParticles3D in fx.find_children("*", "GPUParticles3D", false, false):
		kinds[p.local_coords] = true
		assert_eq((p.process_material as ParticleProcessMaterial).inherit_velocity_ratio, 0.0 if p.local_coords else 1.0,
			"the smoke takes the speed along, the flame stays on the muzzle")
	assert_eq(kinds.size(), 2, "flames and smoke")
	for i: int in 30:
		VfxManager._ride(1.0 / 60.0)
	assert_almost_eq(fx.global_position.x, run.x * (VfxManager.RIDE_TIME - 1.0 / 60.0), 0.5, "it rides along for a moment")
	assert_eq(VfxManager._riding.size(), 0)
	VfxManager.clear()
	VfxManager.spawn(&"muzzle_blast", Vector3.ZERO, Vector3.FORWARD, 1.0)
	assert_eq(VfxManager._riding.size(), 0, "nothing to carry when it stands")

	var body := CharacterBody3D.new()
	_holder.add_child(body)
	var smoke: GPUParticles3D = VfxManager.attach(&"gun_smoke", body, Vector3(0.0, 0.0, -10.0))
	var rain: GPUParticles3D = VfxManager.attach(&"rain", body)
	assert_eq((smoke.process_material as ParticleProcessMaterial).inherit_velocity_ratio, 1.0)
	assert_eq((rain.process_material as ParticleProcessMaterial).inherit_velocity_ratio, 0.0, "rain does not run along")
	VfxManager.wake(body, Vector3.ZERO, Vector3.ONE * 30.0)
	var push: GPUParticlesAttractorBox3D = body.get_node(^"Wake")
	for i: int in 60:  # it walks and turns: the muzzle swings on top of the walk
		body.global_position += run / 60.0
		body.rotation.y += 1.0 / 60.0
		body.velocity = run
		VfxManager._ride(1.0 / 60.0)
	var rider: Array = VfxManager._riders.filter(func(r: Array) -> bool: return is_same(r[0], smoke))[0]
	var want: Vector3 = run + Vector3.UP.cross(smoke.global_position - body.global_position)
	assert_almost_eq((rider[3] as Vector3).distance_to(want), 0.0, 1.0, "the speed of the muzzle, its swing included")
	assert_true(push.visible)
	assert_lt(push.strength, 0.0, "it pushes")
	assert_almost_eq(push.global_basis.z.dot(run.normalized()), 1.0, 0.001, "along the way it goes")
	body.global_position += Vector3(4000.0, 0.0, 0.0)  # the world's origin moved
	VfxManager._ride(1.0 / 60.0)
	assert_almost_eq((rider[3] as Vector3).x, run.x, 0.01, "a jump is no speed")
	body.velocity = Vector3.ZERO
	VfxManager._ride(1.0 / 60.0)
	assert_false(push.visible, "still air round a standing one")


func test_particles_draw_at_their_scale() -> void:
	for e: StringName in [&"explosion", &"blood_mist", &"blood_spray"]:
		var fx: Node3D = EffectLibrary.build(e, 1.0)
		add_child_autofree(fx)
		for c: Node in fx.get_children():
			var p := c as GPUParticles3D
			if p == null:
				continue
			var mat: Material = (p.draw_pass_1 as QuadMesh).material
			if mat is ShaderMaterial and (mat as ShaderMaterial).shader == EffectLibrary.PUFF_SHADER:
				continue  # reads the particle's own matrix
			if p.transform_align == GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY:
				assert_true(mat is ShaderMaterial, "%s: stretched drops pick their atlas frame in the streak shader" % e)
			else:
				assert_true((mat as StandardMaterial3D).billboard_keep_scale, "%s: billboards keep the particle's scale" % e)
	var spray: Node3D = EffectLibrary.build(&"blood_spray", 1.0)
	add_child_autofree(spray)
	assert_eq((spray.get_child(0) as GPUParticles3D).transform_align, GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY,
		"drops stretch along their velocity")
