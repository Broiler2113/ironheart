extends Scenario
## Spec v2.3 2.5 perf scenarios. One script, one tiny .tscn per `kind`. Each
## runs a load for `duration` seconds on the Medium tier, samples every
## physics frame and writes user://perf/<kind>.csv (one row a second) plus a
## row in user://perf/summary.csv. The checks are the hardware-independent
## counts of data/perf/budgets.tres (the CI gate); frame time is reported,
## not gated, because it needs the reference machine (docs/PERF_REPORT.md).
## Draw calls (the main view's, as the budget counts them), triangles and VRAM
## read 0 headless; run the scene under a display (xvfb-run) to gate them.

const STREAM_WORLD: String = "res://scenes/world/stream_world.tscn"

@export var kind: StringName = &""
@export var duration: float = 30.0

var budgets: PerfBudgets = PerfBudgets.get_budgets()
var frame_ms: PackedFloat32Array = []
var rows: PackedStringArray = ["t,frame_ms_mean,frame_ms_max,particles,emitters,lights,shadowed,bodies,fires,nodes,ram_mb,draw_calls,primitives"]
var peak: Dictionary = {"particles": 0, "emitters": 0, "lights": 0, "shadowed": 0, "bodies": 0, "fires": 0, "nodes": 0, "ram_mb": 0, "draw_calls": 0, "primitives": 0}
var _second: PackedFloat32Array = []
var _last: int = 0
var _sampling: bool = false
var _t: float = 0.0
var _counts: Dictionary = {}
var _own_usec: int = 0  ## this sampler's own time, taken off the next frame
var probe_sum: Dictionary = {}  ## PerfProbe key -> total usec
var probe_peak: Dictionary = {}  ## PerfProbe key -> worst frame usec
var unready_min: float = INF  ## streaming_sprint: closest a near chunk without its buildings came
const KEEP_UP: float = 40.0  ## m: unbuilt chunks stay at least this far off at 100 m/s (80 to 163 measured)
## Spec v2.3 7.1: the S0 baseline (docs/PERF_REPORT.md: particles and emitters
## average / peak) each scene's effect density is measured against.
const BASELINE: Dictionary = {
	&"monster_plus_4_mechs": [3890.0, 12162.0, 18.0, 38.0], &"mass_collapse": [394.0, 3929.0, 17.9, 20.0],
	&"blood_storm": [1118.0, 2367.0, 1.9, 14.0], &"fire_spread_forest": [389.0, 1299.0, 20.8, 33.0],
	&"dense_downtown": [432.0, 1546.0, 1.0, 13.0], &"storm_weather": [446.0, 1550.0, 2.0, 14.0],
}
var fx := {"particles": [], "emitters": [], "coverage": [], "overdraw": [], "blood": []}  ## Arrays: a packed one read out of a Dictionary is a copy


func _enter_tree() -> void:
	if kind == &"streaming_sprint":
		scene_path = STREAM_WORLD


func configure_arena(a: Arena) -> void:
	Settings.quality = Settings.Quality.MEDIUM
	Settings.apply()
	if kind in [&"dense_forest", &"fire_spread_forest"]:
		a.biome = BiomeDef.get_def(&"forest")
	if kind == &"storm_weather":
		WeatherManager.set_plan(&"storm", &"autumn", &"day")


func run() -> void:
	timeout_sec = duration + 240.0
	GameState.god_mode = true
	if arena:
		while arena.is_loading():
			await get_tree().process_frame
	else:
		var w: StreamWorld = scene as StreamWorld
		while not w.streamer.idle():
			await get_tree().process_frame
		w.streamer.commit_usec_peak = 0
	get_tree().physics_frame.connect(_sample)
	if kind == &"persistent_rubble_1m":
		_fill_rubble(1000000)
	PerfProbe.enabled = true
	PerfProbe.frame.clear()
	_sampling = true
	await _load()
	while _t < duration:
		await get_tree().physics_frame
	_sampling = false
	_report()


