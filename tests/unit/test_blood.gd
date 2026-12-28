extends GutTest
## Physical blood (spec v2.9 10): every cubic metre poured is somewhere (in
## the air, dried on, running, in pools, on the mech, off the map); a parcel
## flies by gravity, drag and wind and lands where that takes it; its mark
## tells the angle and force it came with; it runs down walls, round their
## edges and drips; pools spread; a body holds only so much of it and its
## wounds beat, clot and run dry; Off removes it, Reduced halves it and stops
## it flowing; nothing that lies there is ever deleted.

var _gore: int
var _wind: Vector2
var _detail: float


func before_each() -> void:
	_gore = Settings.gore
	_wind = WeatherManager.wind
	_detail = VfxManager.flow.detail
	WeatherManager.wind = Vector2.ZERO
	_set_gore(Settings.Gore.FULL)
	VfxManager.clear()
	_block(Vector3(800.0, 2.0, 800.0), Vector3(0.0, -1.0, 0.0))


func after_each() -> void:
	WeatherManager.wind = _wind
	_set_gore(_gore)
	VfxManager.flow.detail = _detail
	VfxManager.clear()


func _block(size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	body.position = at
	add_child_autofree(body)


func _set_gore(level: int) -> void:
	Settings.gore = level
	Settings.changed.emit()


## m3 that is in none of the places it can be.
func _missing() -> float:
	var g: BloodGouts = VfxManager.gouts
	var f: BloodFlow = VfxManager.flow
	return g.poured - g.airborne - g.on_mech - g.lost - f.landed - f.running - f.pooled


func _kinds(kind: BloodField.Kind) -> Array[int]:
	var out: Array[int] = []
	for id: int in VfxManager.blood.count():
		if int(VfxManager.blood.marks[id * BloodField.FLOATS + 3]) == kind:
			out.append(id)
	return out


func _mark(id: int, k: int) -> float:
	return VfxManager.blood.marks[id * BloodField.FLOATS + k]


func test_every_drop_poured_is_somewhere() -> void:
	_block(Vector3(20.0, 12.0, 4.0), Vector3(0.0, 6.0, -10.0))
	for id: StringName in [&"fan", &"curtain", &"exit"] as Array[StringName]:
		VfxManager.spray(id, Vector3(0.0, 10.0, 0.0), Vector3(0.0, 0.5, -1.0).normalized(), 1.5)
	var poured: float = VfxManager.gouts.poured
	assert_gt(poured, 5.0)
	for i: int in 6:
		await wait_seconds(0.7)
		assert_almost_eq(_missing(), 0.0, poured * 0.001, "after %.1f s" % ((i + 1) * 0.7))
	assert_eq(VfxManager.gouts.poured, poured, "drips are not counted twice")
	assert_gt(VfxManager.flow.pooled, 0.1, "it gathers in pools")
	assert_false(_kinds(BloodField.Kind.RUN).is_empty(), "and runs down the wall")


func test_a_parcel_flies_as_gravity_drag_and_wind_take_it() -> void:
	WeatherManager.wind = Vector2(8.0, 0.0)
	var g: BloodGouts = VfxManager.gouts
	g._blow()
	g.throw(Vector3(0.0, 20.0, 0.0), Vector3(0.0, 0.0, -20.0), 0.2, 1.0, 0.1)
	var i: int = posmod(g._next - 1, BloodGouts.MAX)
	# The same way, worked out step by step.
	var at := Vector3(0.0, 20.0, 0.0)
	var v := Vector3(0.0, 0.0, -20.0)
	var k: float = g._drag[i]
	for s: int in 1000:
		v += (Vector3(8.0, 0.0, 0.0) - v) * k * 0.001 + Vector3.DOWN * BloodGouts.GRAVITY * 0.001
		at += v * 0.001
	assert_lt(g._at(i, 1.0).distance_to(at), 0.05, "after a second it is where the steps end")
	assert_gt(g._at(i, 1.0).x, 0.1, "the wind takes it along")
	assert_gt(BloodGouts.drag_of(0.02), BloodGouts.drag_of(0.2) * 4.0, "small drops are slowed far more than big ones")
	await wait_seconds(2.0)
	assert_eq(_kinds(BloodField.Kind.SPLAT).size(), 1, "and it lands")
	assert_almost_eq(_mark(0, 1), 0.0, 0.05, "on the ground")


func test_a_mark_tells_how_it_came() -> void:
	var f: BloodFlow = VfxManager.flow
	f.land(Vector3.ZERO, Vector3.UP, Vector3.DOWN * 20.0, 0.1, 0.05, 1.0, 3)
	f.land(Vector3(20.0, 0.0, 0.0), Vector3.UP, Vector3(20.0, -5.0, 0.0), 0.1, 0.05, 1.0, 3)
	f.land(Vector3(40.0, 0.0, 0.0), Vector3.UP, Vector3.DOWN * 2.0, 0.1, 0.05, 1.0, 3)
	var s: Array[int] = _kinds(BloodField.Kind.SPLAT)
	assert_almost_eq(_mark(s[0], 11), 1.0, 0.001, "straight down: round")
	assert_almost_eq(_mark(s[1], 11), 1.0 / sin(atan(0.25)), 0.01, "at a slant: as long as the angle's sine says")
	assert_almost_eq(_mark(s[1], 8), 1.0, 0.001, "and it points the way it went")
	assert_gt(_mark(s[0], 16), _mark(s[2], 16) * 3.0, "what comes down hard bursts")
	var seen: Dictionary = {}
	for k: int in 200:
		seen[BloodGouts.pattern(k)[0]] = true
	assert_eq(seen.size(), 200, "no two seeds make the same splat")


func test_drops_hold_what_the_parcel_holds() -> void:
	for v: float in [0.01, 0.3, 2.0] as Array[float]:
		var size: float = BloodGouts.drop_size(7, v)
		var sum: float = 0.0
		for d: Vector4 in BloodGouts.pattern(7):
			sum += 4.18879 * pow(size * d.w, 3.0)
		assert_almost_eq(sum, v, v * 0.001)


func test_it_runs_down_a_wall_and_drips_off_a_ledge() -> void:
	_block(Vector3(20.0, 10.0, 4.0), Vector3(0.0, 15.0, -10.0))  # a wall that ends 10 m up
	VfxManager.flow.land(Vector3(0.0, 11.0, -8.0), Vector3.BACK, Vector3(0.0, -4.0, -20.0), 0.3, 0.06, 0.6, 9)
	VfxManager.gouts.poured += 0.3
	var runs: Array[int] = _kinds(BloodField.Kind.RUN)
	assert_between(runs.size(), 1, 4, "its biggest drops run on")
	await wait_seconds(3.0)
	assert_gt(_mark(runs[0], 16), 0.5, "down the wall")
	assert_almost_eq(_mark(runs[0], 9), -1.0, 0.001)
	assert_gt(_kinds(BloodField.Kind.SPLAT).size(), 1, "and off its lower edge onto the ground")
	assert_almost_eq(_missing(), 0.0, 0.001)


func test_pools_join_and_spread() -> void:
	var f: BloodFlow = VfxManager.flow
	f._gather(Vector3.ZERO, Vector3.UP, 0.5)
	f._gather(Vector3(0.6, 0.0, 0.0), Vector3.UP, 0.5)
	assert_eq(_kinds(BloodField.Kind.POOL).size(), 1, "what comes down in a pool joins it")
	await wait_seconds(1.0)
	var soon: float = _mark(0, 16)
	await wait_seconds(2.0)
	assert_gt(_mark(0, 16), soon * 1.2, "it spreads")
	assert_lte(_mark(0, 16), BloodFlow.pool_width(1.0) + 0.001, "as far as there is blood for it")


func test_wounds_pulse_and_clot_but_a_body_never_runs_dry() -> void:
	var stats := load("res://data/monster/monster_stats.tres") as MonsterStats
	var b := BloodModel.new(stats)
	var node := Node3D.new()
	add_child_autofree(node)
	b.open(&"core", node, Vector3.ZERO, Vector3.UP, 6.0)
	var high: float = 0.0
	var low: float = INF
	for i: int in 60:
		high = maxf(high, b.flow(b.wounds[0]))
		low = minf(low, b.flow(b.wounds[0]))
		b.tick(1.0 / 60.0)
	assert_gt(high, low * 2.0, "it comes in heartbeats")
	b.open(&"core", node, Vector3(1.0, 0.0, 0.0), Vector3.UP, 1.0)
	assert_eq(b.wounds.size(), 1, "a hit in a wound opens it further")
	var outs: Array[float] = [0.0, 0.0]
	for n: int in 2:  # the second time as much as the first
		for i: int in 60 * 120:
			b._beat = 0.25  # at its height, so that only clotting tells
			for e: Array in b.tick(1.0 / 60.0):
				outs[n] += e[1]
		assert_true(b.wounds.is_empty(), "it clots")
		b.open(&"core", node, Vector3(1.0, 0.0, 0.0), Vector3.UP, 7.0)
	assert_gt(outs[1], outs[0] * 0.8)


func test_gore_settings() -> void:
	_set_gore(Settings.Gore.OFF)
	for id: StringName in BloodEmissionProfile.IDS:
		assert_eq(VfxManager.spray(id, Vector3(0.0, 10.0, 0.0), Vector3.UP), 0.0, "%s: Off removes all" % id)
	VfxManager.squirt(Vector3.UP * 5.0, Vector3.UP, 0.5, 1.0, 0.1)
	assert_eq(VfxManager.gouts.alive(), 0)
	_set_gore(Settings.Gore.REDUCED)
	for id: StringName in BloodEmissionProfile.IDS:
		var p: BloodEmissionProfile = BloodEmissionProfile.get_profile(id)
		var got: float = VfxManager.spray(id, Vector3(0.0, 10.0, 0.0), Vector3.UP)
		assert_almost_eq(got, 0.0 if p.kind in BloodEmissionProfile.FULL_ONLY else p.volume * 0.5, 0.001, "%s on Reduced" % id)
	VfxManager.clear()
	VfxManager.squirt(Vector3.UP * 5.0, Vector3(90.0, 0.0, 0.0), 0.5, 1.0, 0.1)
	assert_lte(VfxManager.gouts._speed[posmod(VfxManager.gouts._next - 1, BloodGouts.MAX)].length() ** 2 / BloodGouts.GRAVITY, 20.01, "no jet carries over 20 m")
	VfxManager.clear()
	VfxManager.flow.land(Vector3(0.0, 6.0, 0.0), Vector3.BACK, Vector3(0.0, 0.0, -20.0), 0.3, 0.06, 0.6, 9)
	assert_true(_kinds(BloodField.Kind.RUN).is_empty(), "stains, but they do not run")
	assert_eq(VfxManager.blood.count(), 1, "and they stay")
	_set_gore(Settings.Gore.FULL)
	for id: StringName in BloodEmissionProfile.IDS:
		assert_gt(VfxManager.spray(id, Vector3(0.0, 10.0, 0.0), Vector3.UP), 0.0, "%s on Full" % id)


func test_none_is_dropped_when_too_much_flies_at_once() -> void:
	for i: int in 20:
		VfxManager.spray(&"curtain", Vector3(i * 5.0, 10.0, 0.0), Vector3.UP, 1.0)
	assert_gt(VfxManager.gouts._waiting.size(), 0, "some of it waits")
	await wait_seconds(5.0)
	assert_eq(VfxManager.gouts._waiting.size(), 0, "and leaves a moment later")
	assert_almost_eq(_missing(), 0.0, VfxManager.gouts.poured * 0.001)


func test_blood_is_never_deleted() -> void:
	VfxManager.spray(&"fan", Vector3(5.0, 15.0, 5.0), Vector3.UP, 1.0)
	await wait_seconds(4.0)
	var field: BloodField = VfxManager.blood
	var was: int = hash(field.marks)
	var n: int = field.count()
	assert_gt(n, 3)
	# Its tiles give way to nearer ones, and come back as they were.
	var slots: int = field._slots.size()
	field._make_room()
	assert_eq(field._slots.size(), maxi(slots - 64, 0))
	assert_eq(hash(field.marks), was, "what lies there stays known")
	field._bring_back()
	assert_eq(field._slots.size(), slots, "and is shown again")
	for k: int in field._slots:
		assert_eq(field._due[k], field._on[k], "painted from all its marks")
		assert_eq(field._table.get_pixelv(field._place(k)).b, float(field._slots[k] + 1), "where the shader looks for it")


func test_wounds_severings_and_deaths_bleed() -> void:
	var debris := Node3D.new()
	add_child_autofree(debris)
	var m := Monster.new()
	m.debris_parent = debris
	add_child_autofree(m)
	await wait_physics_frames(2)
	m.ai.frozen = true
	var eye: Area3D = null
	for a: Area3D in m.body.hitboxes[&"head"]:
		if int(a.get_meta(&"zone_kind", -1)) == DamageInfo.Hit.WEAK:
			eye = a
	var before: Dictionary = VfxManager.spawned.duplicate()
	Combat.hit(eye, DamageInfo.make(100.0, DamageInfo.Type.KINETIC, eye.global_position, Vector3.FORWARD, null))
	assert_eq(_grew(before, &"exit"), 1, "a weak-point hit sprays out the far side")
	assert_eq(m.blood.wounds.size(), 1, "and leaves a wound that goes on bleeding")
	before = VfxManager.spawned.duplicate()
	for i: int in 30:
		Combat.hit(eye, DamageInfo.make(7.0, DamageInfo.Type.KINETIC, eye.global_position, Vector3.FORWARD, null))
	assert_between(_grew(before, &"exit"), 1, 5, "bullets add up to a spray")
	before = VfxManager.spawned.duplicate()
	var poured: float = VfxManager.gouts.poured
	m.kill_part(&"left_arm")
	assert_eq(_grew(before, &"curtain"), 1)
	assert_eq(_grew(before, &"chunk_shower"), 1)
	assert_gt(VfxManager.gouts.poured, poured)
	assert_true(m.blood.wounds.any(func(w: Dictionary) -> bool: return w["node"] is RigidBody3D), "the torn-off arm bleeds too")
	m.model.phase = 4
	before = VfxManager.spawned.duplicate()
	m.kill_part(&"core")
	assert_true(m.dead)
	assert_eq(_grew(before, &"curtain"), 1)
	assert_eq(_grew(before, &"blood_storm"), 1 if m.stats.size_class == &"large" else 0, "a Large death rains blood")
	poured = VfxManager.gouts.poured
	await wait_physics_frames(30)
	assert_gt(VfxManager.gouts.poured, poured, "a corpse goes on bleeding")


func _grew(before: Dictionary, id: StringName) -> int:
	var key := StringName("spray_" + String(id))
	return int(VfxManager.spawned.get(key, 0)) - int(before.get(key, 0))


func test_a_gout_lands_on_the_glass_where_it_crosses_it() -> void:
	var mech := Mech.new()
	add_child_autofree(mech)
	await wait_seconds(0.5)  # it settles on its feet
	var was: Node3D = GameState.mech
	GameState.mech = mech
	var cab: Cockpit = mech.cockpit
	var pane: GlassRegion = cab.glass_regions[0]
	var mark: Vector3 = pane.local_center + pane.local_basis * Vector3(0.6, -0.3, 0.0)
	# From 30 m ahead and 10 m up, there in a second.
	var from: Vector3 = cab.to_global(mark + Vector3(4.0, 10.0, -30.0))
	var g: BloodGouts = VfxManager.gouts
	var k: float = BloodGouts.drag_of(BloodGouts.drop_size(5, 0.3))
	var last := Vector3(0.0, -BloodGouts.GRAVITY / k, 0.0)
	g._add([from, last + (cab.to_global(mark) - from - last) / BloodGouts.reach(k, 1.0), 0.3, 0.8, 0.1, 0.0, 5, k])
	assert_true(cab.glass_state.is_clean())
	await wait_seconds(1.3)
	GameState.mech = was
	var film: GlassFilm = cab.glass_state.film
	assert_gt(film.covered(0), 0.0, "it lands on the glass")
	var middle := Vector2.ZERO
	var sum: float = 0.0
	for c: int in film.panes[0].cover.size():
		middle += Vector2(c % film.panes[0].nx + 0.5, floorf(c / float(film.panes[0].nx)) + 0.5) * GlassFilm.CELL * film.panes[0].cover[c]
		sum += film.panes[0].cover[c]
	middle /= sum
	assert_almost_eq(middle.x - pane.size.x * 0.5, 0.6, 0.35, "round where its middle came in")
	assert_gt(middle.y - pane.size.y * 0.5, 0.0, "in the lower half")
	assert_almost_eq(g.on_mech, 0.3, 0.001)


func test_every_profile_loads_and_builds() -> void:
	for id: StringName in BloodEmissionProfile.IDS:
		var p: BloodEmissionProfile = BloodEmissionProfile.get_profile(id)
		assert_not_null(p, "%s.tres exists" % id)
		assert_gt(p.volume, 0.0)
		var fx: Node3D = autofree(p.build(1.0))
		assert_eq(fx.get_child_count(), p.layers().size())
	assert_between(BloodEmissionProfile.get_profile(&"arterial").pulse_hz, 1.0, 2.0, "heartbeats (1 to 2 a second)")


## Spec v2.9 3.1: no splat is drawn by hand; every shape comes out of the
## shaders' physics.
func test_no_drawn_splats() -> void:
	for f: String in ["scripts/vfx/blood_field.gd", "scripts/vfx/blood_flow.gd", "scripts/vfx/blood_gouts.gd", "scripts/vfx/blood_emission_profile.gd",
			"shaders/blood_field.glsl", "shaders/blood_overlay.gdshader", "shaders/blood_drops.gdshader"]:
		var src: String = FileAccess.get_file_as_string("res://" + f)
		assert_false(src.is_empty(), f)
		for art: String in ["res://assets", "\"splat", "\"streak", "\"pool\"", "&\"strands\", \"fluid", "&\"fine\""]:
			assert_false(src.contains(art), "%s uses %s" % [f, art])


## Spec v2.9 4.1: blood is drops, never somebody's drawing of a splat.
func test_no_shader_samples_a_picture_of_blood() -> void:
	for f: String in DirAccess.get_files_at("res://shaders"):
		if f.get_extension() in ["gdshader", "gdshaderinc", "glsl"]:
			for line: String in FileAccess.get_file_as_string("res://shaders/" + f).split("\n"):
				var low: String = line.to_lower()
				assert_false("sampler" in low and "uniform" in low and ("blood" in low.get_slice(";", 0) or "splat" in low.get_slice(";", 0)), "%s: %s" % [f, line])
	assert_false(VfxManager.FLUID_DECALS.has(&"blood"))


## However much is shed at once, the queue stays short and no blood is lost.
func test_a_flood_waits_and_none_is_lost() -> void:
	var g: BloodGouts = VfxManager.gouts
	g.clear()
	for i: int in 2000:
		g.throw(Vector3(i % 7, 30.0, 0.0), Vector3.UP * 5.0, 0.01, 1.0, 0.1)
	assert_true(g.alive() <= BloodGouts.MAX + BloodGouts.QUEUE, "%d" % g.alive())
	var there: float = 0.0
	for i: int in BloodGouts.MAX:
		if g._gone[i] > g._time:
			there += g._volume[i]
	for p: Array in g._waiting:
		there += float(p[2])
	assert_almost_eq(there, 20.0, 0.01)
	var waits: int = g._waiting.size()
	VfxManager.spray(&"fan", Vector3(0.0, 30.0, 0.0), Vector3.UP, 1.0)
	assert_eq(g._waiting.size(), waits, "a kaiju's burst does not wait behind a dying crowd")
	g.clear()


func test_a_valley_fills() -> void:
	# Two slopes that face each other, 12 degrees each: what runs down one
	# gathers where they meet, it does not climb back and forth.
	for side: float in [-1.0, 1.0]:
		var b := StaticBody3D.new()
		b.collision_layer = Layers.WORLD
		var c := CollisionShape3D.new()
		c.shape = BoxShape3D.new()
		(c.shape as BoxShape3D).size = Vector3(40.0, 1.0, 40.0)
		b.add_child(c)
		add_child_autofree(b)
		b.global_transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(12.0) * side), Vector3(20.0 * side * cos(deg_to_rad(12.0)), 20.0 * sin(deg_to_rad(12.0)) + 50.0, 0.0))
	await wait_physics_frames(3)
	VfxManager.clear()
	var was: int = VfxManager.blood.count()
	VfxManager.flow.land(Vector3(4.0, 51.36, 0.0), Vector3(-sin(deg_to_rad(12.0)), cos(deg_to_rad(12.0)), 0.0), Vector3.DOWN * 10.0, 0.4, 0.1, 0.5, 7)
	for i: int in 400:
		VfxManager.flow.tick(0.05)
	assert_eq(VfxManager.flow.rivulets(), 0, "all of it has come to rest")
	assert_gt(VfxManager.flow.pooled, 0.05, "in a pool")
	assert_lt(VfxManager.blood.count() - was, 40, "without a trail of marks to and fro")
	VfxManager.clear()


