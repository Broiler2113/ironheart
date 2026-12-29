extends Node
## Player settings: quality tier, gore, display, audio, sensitivity,
## accessibility scales and key remaps. Persisted to user://settings.cfg.

signal changed

enum Quality { LOW, MEDIUM, HIGH, ULTRA }
enum Gore { OFF, REDUCED, FULL }
enum HudDensity { MINIMAL, STANDARD, FULL_ANALYSIS, ADAPTIVE }
enum ColorblindPalette { DEFAULT, DEUTERANOPIA, PROTANOPIA, TRITANOPIA }
enum Chatter { LOW, NORMAL, HIGH }
enum S7FeedMode { VITALS, REAR_CAM, DRONE_CAM }

const PATH: String = "user://settings.cfg"
const QUALITY_PATHS: Array[String] = [
	"res://data/settings/quality_low.tres",
	"res://data/settings/quality_medium.tres",
	"res://data/settings/quality_high.tres",
	"res://data/settings/quality_ultra.tres",
]
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160),
]
const VOLUME_BUSES: Array[String] = ["Master", "Music", "SFX", "Voice"]

## Medium is the spec's 60 FPS target on a mid-range GPU (v2 section 12).
var quality: int = Quality.MEDIUM
var gore: int = Gore.FULL
var difficulty: int = 1
var fullscreen: bool = false
var resolution: Vector2i = Vector2i(1600, 900)
var mouse_sensitivity: float = 1.0
var stick_sensitivity: float = 1.0
## Aim assist level per device, 0 Off .. 3 High (spec v2.2 2.3: Low for the
## mouse, Medium for the gamepad); `using_pad` (not saved) picks one.
var aim_assist_mouse: int = 1
var aim_assist_pad: int = 2
var using_pad: bool = false
var invert_y: bool = false
## Spec v2 7.3: no panel mode; every panel action through its hotkey.
var hotkeys_only: bool = false
## The wipers, washer and heating mind themselves, slower than a pilot would.
var glass_assist: bool = false
## Horizontal field of view (degrees) on a 16:9 screen; wider screens see
## more at the sides (see vertical_fov).
var fov: float = 100.0
## A slight pixel filter over the 3D view (user art direction after P5c).
var pixelate: bool = false
## The world smears in dashes, turns and swings (MotionBlur), the cabin never.
var motion_blur: bool = true
var head_bob: float = 1.0
var camera_shake: float = 1.0
var flash_intensity: float = 1.0
var flicker: float = 1.0
var haptics: float = 1.0
var concussion_audio: float = 1.0
var reduced_effects: bool = false
## Spec v2.1 1.9: diegetic HUD density (default Full Analysis) and readability.
var hud_density: int = HudDensity.ADAPTIVE
## Adaptive density (spec v2.6 4): how fast it follows the fight (0 slow, 1 normal,
## 2 fast), and the widgets (HudWidgetDef ids) that stay whatever happens.
var hud_adapt_speed: int = 1
var hud_pins: Array[StringName] = []
var hud_brightness: float = 1.0
var hud_scale: float = 1.0
var hud_contrast: float = 1.0
var hud_outline: float = 1.0
var colorblind_palette: int = ColorblindPalette.DEFAULT
var mirror_subtitles_on_glass: bool = false
## The radio (spec v2.6 3.5): voices (off: subtitles only), how much is said
## beyond what matters, and the size of the subtitles.
var comms_voice: bool = true
var chatter: int = Chatter.NORMAL
var subtitle_scale: float = 1.0
var hud_stabilisation: float = 0.25
var reduced_flicker: bool = false
var s7_feed_mode: int = S7FeedMode.VITALS
var weather: bool = true
## Spec v2.3 2.4: the performance governor and its frame-rate target.
var governor: bool = true
var target_fps: int = 60
const TARGET_FPS: Array[int] = [30, 45, 60]
var volumes: Dictionary = {"Master": 0.9, "Music": 0.7, "SFX": 1.0, "Voice": 1.0}
## action name -> Array of InputEvent, only for remapped actions.
var input_overrides: Dictionary = {}

var _quality_cache: Array[QualityPreset] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for p: String in QUALITY_PATHS:
		_quality_cache.append(load(p) as QualityPreset)
	load_settings()
	# `-- --quality=low|medium|high|ultra` overrides the saved tier for one
	# run (performance captures); it is not saved.
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--quality=") and Quality.has(arg.get_slice("=", 1).to_upper()):
			quality = Quality[arg.get_slice("=", 1).to_upper()]
	apply()


func quality_preset(tier: int = -1) -> QualityPreset:
	return _quality_cache[clampi(quality if tier < 0 else tier, 0, _quality_cache.size() - 1)]


func gore_enabled() -> bool:
	return gore != Gore.OFF


