class_name QualityPreset
extends Resource
## Rendering quality tier (data/settings/quality_*.tres). See docs/TUNING.md.

@export var display_name: String = ""
@export var sdfgi: bool
@export var ssao: bool
@export var ssr: bool
@export var mirror: float  ## what water, ice and wet streets mirror: its resolution as a share of the 3D view's (0: the sky alone; MirrorView)
@export var volumetric_fog: bool
@export var glow: bool
@export var fog: bool
@export var shadow_distance: float
@export var shadow_atlas_size: int
@export var shadow_splits: int  ## sun shadow cascades: 2 or 4
@export var fineness: int  ## 0 to 3: how finely shadow edges, ambient occlusion and light in skin are sampled
@export var dof: bool  ## far depth-of-field blur
@export var msaa: int
@export var particle_mult: float
@export var debris_cap: int
@export var decal_cap: int
@export var texture_mipmap_bias: float = 0.0  ## runtime mip bias (0=full, +0.5/+1.0 downsizes textures on Medium/Low)
@export var mesh_lod_threshold: float = 1.0  ## Viewport mesh LOD pixel threshold (higher = more aggressive LOD)
@export var tree_detail: float  ## trees nearer than this (m) are drawn whole, farther as their two far cards
@export var lamp_reach: float  ## street lamps nearer than this (m) light what is round them, farther ones are a painted pool (StreetLamps)
@export var ambient_life: float  ## share of AmbientConfig's traffic and crowds (spec v2.3 4.4)
@export var render_scale: float = 1.0  ## 3D resolution share; below 1 it is upscaled with FSR2 (spec v2.3 2.1)
