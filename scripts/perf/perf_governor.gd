class_name PerfGovernor
extends RefCounted
## Spec v2.3 2.4: keeps the frame on target by stepping its knobs down in the
## order its config names (v2.5 9.2: first how the glass bends light and glares,
## then the world, last what lies on the glass), and back up in reverse. A smoothed frame time,
## a dead band (under_ratio to over_ratio), hold times and a cooldown keep it
## from oscillating. Visual knobs only: it never touches persistent objects or
## gameplay. Settings.governor turns it on, Settings.target_fps sets the
## target. The volumetric fog's grid is no knob: a new one starts from nothing
## and the sky is white for a frame (its size in project.godot is one that no
## render scale step changes; test_perf_governor).

enum Knob { RENDER_SCALE, BLOOD_FLOW, PARTICLES, EFFECT_LOD, SHADOWS, MIRROR, AMBIENT, REFRACTION, GLARE, WEAR }

const PATH: String = "res://data/perf/governor.tres"

var config: GovernorConfig = null
var level := PackedInt32Array()  ## per Knob: 0 = the tier's value, steps = the floor
var avg_ms: float = 0.0

var _hi := PackedFloat32Array()
var _lo := PackedFloat32Array()
var _order := PackedInt32Array()  ## Knobs, the first to go first
var _over: float = 0.0
var _under: float = 0.0
var _cool: float = 0.0


func _init(p_config: GovernorConfig = null, tier: QualityPreset = null) -> void:
	config = p_config if p_config else load(PATH) as GovernorConfig
	level.resize(Knob.size())
	for k: String in config.order:
		_order.append(Knob[k] as int)
	set_tier(tier if tier else Settings.quality_preset())


## Knob ranges for `tier`, every knob back at the tier's value.
func set_tier(tier: QualityPreset) -> void:
	_hi = PackedFloat32Array([tier.render_scale, 1.0, 1.0, 1.0, 1.0,
		1.0 if tier.mirror > 0.0 else 0.0, 1.0, 1.0, 1.0, 1.0])
	_lo = PackedFloat32Array([config.render_scale_min, config.blood_flow_min, config.particles_min, config.effect_lod_min,
		config.shadow_min, config.mirror_min, config.ambient_min, config.refraction_min, config.glare_min, config.wear_min])
	level.fill(0)
	avg_ms = 0.0
	_over = 0.0
	_under = 0.0
	_cool = 0.0


func value(k: Knob) -> float:
	return lerpf(_hi[k], minf(_lo[k], _hi[k]), float(level[k]) / float(config.steps))


## One frame of `frame_ms` against `target_ms`; true when a knob moved.
func step(frame_ms: float, dt: float, target_ms: float) -> bool:
	avg_ms = frame_ms if avg_ms <= 0.0 else lerpf(avg_ms, frame_ms, config.smoothing)
	_cool = maxf(_cool - dt, 0.0)
	if avg_ms > target_ms * config.over_ratio:
		_over += dt
		_under = 0.0
	elif avg_ms < target_ms * config.under_ratio:
		_under += dt
		_over = 0.0
	else:
		_over = 0.0
		_under = 0.0
	if _cool > 0.0:
		return false
	if _over >= config.degrade_hold:
		for k: int in _order:
			if level[k] < config.steps and _hi[k] > _lo[k]:
				level[k] += 1
				return _moved()
	elif _under >= config.restore_hold:
		for i: int in range(_order.size() - 1, -1, -1):
			if level[_order[i]] > 0:
				level[_order[i]] -= 1
				return _moved()
	return false


func _moved() -> bool:
	_over = 0.0
	_under = 0.0
	_cool = config.cooldown
	return true


## Measures the frame (the slower of CPU and GPU), steps and applies; called
## each frame by the arena and the streamed world. Off in headless runs.
func tick(delta: float, viewport: Viewport, env_nodes: Dictionary) -> void:
	if not Settings.governor or DisplayServer.get_name() == "headless":
		return
	var rid: RID = viewport.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var cpu: float = (Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0 \
		+ RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var gpu: float = RenderingServer.viewport_get_measured_render_time_gpu(rid)
	if step(maxf(cpu, gpu), delta, 1000.0 / float(Settings.target_fps)):
		apply(viewport, env_nodes, Settings.quality_preset())


## Sets the knobs' current values on the renderer and the VFX manager.
func apply(viewport: Viewport, env_nodes: Dictionary, tier: QualityPreset) -> void:
	EnvironmentBuilder.set_render_scale(viewport, value(Knob.RENDER_SCALE))
	VfxManager.governor_flow = value(Knob.BLOOD_FLOW)
	VfxManager.governor_particles = value(Knob.PARTICLES)
	VfxManager.effect_lod = value(Knob.EFFECT_LOD)
	MirrorView.share = value(Knob.MIRROR)
	Cockpit.refraction = value(Knob.REFRACTION)
	Cockpit.wear = value(Knob.WEAR)
	PostFx.glare = value(Knob.GLARE)
	var sun: DirectionalLight3D = env_nodes.get("sun") as DirectionalLight3D
	if sun:
		sun.directional_shadow_max_distance = tier.shadow_distance * value(Knob.SHADOWS)