func apply() -> void:
	GameState.set_difficulty(difficulty)
	_apply_input()
	if DisplayServer.get_name() != "headless":
		if fullscreen:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_size(resolution)
	for bus: String in VOLUME_BUSES:
		var idx: int = AudioServer.get_bus_index(bus)
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(float(volumes.get(bus, 1.0)), 0.0001)))
	changed.emit()


func set_action_events(action: StringName, events: Array[InputEvent]) -> void:
	input_overrides[String(action)] = events
	_apply_input()


func reset_input() -> void:
	input_overrides.clear()
	InputMap.load_from_project_settings()


func _apply_input() -> void:
	InputMap.load_from_project_settings()
	for action: String in input_overrides:
		if not InputMap.has_action(action):
			continue
		InputMap.action_erase_events(action)
		for ev: Variant in input_overrides[action]:
			if ev is InputEvent:
				InputMap.action_add_event(action, ev as InputEvent)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "tier", quality)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "resolution", resolution)
	cfg.set_value("video", "fov_h", fov)
	cfg.set_value("video", "pixel_filter", pixelate)
	cfg.set_value("video", "motion_blur", motion_blur)
	cfg.set_value("video", "governor", governor)
	cfg.set_value("video", "target_fps", target_fps)
	cfg.set_value("video", "weather", weather)
	cfg.set_value("game", "gore", gore)
	cfg.set_value("game", "difficulty", difficulty)
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("controls", "stick_sensitivity", stick_sensitivity)
	cfg.set_value("controls", "aim_assist_mouse", aim_assist_mouse)
	cfg.set_value("controls", "aim_assist_pad", aim_assist_pad)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("controls", "hotkeys_only", hotkeys_only)
	cfg.set_value("controls", "glass_assist", glass_assist)
	cfg.set_value("accessibility", "head_bob", head_bob)
	cfg.set_value("accessibility", "camera_shake", camera_shake)
	cfg.set_value("accessibility", "flash_intensity", flash_intensity)
	cfg.set_value("accessibility", "flicker", flicker)
	cfg.set_value("accessibility", "haptics", haptics)
	cfg.set_value("accessibility", "concussion_audio", concussion_audio)
	cfg.set_value("accessibility", "reduced_effects", reduced_effects)
	cfg.set_value("hud", "density_mode", hud_density)
	cfg.set_value("hud", "adapt_speed", hud_adapt_speed)
	cfg.set_value("hud", "pins", hud_pins)
	cfg.set_value("hud", "brightness", hud_brightness)
	cfg.set_value("hud", "scale", hud_scale)
	cfg.set_value("hud", "contrast", hud_contrast)
	cfg.set_value("hud", "outline", hud_outline)
	cfg.set_value("hud", "colorblind_palette", colorblind_palette)
	cfg.set_value("hud", "mirror_subtitles_on_glass", mirror_subtitles_on_glass)
	cfg.set_value("hud", "stabilisation", hud_stabilisation)
	cfg.set_value("hud", "reduced_flicker", reduced_flicker)
	cfg.set_value("hud", "s7_feed_mode", s7_feed_mode)
	cfg.set_value("audio", "volumes", volumes)
	cfg.set_value("audio", "comms_voice", comms_voice)
	cfg.set_value("audio", "chatter", chatter)
	cfg.set_value("hud", "subtitle_scale", subtitle_scale)
	cfg.set_value("input", "overrides", input_overrides)
	cfg.save(PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	quality = int(cfg.get_value("video", "tier", quality))  # "quality" held the old, costlier tiers
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	resolution = cfg.get_value("video", "resolution", resolution) as Vector2i
	fov = float(cfg.get_value("video", "fov_h", fov))  # v1 saved a vertical "fov"
	motion_blur = bool(cfg.get_value("video", "motion_blur", motion_blur))
	pixelate = bool(cfg.get_value("video", "pixel_filter", pixelate))  # once "pixelate", on by default
	governor = bool(cfg.get_value("video", "governor", governor))
	target_fps = int(cfg.get_value("video", "target_fps", target_fps))
	if not TARGET_FPS.has(target_fps):
		target_fps = 60
	weather = bool(cfg.get_value("video", "weather", weather))
	gore = int(cfg.get_value("game", "gore", gore))
	difficulty = int(cfg.get_value("game", "difficulty", difficulty))
	mouse_sensitivity = float(cfg.get_value("controls", "mouse_sensitivity", mouse_sensitivity))
	stick_sensitivity = float(cfg.get_value("controls", "stick_sensitivity", stick_sensitivity))
	aim_assist_mouse = clampi(int(cfg.get_value("controls", "aim_assist_mouse", aim_assist_mouse)), 0, 3)
	aim_assist_pad = clampi(int(cfg.get_value("controls", "aim_assist_pad", aim_assist_pad)), 0, 3)
	invert_y = bool(cfg.get_value("controls", "invert_y", invert_y))
	hotkeys_only = bool(cfg.get_value("controls", "hotkeys_only", hotkeys_only))
	glass_assist = bool(cfg.get_value("controls", "glass_assist", glass_assist))
	head_bob = float(cfg.get_value("accessibility", "head_bob", head_bob))
	camera_shake = float(cfg.get_value("accessibility", "camera_shake", camera_shake))
	flash_intensity = float(cfg.get_value("accessibility", "flash_intensity", flash_intensity))
	flicker = float(cfg.get_value("accessibility", "flicker", flicker))
	haptics = float(cfg.get_value("accessibility", "haptics", haptics))
	concussion_audio = float(cfg.get_value("accessibility", "concussion_audio", concussion_audio))
	reduced_effects = bool(cfg.get_value("accessibility", "reduced_effects", reduced_effects))
	hud_density = clampi(int(cfg.get_value("hud", "density_mode", hud_density)), 0, 3)  # "density" is from before the adaptive one
	hud_adapt_speed = clampi(int(cfg.get_value("hud", "adapt_speed", hud_adapt_speed)), 0, 2)
	hud_pins.assign(cfg.get_value("hud", "pins", hud_pins) as Array)
	hud_brightness = float(cfg.get_value("hud", "brightness", hud_brightness))
	hud_scale = float(cfg.get_value("hud", "scale", hud_scale))
	hud_contrast = float(cfg.get_value("hud", "contrast", hud_contrast))
	hud_outline = float(cfg.get_value("hud", "outline", hud_outline))
	colorblind_palette = int(cfg.get_value("hud", "colorblind_palette", colorblind_palette))
	mirror_subtitles_on_glass = bool(cfg.get_value("hud", "mirror_subtitles_on_glass", mirror_subtitles_on_glass))
	hud_stabilisation = float(cfg.get_value("hud", "stabilisation", hud_stabilisation))
	reduced_flicker = bool(cfg.get_value("hud", "reduced_flicker", reduced_flicker))
	s7_feed_mode = int(cfg.get_value("hud", "s7_feed_mode", s7_feed_mode))
	comms_voice = bool(cfg.get_value("audio", "comms_voice", comms_voice))
	chatter = clampi(int(cfg.get_value("audio", "chatter", chatter)), 0, 2)
	subtitle_scale = float(cfg.get_value("hud", "subtitle_scale", subtitle_scale))
	var vols: Variant = cfg.get_value("audio", "volumes", volumes)
	if vols is Dictionary:
		volumes.merge(vols as Dictionary, true)
	var overrides: Variant = cfg.get_value("input", "overrides", {})
	if overrides is Dictionary:
		input_overrides = overrides as Dictionary


## Active retro-phosphor HUD palette (spec v2.1 1.7, 1.9 + Asset Spec 3):
## amber primary, green secondary, red danger, orange alert, cyan friendly,
## with colour-blind-safe alternates.
func hud_colors() -> Dictionary:
	match colorblind_palette:
		ColorblindPalette.DEUTERANOPIA:
			return {
				"primary": Color(1.0, 0.72, 0.12),
				"secondary": Color(0.42, 0.78, 1.0),
				"alert": Color(1.0, 0.56, 0.08),
				"danger": Color(0.95, 0.25, 0.65),
				"friendly": Color(0.32, 0.9, 1.0),
				"bg": Color(0.025, 0.022, 0.018),
			}
		ColorblindPalette.PROTANOPIA:
			return {
				"primary": Color(1.0, 0.82, 0.2),
				"secondary": Color(0.35, 0.85, 0.95),
				"alert": Color(0.95, 0.65, 0.15),
				"danger": Color(0.95, 0.2, 0.85),
				"friendly": Color(0.25, 0.78, 1.0),
				"bg": Color(0.025, 0.024, 0.02),
			}
		ColorblindPalette.TRITANOPIA:
			return {
				"primary": Color(1.0, 0.58, 0.32),
				"secondary": Color(0.42, 0.95, 0.62),
				"alert": Color(1.0, 0.42, 0.18),
				"danger": Color(1.0, 0.16, 0.22),
				"friendly": Color(0.55, 0.95, 0.9),
				"bg": Color(0.028, 0.022, 0.02),
			}
		_:
			return {
				"primary": Color(1.0, 0.69, 0.08),      # phosphor amber (#FFB000-like)
				"secondary": Color(0.45, 0.96, 0.62),   # phosphor green
				"alert": Color(1.0, 0.48, 0.08),        # alert orange
				"danger": Color(1.0, 0.2, 0.16),        # danger red
				"friendly": Color(0.3, 0.88, 1.0),      # support/friendly cyan
				"bg": Color(0.025, 0.022, 0.015),
			}


## Camera3D.fov (vertical, the camera keeps its height) for a horizontal
## field of view as the setting gives it, measured on a 16:9 screen.
func vertical_fov(horizontal_deg: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(horizontal_deg) * 0.5) * 9.0 / 16.0))