## Starts the load this kind measures.
func _load() -> void:
	match kind:
		&"streaming_sprint":
			var w: StreamWorld = scene as StreamWorld
			w.mech.set_controller(ScriptedPilot.new())
			var dir := Vector3(1.0, 0.0, 0.0)
			get_tree().physics_frame.connect(func() -> void:
				if _sampling:
					w.mech.global_position += dir * 100.0 / 60.0
					var at: Vector3 = WorldOrigin.to_map(w.mech.global_position)
					unready_min = minf(unready_min, w.streamer.unready_distance(Vector2(at.x, at.z))))
			return
		&"mass_collapse":
			arena.monster.ai.frozen = true
			var b: Building = arena.city.tallest()
			var near: Array[Building] = arena.city.buildings.filter(func(o: Building) -> bool:
				return o != b and o.global_position.distance_to(b.global_position) < 90.0)
			_collapse(b)
			for o: Building in near.slice(0, 4):
				_collapse(o)
			return
		&"interior_reveal":
			# Spec v2.8 6: shells tear one near building after another open.
			arena.monster.ai.frozen = true
			var eye: Vector3 = arena.mech.global_position
			var round_it: Array[Building] = arena.city.buildings.filter(func(o: Building) -> bool:
				return not o.archetype.rooms.is_empty() and o.height() > 24.0 and o.global_position.distance_to(eye) < 170.0)
			round_it.sort_custom(func(a: Building, b: Building) -> bool: return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
			for k: int in 14:
				var b: Building = round_it[k % mini(round_it.size(), 7)]
				var at: Vector3 = b.to_global(Vector3(0.0, b.height() * (0.35 if k < 7 else 0.65), 0.0))
				at += ((eye - at) * Vector3(1.0, 0.0, 1.0)).normalized() * b.footprint_size().x * 0.5
				var info := DamageInfo.make(420.0, DamageInfo.Type.EXPLOSIVE, at, (at - eye).normalized(), null)
				info.radius = 11.0
				Combat.explode(arena.get_world_3d().direct_space_state, at, 11.0, info, Layers.BUILDINGS | Layers.LOW_BUILDINGS)
				await wait(1.5)
			return
		&"persistent_rubble_1m":
			# A million records already on the map (before sampling), the bot
			# fighting over them (its shots wake pieces), debris storms on top.
			arena.monster.ai.frozen = true
			arena.mech.set_controller(BotPilot.new())
			for i: int in 5:
				arena.city.debug_debris_storm()
				await wait(3.0)
			return
		&"blood_storm":  # spec v2.3 8.5: every spray kind at once, jets and storms on top
			var mon: Monster = arena.monster
			mon.ai.frozen = true
			var c: Vector3 = mon.global_position + Vector3.UP * mon.stats.height * 0.6
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			var bursts: Array[StringName] = [&"fan", &"exit", &"strands", &"curtain", &"mist", &"chunk_shower"]
			get_tree().physics_frame.connect(func() -> void:
				var f: int = Engine.get_physics_frames()
				if not _sampling:
					return
				if f % 6 == 0:
					VfxManager.spray(bursts[rng.randi() % bursts.size()], c + Vector3(rng.randf_range(-20.0, 20.0), rng.randf_range(-15.0, 15.0), rng.randf_range(-20.0, 20.0)),
						Vector3(rng.randf_range(-1.0, 1.0), 1.0, rng.randf_range(-1.0, 1.0)).normalized(), rng.randf_range(1.0, 2.5), Vector3.ZERO, arena.mech.global_position)
				if f % 240 == 0:
					mon.blood.open(&"core", mon, c, Vector3(rng.randf_range(-1.0, 1.0), 0.4, rng.randf_range(-1.0, 1.0)), 5.0 * mon.spray_scale())
				if f % 480 == 0:
					VfxManager.spray(&"blood_storm", c, Vector3.UP, mon.spray_scale()))
		&"corpse_pool":  # spec v2.9 7: a dead kaiju empties itself onto the street
			var dead: Monster = arena.monster
			var heart: Vector3 = dead.global_position + Vector3.UP * dead.stats.height * 0.5
			for id: StringName in [&"head", &"left_arm", &"core"]:
				dead.blood.open(id, dead, heart, Vector3(0.0, 0.3, 1.0), 5.0 * dead.spray_scale())
			dead._die()
		&"blast_chunking":  # spec v2.9 6: a salvo a third of a second, a big shell every two, all over it
			var worn: Monster = arena.monster
			worn.ai.frozen = true
			var parts: Array[StringName] = [&"core", &"head", &"left_arm", &"right_arm", &"tail"]
			get_tree().physics_frame.connect(func() -> void:
				var f: int = Engine.get_physics_frames()
				if not _sampling or f % 20 != 0:
					return
				@warning_ignore("integer_division")
				var hb: Area3D = worn.body.hitboxes[parts[f / 20 % parts.size()]][0]
				var bang := DamageInfo.make(1600.0 if f % 120 == 0 else 150.0, DamageInfo.Type.EXPLOSIVE, hb.global_position + worn.global_basis.z * 6.0, -worn.global_basis.z, null)
				bang.radius = 18.0 if f % 120 == 0 else 10.0
				worn.model.hp[hb.get_meta(&"part_id")] = 1e6
				Combat.hit(hb, bang)
				VfxManager.spawn(&"explosion", bang.position, worn.global_basis.z, bang.radius / 8.0))
		&"glass_blood":  # spec v2.9 5: the window takes blood all the time, and is wiped
			arena.monster.ai.frozen = true
			var hit_me: Mech = arena.mech
			get_tree().physics_frame.connect(func() -> void:
				var f: int = Engine.get_physics_frames()
				if _sampling and f % 6 == 0:
					var ahead: Vector3 = -hit_me.cockpit.global_basis.z
					VfxManager.spray(&"fan", hit_me.cockpit.global_position + ahead * 20.0, -ahead, 1.0)
				if _sampling and f % 300 == 0:
					hit_me.cockpit.glass_state.start_wipe())
		&"fire_spread_forest":
			var m: Vector3 = arena.mech.global_position
			for i: int in 6:
				arena.city.start_fire(m + Vector3(cos(i * 1.05), 0.0, sin(i * 1.05)) * 120.0, 12.0, 60.0)
		&"monster_plus_4_mechs":
			var bank: EnemyMechBank = EnemyMechBank.get_bank()
			var p: Mech = arena.mech
			var ids: Array[StringName] = [&"skirmisher", &"assault", &"sniper", &"jammer"]
			for i: int in ids.size():
				var pos: Vector3 = p.global_position + Vector3(cos(i * 1.57), 0.0, sin(i * 1.57)) * 180.0
				pos.y = 0.0
				Mech.spawn_enemy(arena, bank.get_archetype(ids[i]), bank.get_profile(PilotProfile.Tier.REGULAR), pos, 200 + i, 2, p, false, null, "PERF-%d" % i)
	arena.mech.set_controller(BotPilot.new())


func _sample() -> void:
	if not _sampling:
		return
	var now: int = Time.get_ticks_usec()
	for k: StringName in PerfProbe.frame:
		var us: int = PerfProbe.frame[k]
		probe_sum[k] = int(probe_sum.get(k, 0)) + us
		probe_peak[k] = maxi(int(probe_peak.get(k, 0)), us)
	PerfProbe.frame.clear()
	if _last > 0:
		var ms: float = float(now - _last - _own_usec) / 1000.0
		frame_ms.append(ms)
		_second.append(ms)
	_last = now
	_t += 1.0 / 60.0
	var f: int = Engine.get_physics_frames()
	if f % 10 == 0 or _counts.is_empty():
		_counts["particles"] = VfxManager.active_particles()
		_counts["bodies"] = DebugOverlay.awake_rigid_bodies()
		_counts["fires"] = arena.city.fire_count() if arena and arena.city else 0
		_counts["nodes"] = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		_counts["ram_mb"] = int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)
		_counts["draw_calls"] = RenderingServer.viewport_get_render_info(get_viewport().get_viewport_rid(),
			RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		_counts["primitives"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	if f % 30 == 0 or not _counts.has("lights"):
		var emitters: int = 0
		for n: Node in get_tree().root.find_children("*", "GPUParticles3D", true, false):
			# A sub-emitter (a splash) stays "emitting" while it waits for its parent's drops.
			if (n as GPUParticles3D).emitting and (n as GPUParticles3D).is_visible_in_tree() and not n.get_parent() is GPUParticles3D:
				emitters += 1
		var lights: int = 0
		var shadowed: int = 0
		for n: Node in get_tree().root.find_children("*", "Light3D", true, false):
			var l := n as Light3D
			if l is DirectionalLight3D or not l.is_visible_in_tree() or l.light_energy <= 0.0:
				continue
			if l.light_cull_mask & Layers.RENDER_WORLD == 0:  # the cabin's own lamps light nothing else
				continue
			lights += 1
			shadowed += 1 if l.shadow_enabled else 0
		_counts["emitters"] = emitters
		_counts["lights"] = lights
		_counts["shadowed"] = shadowed
	for k: String in peak.keys():
		peak[k] = maxi(int(peak[k]), int(_counts.get(k, 0)))
	if _second.size() >= 60:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam:
			var m: Dictionary = EffectMetrics.sample(cam, Vector2(get_viewport().get_visible_rect().size), VfxManager.live_emitters())
			(fx["particles"] as Array).append(VfxManager.active_particles())
			(fx["emitters"] as Array).append(float(_counts["emitters"]))  # counted as the S0 baseline was
			(fx["coverage"] as Array).append(float(m["coverage"]))
			(fx["overdraw"] as Array).append(float(m["overdraw_p95"]))
			(fx["blood"] as Array).append(VfxManager.gouts.flying * 48)  # BLOOD_DROPS
		var mean: float = 0.0
		var mx: float = 0.0
		for v: float in _second:
			mean += v / _second.size()
			mx = maxf(mx, v)
		rows.append("%.0f,%.2f,%.2f,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d" % [_t, mean, mx, _counts["particles"], _counts["emitters"],
			_counts["lights"], _counts["shadowed"], _counts["bodies"], _counts["fires"], _counts["nodes"], _counts["ram_mb"],
			_counts["draw_calls"], _counts["primitives"]])
		_second.clear()
	if kind == &"streaming_sprint" and not frame_ms.is_empty():
		# 100 m/s of real time: headless frames run as fast as they can, and the loading threads would get a quarter of theirs.
		OS.delay_usec(maxi(16667 - int(frame_ms[-1] * 1000.0) - (Time.get_ticks_usec() - now), 0))
	_own_usec = Time.get_ticks_usec() - now


func _report() -> void:
	var sorted: PackedFloat32Array = frame_ms.duplicate()
	sorted.sort()
	var pct: Callable = func(q: float) -> float: return sorted[mini(int(sorted.size() * q), sorted.size() - 1)] if not sorted.is_empty() else 0.0
	var line: String = "%s,%d,%.2f,%.2f,%.2f,%.2f,%d,%d,%d,%d,%d,%d,%d,%d" % [kind, frame_ms.size(), pct.call(0.5), pct.call(0.95),
		pct.call(0.99), sorted[sorted.size() - 1] if not sorted.is_empty() else 0.0, peak["particles"], peak["emitters"],
		peak["lights"], peak["shadowed"], peak["bodies"], peak["fires"], peak["nodes"], peak["ram_mb"]]
	print("perf %s: frames %d p50 %.2f p95 %.2f p99 %.2f ms; peaks particles %d emitters %d lights %d (%d shadowed) bodies %d fires %d nodes %d RAM %d MB" % [
		kind, frame_ms.size(), pct.call(0.5), pct.call(0.95), pct.call(0.99), peak["particles"], peak["emitters"],
		peak["lights"], peak["shadowed"], peak["bodies"], peak["fires"], peak["nodes"], peak["ram_mb"]])
	var keys: Array = probe_sum.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return int(probe_sum[a]) > int(probe_sum[b]))
	var top: PackedStringArray = []
	for k: StringName in keys.slice(0, 12):
		top.append("%s %.2f/%.1f" % [k, float(probe_sum[k]) / 1000.0 / maxf(frame_ms.size(), 1.0), float(probe_peak[k]) / 1000.0])
	print("perf %s systems (mean/peak ms per frame): %s" % [kind, ", ".join(top)])
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return int(probe_peak[a]) > int(probe_peak[b]))
	var worst: PackedStringArray = []
	for k: StringName in keys.slice(0, 6):
		worst.append("%s %.1f" % [k, float(probe_peak[k]) / 1000.0])
	print("perf %s worst frames (ms): %s" % [kind, ", ".join(worst)])
	DirAccess.make_dir_recursive_absolute("user://perf")
	FileAccess.open("user://perf/%s.csv" % kind, FileAccess.WRITE).store_string("\n".join(rows) + "\n")
	var summary: String = "user://perf/summary.csv"
	var old: String = FileAccess.get_file_as_string(summary) if FileAccess.file_exists(summary) else \
		"kind,frames,p50,p95,p99,max,particles,emitters,lights,shadowed,bodies,fires,nodes,ram_mb\n"
	var kept: PackedStringArray = []
	for l: String in old.split("\n", false):
		if not l.begins_with(String(kind) + ","):
			kept.append(l)
	kept.append(line)
	FileAccess.open(summary, FileAccess.WRITE).store_string("\n".join(kept) + "\n")
	check(int(peak["bodies"]) <= budgets.active_bodies, "awake rigid bodies within budget (%d / %d)" % [peak["bodies"], budgets.active_bodies])
	check(int(peak["particles"]) <= budgets.particles_peak, "particles within the peak budget (%d / %d)" % [peak["particles"], budgets.particles_peak])
	check(int(peak["lights"]) <= budgets.lights_shadowless + budgets.lights_shadowed, "dynamic lights within budget (%d)" % peak["lights"])
	check(int(peak["shadowed"]) <= budgets.lights_shadowed, "shadowed lights within budget (%d / %d)" % [peak["shadowed"], budgets.lights_shadowed])
	check(int(peak["ram_mb"]) <= budgets.ram_mb, "RAM within budget (%d MB)" % peak["ram_mb"])
	if int(peak["primitives"]) > 0:  # a real renderer
		check(int(peak["draw_calls"]) <= budgets.draw_calls, "main view draw calls within budget (peak %d / %d)" % [peak["draw_calls"], budgets.draw_calls])
		check(int(peak["primitives"]) <= budgets.triangles, "triangles within budget (peak %d / %d)" % [peak["primitives"], budgets.triangles])
	_effect_report()
	if kind == &"streaming_sprint":  # spec v2.3 4.5: the hitch test at 100 m/s
		var st: ChunkStreamer = (scene as StreamWorld).streamer
		check(st.commit_usec_peak <= 4000, "loading takes at most 4 ms of a frame (peak %.2f ms: %s)" % [st.commit_usec_peak / 1000.0, st.step_peak_what])
		check(unready_min >= KEEP_UP, "loading keeps up: real buildings within %.0f m all the way (closest gap %.0f m)" % [KEEP_UP, unready_min])
	if arena and arena.city:
		var pool: DebrisPool = arena.city.debris
		var reg: DebrisRegistry = pool.registry
		check(reg.created == reg.active + reg.frozen + reg.baked, "no debris deleted (%d made = %d + %d + %d)" % [reg.created, reg.active, reg.frozen, reg.baked])
		check(pool.colliders <= budgets.static_colliders, "rubble colliders within budget (%d / %d)" % [pool.colliders, budgets.static_colliders])
		if kind == &"blast_chunking":
			var shell: ShellDamage = arena.monster.body.shell
			var off := func(l: int) -> int: return Array(shell.lost[l]).reduce(func(a: int, b: int) -> int: return a + b, 0)
			check(shell.waiting.size() <= 6, "the blasts are worked off as they come (%d wait)" % shell.waiting.size())
			print("perf blast_chunking: %d cells of hide and %d of flesh off, %d pieces" % [off.call(0), off.call(1), reg.created])
			check(int(off.call(0)) > 300, "and strip it")
		if kind == &"interior_reveal":
			var rooms: int = 0
			var triangles: int = 0
			var most: int = 0
			for b: Building in arena.city.buildings:
				for i: int in b._rooms:
					if b.wreck != null and b.wreck.stands(i + 2 * b.grid.size()):
						rooms += 1
						var piece: FractureSet.Piece = (b.wreck._standing[i + 2 * b.grid.size()] as Wreckage.Standing).piece
						triangles += roundi((piece.mesh as ArrayMesh).surface_get_array_index_len(0) / 3.0)
				most = maxi(most, b._rooms.size())
			print("perf interior_reveal: %d rooms stand open (%d triangles before their LODs), %d people climbed out" % [rooms, triangles, arena.city.occupants.jumped])
			check(rooms > 40, "the breaches show rooms")
			check(most <= Building.MOST_ROOMS, "at most %d rooms of one building laid open (%d)" % [Building.MOST_ROOMS, most])
		if kind == &"persistent_rubble_1m":
			check(reg.records() + reg.active >= 1000000, "a million records kept (%d)" % reg.records())


