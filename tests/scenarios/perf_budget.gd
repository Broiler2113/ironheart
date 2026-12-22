extends Scenario
## M12: the spec's performance budgets (section 11) on the High tier,
## measured headless through two minutes of heavy fighting: the bot pilot
## against the live AI, the tallest building and two more brought down,
## an F8 debris storm. Checks active rigid bodies, emitting particles, the
## structural-integrity slice, building collider rebuilds per frame and the
## CPU time of a frame. GPU frame rate and draw calls need a real renderer
## (tools/perf_capture.sh).

var peak_bodies: int = 0
var peak_particles: int = 0
var peak_integrity: float = 0.0
var frame_ms: PackedFloat32Array = []  ## wall time per physics frame (headless runs unpaced)
var _sampling: bool = false
var _last: int = 0


func configure_arena(_a: Arena) -> void:
	Settings.quality = Settings.Quality.HIGH
	Settings.apply()


func run() -> void:
	timeout_sec = 400.0
	GameState.god_mode = true
	AudioManager.wait_ready()  # the menu covers the startup sound bake in the game
	while arena.is_loading():  # the effect prewarm happens behind the loading screen
		await get_tree().process_frame
	var city: City = arena.city
	var q: QualityPreset = Settings.quality_preset()
	arena.mech.set_controller(BotPilot.new())
	Building.rebuild_usec_peak = 0
	get_tree().physics_frame.connect(_sample)
	_sampling = true
	PerfProbe.enabled = true
	PerfProbe.frame.clear()
	await wait(3.0)
	_collapse(city.tallest())
	await wait(15.0)
	city.debug_debris_storm()
	await wait(10.0)
	var near: Array[Building] = city.buildings.filter(func(b: Building) -> bool: return not b.destroyed)
	near.sort_custom(func(a: Building, b: Building) -> bool:
		return a.global_position.distance_to(arena.mech.global_position) < b.global_position.distance_to(arena.mech.global_position))
	for b: Building in near.slice(0, 2):
		_collapse(b)
	await wait(90.0)
	_sampling = false
	var sorted: PackedFloat32Array = frame_ms.duplicate()
	sorted.sort()
	var mean: float = 0.0
	for v: float in frame_ms:
		mean += v
	mean /= maxf(float(frame_ms.size()), 1.0)
	var p99: float = sorted[int(sorted.size() * 0.99)]
	print("frames %d  frame ms mean %.2f  p99 %.2f  max %.2f" % [frame_ms.size(), mean, p99, sorted[sorted.size() - 1]])
	var keys: Array = _probe_peak.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return int(_probe_peak[a]) > int(_probe_peak[b]))
	var top: PackedStringArray = []
	for k: StringName in keys.slice(0, 14):
		top.append("%s %.1f" % [k, float(_probe_peak[k]) / 1000.0])
	print("worst frame per system (ms): ", ", ".join(top))
	print("integrity parts, worst (ms): ", ", ".join(keys.filter(func(k: StringName) -> bool: return String(k).begins_with("building.")).map(
		func(k: StringName) -> String: return "%s %.2f" % [k, float(_probe_peak[k]) / 1000.0])))
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return int(_probe_sum[a]) > int(_probe_sum[b]))
	top.clear()
	for k: StringName in keys.slice(0, 10):
		top.append("%s %.2f" % [k, float(_probe_sum[k]) / 1000.0 / maxf(frame_ms.size(), 1.0)])
	print("mean per frame by system (ms): ", ", ".join(top))
	keys = _slow_sum.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return int(_slow_sum[a]) > int(_slow_sum[b]))
	top.clear()
	for k: StringName in keys.slice(0, 10):
		top.append("%s %.2f" % [k, float(_slow_sum[k]) / 1000.0 / maxf(_slow, 1.0)])
	print("%d frames over 16.7 ms, mean by system (ms): %s" % [_slow, ", ".join(top)])
	print("peaks: rigid bodies %d/%d  particles %d/%d  integrity %.2f ms (worst job %.2f)  collider rebuilds %.2f ms" % [
		peak_bodies, q.debris_cap, peak_particles, int(VfxManager.budget.peak), peak_integrity,
		float(WorkScheduler.job_peak.get(&"integrity", 0)) / 1000.0, Building.rebuild_usec_peak / 1000.0])
	check(peak_bodies <= q.debris_cap, "active rigid bodies within the High cap (%d / %d)" % [peak_bodies, q.debris_cap])
	check(peak_particles <= int(VfxManager.budget.peak), "emitting particles within budget (%d / %d)" % [peak_particles, int(VfxManager.budget.peak)])
	var slices: PackedFloat32Array = _integrity.duplicate()
	slices.sort()
	var slice_p99: float = slices[int(slices.size() * 0.99)] if not slices.is_empty() else 0.0
	check(slice_p99 <= 2.5, "integrity slice stays near 2 ms (p99 %.2f ms over %d frames; worst %.2f, one job: a floor's solve or a collapse)" % [slice_p99, slices.size(), peak_integrity])
	check(Building.rebuild_usec_peak <= 2000, "collider rebuilds under 2 ms a frame (%.2f ms)" % (Building.rebuild_usec_peak / 1000.0))
	check(mean < 8.0 and p99 < 16.7, "a frame's CPU work leaves room for 60 FPS (mean %.2f ms, p99 %.2f ms)" % [mean, p99])
	check(sorted[sorted.size() - 1] < 33.3, "no hitch over two frames (worst %.1f ms)" % sorted[sorted.size() - 1])