func test_the_nearest_tiles_come_back() -> void:
	var f := BloodField.new()
	add_child_autofree(f)
	var cam := Camera3D.new()
	add_child_autofree(cam)
	cam.make_current()
	var stain := func(from: Vector3, long: int) -> void:
		for x: int in long:
			for z: int in 60:
				f.mark(BloodField.Kind.SPLAT, from + Vector3(x * 8.0 + 4.0, 0.0, z * 8.0 + 4.0) - WorldOrigin.offset, Vector3.UP, Vector3.DOWN, 1.0, 0.1, 0.2, 3, 0.2, 1.0, 48.0, 0.45, 0.5)
	stain.call(Vector3.ZERO, 30)
	cam.global_position = Vector3(1600.0, 0.0, 0.0)
	stain.call(Vector3(1600.0, 0.0, 0.0), 60)
	var here: int = BloodField.key(Vector3i.ZERO, 0)
	assert_false(f._slots.has(here), "the street it left gave its tiles up")
	cam.global_position = Vector3.ZERO
	for frame: int in ceili(f._away.size() / float(BloodField.LOOKS_A_FRAME)):
		f._bring_back()
	assert_true(f._slots.has(here), "and has them back within moments of its return")
	assert_almost_eq(BloodField.middle(here).y, 0.0, 0.01, "the ground runs through the middle of a brick")