## Spec v2.3 7.1: effect density against the S0 baseline (multiples of its
## average and peak particles and emitters), coverage and overdraw estimates
## (EffectMetrics); overdraw is gated by the layer budget.
func _effect_report() -> void:
	var stat := func(k: String) -> Vector2:
		var a: Array = fx[k]
		var s: float = 0.0
		var mx: float = 0.0
		for v: float in a:
			s += v
			mx = maxf(mx, v)
		return Vector2(s / maxf(a.size(), 1.0), mx)
	var p: Vector2 = stat.call("particles")
	var e: Vector2 = stat.call("emitters")
	var c: Vector2 = stat.call("coverage")
	var o: Vector2 = stat.call("overdraw")
	var line: String = "effects %s: particles avg %.0f peak %.0f, emitters avg %.1f peak %.0f, coverage avg %.1f%% peak %.1f%%, overdraw p95 peak %.1f layers" % [
		kind, p.x, p.y, e.x, e.y, c.x * 100.0, c.y * 100.0, o.y]
	if BASELINE.has(kind):
		var b: Array = BASELINE[kind]
		line += "; x baseline: particles %.1f avg / %.1f peak, emitters %.1f avg / %.1f peak" % [p.x / float(b[0]), p.y / float(b[1]), e.x / float(b[2]), e.y / float(b[3])]
	if kind in [&"blood_storm", &"corpse_pool", &"glass_blood", &"blast_chunking"]:  # spec v2.9 7.1: 15,000 drops sustained, 60,000 at peak (Medium)
		var bl: Vector2 = stat.call("blood")
		var cap: float = budgets.particles_sustained * float(VfxManager.budget.cfg.shares[&"blood"])
		line += "; blood avg %.0f peak %.0f" % [bl.x, bl.y]
		check(bl.x <= cap * 1.05, "blood droplets sustained within %.0f (%.0f)" % [cap, bl.x])
		check(bl.y <= 60000.0, "blood droplets at peak within 60,000 (%.0f)" % bl.y)
		check(bl.x > 0.0, "blood flew")
	print(line)
	check(o.y <= budgets.overdraw_layers, "effect overdraw within the layer budget (p95 peak %.1f / %d)" % [o.y, budgets.overdraw_layers])


