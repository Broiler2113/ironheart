class_name EffectBudgetConfig
extends Resource
## Spec v2.3 7.2 effect budget manager tuning (data/vfx/effect_budget.tres).
## The sustained and peak particle counts are PerfBudgets' (Medium) times the
## tier's particle multiplier.

@export var shares: Dictionary  ## category -> its share of the cap (they may add up past 1; the global cap holds)
@export var peak_time: float  ## seconds a burst may stay over the sustained budget
@export var low_share: float  ## low-priority effects (out of view) stop once the live count passes this share of sustained
@export var min_grant: float  ## a thinned effect below this share of its particles is refused instead
@export var lod_near: float  ## full particle count within this distance of the camera (m)
@export var lod_far: float  ## past it only high-priority effects spawn (m; divided by the governor's effect LOD)
@export var lod_min: float  ## the particle share at lod_far (attached emitters too, rechecked as the camera moves)
@export var smoke_merge: float  ## a fire this close (m) to one with a smoke column shares it
@export var flames_far: float  ## past this a fire shows only its smoke column and light (m; times the governor's effect LOD)
