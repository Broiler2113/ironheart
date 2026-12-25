class_name PerfGovernor
extends RefCounted
## Spec v2.3 2.4: keeps the frame on target by stepping, in this order,
## render scale, particle spawns, effect LOD, shadow distance, volumetric
## quality, the mirror's size and ambient life down, and back up in reverse. A smoothed frame
## time, a dead band (under_ratio to over_ratio), hold times and a cooldown
## keep it from oscillating. Visual knobs only: it never touches persistent
## objects or gameplay. Settings.governor turns it on, Settings.target_fps
## sets the target.

enum Knob { RENDER_SCALE, PARTICLES, EFFECT_LOD, SHADOWS, VOLUMETRIC, MIRROR, AMBIENT }

const PATH: String = "res://data/perf/governor.tres"

var config: GovernorConfig = null
var level := PackedInt32Array([0, 0, 0, 0, 0, 0, 0])  ## per Knob: 0 = the tier's value, steps = the floor
var avg_ms: float = 0.0

var _hi := PackedFloat32Array()
var _lo := PackedFloat32Array()
var _over: float = 0.0
var _under: float = 0.0
var _cool: float = 0.0


func _init(p_config: GovernorConfig = null, tier: QualityPreset = null) -> void:
	config = p_config if p_config else load(PATH) as GovernorConfig
	set_tier(tier if tier else Settings.quality_preset())


## Knob ranges for `tier`, every knob back at the tier's value.
func set_tier(tier: QualityPreset) -> void:
	_hi = PackedFloat32Array([tier.render_scale, 1.0, 1.0, 1.0, 1.0 if tier.volumetric_fog else 0.0,
		1.0 if tier.mirror > 0.0 else 0.0, 1.0])
	_lo = PackedFloat32Array([config.render_scale_min, config.particles_min, config.effect_lod_min,
		config.shadow_min, config.volumetric_min, config.mirror_min, config.ambient_min])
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
		for k: int in Knob.size():
			if level[k] < config.steps and _hi[k] > _lo[k]:
				level[k] += 1
				return _moved()
	elif _under >= config.restore_hold:
		for k: int in range(Knob.size() - 1, -1, -1):
			if level[k] > 0:
				level[k] -= 1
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
	VfxManager.governor_particles = value(Knob.PARTICLES)
	VfxManager.effect_lod = value(Knob.EFFECT_LOD)
	MirrorView.share = value(Knob.MIRROR)
	var sun: DirectionalLight3D = env_nodes.get("sun") as DirectionalLight3D
	if sun:
		sun.directional_shadow_max_distance = tier.shadow_distance * value(Knob.SHADOWS)
	var env: Environment = env_nodes.get("environment") as Environment
	if env and tier.volumetric_fog:
		var base: int = int(ProjectSettings.get_setting("rendering/environment/volumetric_fog/volume_size", 64))
		var depth: int = int(ProjectSettings.get_setting("rendering/environment/volumetric_fog/volume_depth", 64))
		RenderingServer.environment_set_volumetric_fog_volume_size(maxi(int(float(base) * value(Knob.VOLUMETRIC)), 16), depth)
