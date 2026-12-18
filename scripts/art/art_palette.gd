class_name ArtPalette
extends Resource
## Art Direction Bible palette lock (Asset Spec Section 3, data/art/palette.tres).
## Encodes "used future" retro-industrial mech paints, gritty desaturated world
## tones, biome accents, monochrome phosphor UI colours, and strict emissive
## discipline. See docs/TUNING.md.

const PATH: String = "res://data/art/palette.tres"

@export_group("Mech Paint")
@export var mech_olive_drab: Color = Color(0.29, 0.33, 0.24)
@export var mech_rust_orange: Color = Color(0.62, 0.28, 0.14)
@export var mech_dull_yellow: Color = Color(0.68, 0.56, 0.20)
@export var mech_off_white: Color = Color(0.74, 0.72, 0.66)
@export var mech_stencil_dark: Color = Color(0.08, 0.08, 0.09)
@export var mech_stencil_light: Color = Color(0.84, 0.82, 0.76)

@export_group("World & Biomes")
@export var world_concrete: Color = Color(0.46, 0.45, 0.43)
@export var world_brick: Color = Color(0.42, 0.24, 0.19)
@export var world_muted_green: Color = Color(0.24, 0.30, 0.22)
@export var world_asphalt: Color = Color(0.18, 0.18, 0.19)
@export var biome_snow: Color = Color(0.82, 0.84, 0.87)
@export var biome_ash: Color = Color(0.32, 0.31, 0.30)
@export var biome_ochre: Color = Color(0.62, 0.48, 0.28)
@export var biome_volcanic_red: Color = Color(0.55, 0.14, 0.09)

@export_group("Phosphor UI")
@export var ui_amber: Color = Color(1.0, 0.69, 0.0)
@export var ui_green: Color = Color(0.42, 0.94, 0.58)
@export var ui_danger_red: Color = Color(0.96, 0.20, 0.16)
@export var ui_support_cyan: Color = Color(0.26, 0.86, 0.96)
@export var ui_near_black: Color = Color(0.04, 0.045, 0.05)

@export_group("Emissive & Weathering")
@export var emissive_warning: Color = Color(1.0, 0.54, 0.08)
@export var emissive_heat_glow: Color = Color(1.0, 0.34, 0.06)
@export var emissive_weakpoint: Color = Color(1.0, 0.26, 0.12)
@export var grime_tint: Color = Color(0.10, 0.095, 0.085)
@export var rust_tint: Color = Color(0.38, 0.16, 0.07)

static var _cache: ArtPalette = null


static func get_palette() -> ArtPalette:
	if _cache == null:
		_cache = load(PATH) as ArtPalette
		if _cache == null:
			_cache = ArtPalette.new()
	return _cache