var _probe_peak: Dictionary = {}  ## PerfProbe key -> worst frame usec
var _probe_sum: Dictionary = {}  ## PerfProbe key -> total usec
var _slow_sum: Dictionary = {}  ## PerfProbe key -> total usec in frames over 16.7 ms
var _slow: int = 0
var _integrity := PackedFloat32Array()  ## the integrity slice of each frame that ran one
var _integrity_frame: int = -1
var _own_usec: int = 0  ## this sampler's own time, taken off the next frame


func _sample() -> void:
	if not _sampling:
		return
	var now: int = Time.get_ticks_usec()
	var ms: float = float(now - _last - _own_usec) / 1000.0
	for k: StringName in PerfProbe.frame:
		_probe_peak[k] = maxi(int(_probe_peak.get(k, 0)), int(PerfProbe.frame[k]))
		_probe_sum[k] = int(_probe_sum.get(k, 0)) + int(PerfProbe.frame[k])
		if _last > 0 and ms > 16.7:
			_slow_sum[k] = int(_slow_sum.get(k, 0)) + int(PerfProbe.frame[k])
	PerfProbe.frame.clear()
	if _last > 0:
		frame_ms.append(ms)
		_slow += 1 if ms > 16.7 else 0
	_last = now
	peak_particles = maxi(peak_particles, VfxManager.active_particles())
	peak_integrity = maxf(peak_integrity, arena.city.integrity_ms)
	if arena.city.integrity_frame != _integrity_frame:  # it ran since the last sample
		_integrity_frame = arena.city.integrity_frame
		_integrity.append(arena.city.integrity_ms)
	if Engine.get_physics_frames() % 10 == 0:
		peak_bodies = maxi(peak_bodies, DebugOverlay.awake_rigid_bodies())
	_own_usec = Time.get_ticks_usec() - now  # the body search is ours, not the game's


## Shoots out a building's ground floor.
func _collapse(b: Building) -> void:
	var g: BuildingGrid = b.grid
	for z: int in g.nz:
		for x: int in g.nx:
			var i: int = g.idx(x, 0, z)
			if g.is_alive(i):
				Combat.hit(b, DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, b.to_global(g.center(i)), Vector3.FORWARD, null))
