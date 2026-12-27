class_name GovernorConfig
extends Resource
## PerfGovernor tuning (data/perf/governor.tres), spec v2.3 2.4.

@export_group("Hysteresis")
@export var smoothing: float = 0.0  ## weight of a new frame in the smoothed frame time
@export var over_ratio: float = 0.0  ## smoothed frame above target x this: step down
@export var under_ratio: float = 0.0  ## below target x this: step back up
@export var degrade_hold: float = 0.0  ## s over before a step down
@export var restore_hold: float = 0.0  ## s under before a step up
@export var cooldown: float = 0.0  ## s after any step
@export var steps: int = 0  ## steps from a knob's best value to its worst

@export_group("Knob floors")
@export var render_scale_min: float = 0.0
@export var blood_flow_min: float = 0.0  ## rivulets followed, and how often (BloodFlow.detail)
@export var particles_min: float = 0.0  ## particle spawn multiplier
@export var effect_lod_min: float = 0.0  ## share of the EffectBudget's LOD distances effects keep
@export var shadow_min: float = 0.0  ## share of the tier's shadow distance
@export var mirror_min: float = 0.0  ## share of the tier's mirror resolution (MirrorView)
@export var ambient_min: float = 0.0  ## ambient life density (birds, traffic; S6)
