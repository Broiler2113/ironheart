extends GutTest
## Spec v2.3 2.4: the performance governor steps the glass's optics first, then
## render scale, running blood, particles, effect LOD, shadows, the mirror, ambient life, what lies on the glass; restores in reverse; ignores frames inside its dead band and short spikes; and
## settles without oscillating on a load that reacts to it. Also
## WorkScheduler's per-frame budgets (2.6 rule 3).

const DT: float = 1.0 / 60.0
const TARGET: float = 1000.0 / 60.0

var _medium: QualityPreset


func before_each() -> void:
	_medium = load("res://data/settings/quality_medium.tres") as QualityPreset


func _run(g: PerfGovernor, frame_ms: float, seconds: float) -> int:
	var moves: int = 0
	for i: int in int(seconds / DT):
		if g.step(frame_ms, DT, TARGET):
			moves += 1
	return moves


func test_slow_frames_step_the_knobs_in_order() -> void:
	var g := PerfGovernor.new(null, _medium)
	assert_almost_eq(g.value(PerfGovernor.Knob.RENDER_SCALE), 0.75, 0.001, "starts at the tier's render scale")
	var order: Array[int] = []
	for i: int in int(200.0 / DT):
		var before: PackedInt32Array = g.level.duplicate()
		if g.step(TARGET * 1.5, DT, TARGET):
			for k: int in PerfGovernor.Knob.size():
				if g.level[k] != before[k] and (order.is_empty() or order[-1] != k):
					order.append(k)
	assert_eq(order, [PerfGovernor.Knob.REFRACTION, PerfGovernor.Knob.GLARE, PerfGovernor.Knob.RENDER_SCALE, PerfGovernor.Knob.BLOOD_FLOW, PerfGovernor.Knob.PARTICLES, PerfGovernor.Knob.EFFECT_LOD,
		PerfGovernor.Knob.SHADOWS, PerfGovernor.Knob.MIRROR, PerfGovernor.Knob.AMBIENT, PerfGovernor.Knob.WEAR] as Array[int])
	assert_eq(g.config.order.size(), PerfGovernor.Knob.size(), "every knob has its turn")
	assert_almost_eq(g.value(PerfGovernor.Knob.RENDER_SCALE), 0.6, 0.001, "render scale floor")
	assert_almost_eq(g.value(PerfGovernor.Knob.PARTICLES), 0.4, 0.001, "particle floor")
	assert_almost_eq(g.value(PerfGovernor.Knob.SHADOWS), 0.5, 0.001)
	assert_almost_eq(g.value(PerfGovernor.Knob.MIRROR), 0.5, 0.001, "mirror floor")


func test_a_tier_without_an_effect_has_no_knob_for_it() -> void:
	var g := PerfGovernor.new(null, load("res://data/settings/quality_low.tres") as QualityPreset)
	_run(g, TARGET * 2.0, 200.0)
	assert_eq(g.level[PerfGovernor.Knob.MIRROR], 0, "Low has no mirror to lower")
	assert_gt(g.level[PerfGovernor.Knob.AMBIENT], 0)


func test_fast_frames_restore_in_reverse_order() -> void:
	var g := PerfGovernor.new(null, _medium)
	g.level = PackedInt32Array([4, 4, 4, 0, 0, 0, 1, 4, 4, 0])
	var first: int = -1
	for i: int in int(30.0 / DT):
		var before: PackedInt32Array = g.level.duplicate()
		if g.step(TARGET * 0.5, DT, TARGET):
			for k: int in PerfGovernor.Knob.size():
				if g.level[k] != before[k] and first < 0:
					first = k
	assert_eq(first, PerfGovernor.Knob.AMBIENT, "the last knob lowered comes back first")
	_run(g, TARGET * 0.5, 120.0)
	assert_eq(Array(g.level).max(), 0, "everything back to the tier")
	assert_almost_eq(g.value(PerfGovernor.Knob.RENDER_SCALE), 0.75, 0.001, "never above the tier's render scale")


func test_dead_band_and_short_spikes_change_nothing() -> void:
	var g := PerfGovernor.new(null, _medium)
	var moves: int = 0
	for i: int in int(60.0 / DT):
		var ms: float = TARGET * (0.9 if i % 2 == 0 else 1.04)
		if g.step(ms, DT, TARGET):
			moves += 1
	assert_eq(moves, 0, "jitter inside the band moves no knob")
	for i: int in int(60.0 / DT):
		var spike: float = TARGET * 3.0 if i % 120 == 0 else TARGET * 0.95
		if g.step(spike, DT, TARGET):
			moves += 1
	assert_eq(moves, 0, "a one-frame spike each 2 s moves no knob")


