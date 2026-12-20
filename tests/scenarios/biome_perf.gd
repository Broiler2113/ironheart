extends Scenario
## M19: every biome within the frame budget on High. Each biome's arena,
## the bot against the live AI, its mechanic going (an eruption, the dam's
## flood, a slab sliding, ice breaking), then frame times over the fight.
## Same CPU frame budget as perf_budget (mean under 8 ms, 99th percentile
## under a 60 FPS frame, no hitch over two frames).

const ARENA: String = "res://scenes/arena/arena.tscn"
const SAMPLE: float = 12.0

var frame_ms: PackedFloat32Array = []
var peak_bodies: int = 0
var _last: int = 0
var _own_usec: int = 0  ## this sampler's own time, taken off the next frame
var _probe_peak: Dictionary = {}  ## PerfProbe key -> worst frame usec


func _init() -> void:
	scene_path = ""


func run() -> void:
	timeout_sec = 600.0
	Settings.quality = Settings.Quality.HIGH
	Settings.apply()
	GameState.god_mode = true
	AudioManager.wait_ready()
	PerfProbe.enabled = true
	get_tree().physics_frame.connect(_sample)
	for b: BiomeDef in BiomeDef.all():
		await _biome(b)


func _biome(def: BiomeDef) -> void:
	if arena:
		arena.queue_free()
		await get_tree().physics_frame
	arena = (load(ARENA) as PackedScene).instantiate() as Arena
	arena.play_intro = false
	arena.biome = def
	add_child(arena)
	while arena.is_loading():
		await get_tree().process_frame
	var w: BiomeWorld = GameState.biome
	arena.mech.set_controller(BotPilot.new())
	await wait(2.0)  # first frames build and settle
	if def.vents > 0:
		w.sim.next_eruption[0] = 1.0
	if w.dam:
		w.sim.breach()
	if def.slabs > 0:
		_blast(w.sim.features["slabs"][0]["pos"], def.avalanche_force * 2.0)
	if def.lakes > 0:
		var lake: Vector2 = (w.sim.features["lakes"][0] as Rect2).get_center()
		_blast(Vector3(lake.x, 0.0, lake.y), def.ice_hp * 2.0)
	frame_ms.clear()
	peak_bodies = 0
	_last = 0
	_probe_peak.clear()
	await wait(SAMPLE)
	var sorted: PackedFloat32Array = frame_ms.duplicate()
	sorted.sort()
	var mean: float = 0.0
	for v: float in frame_ms:
		mean += v
	mean /= maxf(float(frame_ms.size()), 1.0)
	var p99: float = sorted[int(sorted.size() * 0.99)]
	var worst: float = sorted[sorted.size() - 1]
	print("%-10s frames %d  mean %.2f  p99 %.2f  max %.2f ms  bodies %d" % [def.id, frame_ms.size(), mean, p99, worst, peak_bodies])
	var keys: Array = _probe_peak.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return int(_probe_peak[a]) > int(_probe_peak[b]))
	var top: PackedStringArray = []
	for k: StringName in keys.slice(0, 5):
		top.append("%s %.1f" % [k, float(_probe_peak[k]) / 1000.0])
	print("  worst frame per system (ms): ", ", ".join(top))
	check(mean < 8.0 and p99 < 16.7, "%s: frames leave room for 60 FPS (mean %.2f, p99 %.2f ms)" % [def.id, mean, p99])
	check(worst < 33.3, "%s: no hitch over two frames (%.1f ms)" % [def.id, worst])
	check(peak_bodies <= Settings.quality_preset().debris_cap, "%s: rigid bodies within the cap (%d)" % [def.id, peak_bodies])


func _blast(at: Vector3, damage: float) -> void:
	Combat.explode(arena.get_world_3d().direct_space_state, at, 10.0, DamageInfo.make(damage, DamageInfo.Type.EXPLOSIVE, at, Vector3.DOWN, null), 0)


func _sample() -> void:
	var now: int = Time.get_ticks_usec()
	for k: StringName in PerfProbe.frame:
		_probe_peak[k] = maxi(int(_probe_peak.get(k, 0)), int(PerfProbe.frame[k]))
	PerfProbe.frame.clear()
	if _last > 0:
		frame_ms.append(float(now - _last - _own_usec) / 1000.0)
	_last = now
	if Engine.get_physics_frames() % 10 == 0:
		peak_bodies = maxi(peak_bodies, DebugOverlay.awake_rigid_bodies())
	_own_usec = Time.get_ticks_usec() - now  # the body search is ours, not the game's
