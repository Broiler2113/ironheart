class_name GradingPreset
extends Resource
## Global colour-grading, tonemap, fog, and sun lighting preset per time-of-day
## and weather state (Asset Spec Sections 3, 6, 13 A1: data/art/grading/*.tres).
## See docs/TUNING.md.

@export var id: StringName = &"overcast"
@export var display_name: String = "Overcast Industrial"

@export_group("Tonemap & Grading")
@export var tonemap_exposure: float = 1.0
@export var tonemap_white: float = 6.0
@export var brightness: float = 1.0
@export var contrast: float = 1.08
@export var saturation: float = 0.88
@export var color_correction: Texture2D = null

@export_group("Atmosphere & Fog")
@export var fog_enabled: bool = true
@export var fog_color: Color = Color(0.46, 0.49, 0.52)
@export var fog_density: float = 0.0014
@export var fog_sky_affect: float = 0.35
@export var ambient_energy: float = 0.65
@export var sky_energy: float = 0.95

@export_group("Sun / Key Light")
@export var sun_color: Color = Color(0.86, 0.90, 0.96)
@export var sun_energy: float = 1.1
@export var sun_pitch_deg: float = -34.0
@export var sun_yaw_deg: float = -42.0


func apply_to(env: Environment, sun: DirectionalLight3D = null) -> void:
	if env != null:
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = tonemap_exposure
		env.tonemap_white = tonemap_white
		env.adjustment_enabled = true
		env.adjustment_brightness = brightness
		env.adjustment_contrast = contrast
		env.adjustment_saturation = saturation
		env.adjustment_color_correction = color_correction
		env.fog_enabled = fog_enabled
		env.fog_light_color = fog_color
		env.fog_density = fog_density
		env.fog_sky_affect = fog_sky_affect
		env.ambient_light_energy = ambient_energy
		env.background_energy_multiplier = sky_energy
	if sun != null:
		sun.light_color = sun_color
		sun.light_energy = sun_energy
		sun.rotation_degrees = Vector3(sun_pitch_deg, sun_yaw_deg, 0.0)


## Applies only tonemap and colour-grading adjustments (LUT, exposure, contrast,
## saturation), preserving WeatherView's dynamically blended fog and sun energy.
func apply_grading_only(env: Environment) -> void:
	if env == null:
		return
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = tonemap_exposure
	env.tonemap_white = tonemap_white
	env.adjustment_enabled = true
	env.adjustment_brightness = brightness
	env.adjustment_contrast = contrast
	env.adjustment_saturation = saturation
	env.adjustment_color_correction = color_correction


static func load_preset(preset_id: StringName) -> GradingPreset:
	var p: String = "res://data/art/grading/%s.tres" % String(preset_id)
	return load(p) as GradingPreset if ResourceLoader.exists(p) else null