func test_settles_without_oscillating_on_a_reacting_load() -> void:
	var g := PerfGovernor.new(null, _medium)
	var flips: int = 0
	var last_dir: int = 0
	var t: float = 0.0
	while t < 300.0:
		# GPU-bound model: cost falls with pixels and particles.
		var s: float = g.value(PerfGovernor.Knob.RENDER_SCALE) / 0.75
		var ms: float = 9.0 + 12.0 * s * s * (0.7 + 0.3 * g.value(PerfGovernor.Knob.PARTICLES))
		var before: int = 0
		for k: int in g.level:
			before += k
		if g.step(ms, DT, TARGET):
			var after: int = 0
			for k: int in g.level:
				after += k
			var dir: int = signi(after - before)
			if last_dir != 0 and dir != last_dir:
				flips += 1
			last_dir = dir
		t += DT
	assert_lte(flips, 1, "it converges instead of see-sawing (%d direction changes)" % flips)
	assert_lte(g.avg_ms, TARGET * g.config.over_ratio, "and holds the target")


func test_switching_tier_resets_the_knobs() -> void:
	var g := PerfGovernor.new(null, _medium)
	_run(g, TARGET * 2.0, 10.0)
	assert_gt(Array(g.level).max(), 0)
	var high: QualityPreset = load("res://data/settings/quality_high.tres") as QualityPreset
	g.set_tier(high)
	assert_eq(Array(g.level).max(), 0)
	assert_almost_eq(g.value(PerfGovernor.Knob.RENDER_SCALE), 1.0, 0.001)


## The engine cuts the fog's grid from the picture's size (`_update_volumetric_fog`);
## a step that changed it would show the sky white for a frame.
func test_no_render_scale_step_starts_the_fog_anew() -> void:
	var size := float(ProjectSettings.get_setting("rendering/environment/volumetric_fog/volume_size"))
	var g := PerfGovernor.new(null, _medium)
	for screen: Vector2 in [Vector2(1280, 720), Vector2(1280, 800), Vector2(1366, 768), Vector2(1600, 900), Vector2(1920, 1080), Vector2(1920, 1200),
			Vector2(2560, 1080), Vector2(2560, 1440), Vector2(2560, 1600), Vector2(3440, 1440), Vector2(3840, 2160), Vector2(5120, 1440)] as Array[Vector2]:
		var grids: Dictionary = {}
		for k: int in g.config.steps + 1:
			g.level[PerfGovernor.Knob.RENDER_SCALE] = k
			var px: Vector2 = (screen * g.value(PerfGovernor.Knob.RENDER_SCALE)).floor()
			var ratio: float = px.x / floorf((px.x + px.y) * 0.5)
			grids[Vector2i(int(size * ratio), int(size / ratio))] = true
		assert_eq(grids.size(), 1, "%s: %s" % [screen, grids.keys()])


func test_work_scheduler_spends_each_queue_budget_once_per_frame() -> void:
	WorkScheduler.enabled = true
	await get_tree().physics_frame
	assert_true(WorkScheduler.allow(&"colliders"), "the first job of a frame always runs")
	WorkScheduler.charge(&"colliders", int(WorkScheduler.budget_ms(&"colliders") * 1000.0) + 1)
	assert_false(WorkScheduler.allow(&"colliders"), "over budget: wait for the next frame")
	assert_true(WorkScheduler.allow(&"integrity"), "queues have their own budgets")
	await get_tree().physics_frame
	assert_true(WorkScheduler.allow(&"colliders"), "a new frame, a new budget")
	var b: int = int(WorkScheduler.budget_ms(&"integrity") * 1000.0)
	WorkScheduler.charge(&"integrity", int(b * 0.6))
	assert_false(WorkScheduler.allow(&"integrity"), "another job as long as the last would overrun")
	await get_tree().physics_frame
	WorkScheduler.charge(&"integrity", int(b * 0.1))
	assert_true(WorkScheduler.allow(&"integrity"), "a short one still fits")
	var total: float = 0.0
	var cfg: WorkSchedulerConfig = load("res://data/perf/work_scheduler.tres")
	for q: StringName in cfg.budgets_ms:
		total += WorkScheduler.budget_ms(q) if q not in [&"shell", &"wreck"] else 0.0  # blast damage (spec v2.9 7.1) and broken buildings (v2.8) have their own
	assert_almost_eq(total, (PerfBudgets.get_budgets()).simulation_ms, 0.001, "the queues share the spec's simulation budget")
