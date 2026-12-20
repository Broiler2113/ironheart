class_name PerfBudgets
extends Resource
## Spec v2.3 2.2 / 2.3 budgets on Medium (the reference tier, GTX 1660 at
## 1080p). Frame-time budgets (ms) are checked by hand on the reference
## machine (docs/PERF_REPORT.md); the counts are hardware-independent and
## gated by the tests/perf scenarios. Neutral defaults: data/perf/budgets.tres.

const PATH: String = "res://data/perf/budgets.tres"

@export_group("Frame budget (ms, 60 FPS)")
@export var frame_ms: float = 0.0
@export var physics_ms: float = 0.0
@export var scripts_ms: float = 0.0
@export var simulation_ms: float = 0.0
@export var render_cpu_ms: float = 0.0
@export var gpu_opaque_ms: float = 0.0
@export var gpu_shadows_ms: float = 0.0
@export var gpu_transparent_ms: float = 0.0
@export var gpu_post_ms: float = 0.0

@export_group("Counts")
@export var draw_calls: int = 0
@export var triangles: int = 0
@export var active_bodies: int = 0
@export var debris_records: int = 0
@export var static_colliders: int = 0
@export var dynamic_colliders: int = 0
@export var particles_peak: int = 0
@export var particles_sustained: int = 0
@export var lights_shadowless: int = 0
@export var lights_shadowed: int = 0
@export var overdraw_layers: int = 0
@export var vram_mb: int = 0
@export var ram_mb: int = 0


static func get_budgets() -> PerfBudgets:
	return load(PATH) as PerfBudgets
