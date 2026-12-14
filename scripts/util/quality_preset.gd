class_name QualityPreset
extends Resource
## Rendering quality tier (data/settings/quality_*.tres). See docs/TUNING.md.

@export var display_name: String = ""
@export var sdfgi: bool
@export var ssao: bool
@export var ssr: bool
@export var volumetric_fog: bool
@export var glow: bool
@export var fog: bool
@export var shadow_distance: float
@export var shadow_atlas_size: int
@export var shadow_splits: int  ## sun shadow cascades: 2 or 4
@export var dof: bool  ## far depth-of-field blur
@export var msaa: int
@export var particle_mult: float
@export var max_gpu_particles: int
@export var debris_cap: int
@export var decal_cap: int