## Spec v2.3 5.10: `n` rubble records over the city (5% big enough for their
## own colliders), built at once.
func _fill_rubble(n: int) -> void:
	var pool: DebrisPool = arena.city.debris
	var r := RandomNumberGenerator.new()
	r.seed = 11
	var tints: Array[Color] = [Color(0.5, 0.48, 0.45), Color(0.42, 0.4, 0.38), Color(0.6, 0.57, 0.52), Color(0.36, 0.33, 0.31)]
	var t0: int = Time.get_ticks_msec()
	for i: int in n:
		var s: float = r.randf_range(1.5, 4.0) if r.randf() < 0.05 else r.randf_range(0.3, 1.4)
		var size := Vector3(s, s * r.randf_range(0.4, 0.9), s * r.randf_range(0.6, 1.0))
		var p := Vector3(r.randf_range(-600.0, 600.0), size.y * 0.5, r.randf_range(-600.0, 600.0))
		pool.registry.put_new(Transform3D(Basis(Vector3.UP, r.randf() * TAU) * Basis.from_scale(size), p), tints[i % tints.size()])
	var t1: int = Time.get_ticks_msec()
	for k: Vector2i in pool.registry.cells:
		pool._mark(k)
	pool._update_ring()
	pool.flush()
	print("perf persistent_rubble_1m: %d records in %d cells, filled %d ms, built %d ms, %d colliders, %.0f MB" % [
		pool.registry.records(), pool.registry.cells.size(), t1 - t0, Time.get_ticks_msec() - t1, pool.colliders, pool.registry.bytes() / 1048576.0])


## Shoots out a building's ground floor.
func _collapse(b: Building) -> void:
	var g: BuildingGrid = b.grid
	for z: int in g.nz:
		for x: int in g.nx:
			var i: int = g.idx(x, 0, z)
			if g.is_alive(i):
				Combat.hit(b, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, b.to_global(g.center(i)), Vector3.FORWARD, null))
