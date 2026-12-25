class_name MirrorView
extends SubViewport
## The world upside down for what mirrors it (mirror.gdshaderinc): the nearest
## water or ice, or the streets when it rains. A second, smaller picture, the
## main camera's view turned over and taken from under that level, of what
## wears Layers.RENDER_MIRROR, the creatures and the mechs; it is drawn only
## while such a surface is in reach and in sight. Also tells the shaders
## where the open water is whose ripples throw the sun about (caustics.gdshaderinc).
## Built with the environment (EnvironmentBuilder.build).

const REACH: float = 320.0  ## m: water and ice farther off mirror the sky alone
const RAIN := Vector2(0.15, 0.6)  ## rain from which the streets shine, and all they can
const FADE: float = 2.0  ## how much of it comes or goes a second
const GLINT: float = 0.5  ## the share of the sun's light the ripples throw about
## What the mirror's own environment takes from the world's, each frame.
const SHARED: Array[StringName] = [&"ambient_light_energy", &"fog_enabled", &"fog_light_color", &"fog_density",
	&"fog_aerial_perspective", &"fog_sky_affect"]

static var share: float = 1.0  ## PerfGovernor's part of the tier's resolution (QualityPreset.mirror)

var shown := Vector2.ZERO  ## the level it is taken for (m) and how much of it shows
var _env: Environment = null
var _sun: DirectionalLight3D = null
var _eye := Camera3D.new()
var _light := DirectionalLight3D.new()


func _init(env: Environment = null, sun: DirectionalLight3D = null) -> void:
	name = "Mirror"
	_env = env
	_sun = sun
	process_priority = 1000  # once the main camera stands where this frame is seen from
	size = Vector2i(64, 64)
	use_hdr_2d = true
	gui_disable_input = true
	positional_shadow_atlas_size = 0
	mesh_lod_threshold = 6.0
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_eye.cull_mask = Layers.RENDER_MIRROR | Layers.RENDER_CREATURES | Layers.RENDER_OWN_HULL
	_eye.near = 0.5
	_eye.attributes = CameraAttributesPractical.new()
	var own := Environment.new()
	own.background_mode = Environment.BG_SKY
	own.sky = env.sky if env else null
	own.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_eye.environment = own
	add_child(_eye)
	# The sun's own cascades would be drawn again for this camera: a copy without shadows lights it.
	_light.layers = Layers.RENDER_MIRROR
	_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(_light)


func _ready() -> void:
	RenderingServer.global_shader_parameter_set(&"mirror", RenderingServer.viewport_get_texture(get_viewport_rid()))
	_tell(Rect2(), 0.0, Color.BLACK)


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"mirror_at", Vector2.ZERO)
	RenderingServer.global_shader_parameter_set(&"mirror", RID())


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"mirror_view.process", probe_t0)


func _probed_process(delta: float) -> void:
	var main: Viewport = get_parent().get_viewport()
	var cam: Camera3D = main.get_camera_3d()
	if cam == null:
		return
	cam.cull_mask &= ~Layers.RENDER_MIRROR
	var at: Vector2 = pick(cam)
	var part: float = Settings.quality_preset().mirror * share
	if part <= 0.0:
		at.y = 0.0
	if absf(at.x - shown.x) > 0.5 and at.y > 0.0:
		shown = Vector2(at.x, 0.0)  # another surface: this one goes at once
	shown = Vector2(at.x if at.y > 0.0 else shown.x, move_toward(shown.y, at.y, delta * FADE))
	RenderingServer.global_shader_parameter_set(&"mirror_at", shown)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if shown.y > 0.0 else SubViewport.UPDATE_DISABLED
	if shown.y <= 0.0:
		return
	var want := Vector2i((Vector2(main.get(&"size") as Vector2i) * main.scaling_3d_scale * part).max(Vector2(64.0, 64.0)))
	if size != want:
		size = want
	_eye.fov = cam.fov
	_eye.keep_aspect = cam.keep_aspect
	_eye.far = cam.far
	_eye.global_transform = turned_over(cam.global_transform, shown.x)
	for p: StringName in SHARED:
		_eye.environment.set(p, _env.get(p))
	_light.global_basis = _sun.global_basis
	_light.light_color = _sun.light_color
	_light.light_energy = _sun.light_energy


## Where a camera at `t` sees itself in a mirror lying `level` m up. A mirror
## swaps left and right; a camera cannot, so its picture comes out turned
## round and the shaders read it from right to left.
static func turned_over(t: Transform3D, level: float) -> Transform3D:
	var over := Vector3(1.0, -1.0, 1.0)
	return Transform3D(Basis(-t.basis.x * over, t.basis.y * over, t.basis.z * over), Vector3(t.origin.x, 2.0 * level - t.origin.y, t.origin.z))


## The level `cam` sees the world mirrored at and how much of that shows (0: nowhere).
func pick(cam: Camera3D) -> Vector2:
	var eye: Vector3 = cam.global_position
	var best := Vector2.ZERO
	var near: float = REACH
	var water := Rect2()
	var world: BiomeWorld = GameState.biome as BiomeWorld if is_instance_valid(GameState.biome) else null
	if world != null:
		for w: Array in world.waters():
			var level: float = w[0]
			var box: Rect2 = w[1]
			var p := Vector2(eye.x, eye.z).clamp(box.position, box.end)
			var d: float = Vector3(p.x, level, p.y).distance_to(eye)
			if eye.y > level and d - (eye.y - level) < near and _in_sight(cam, box, p, level):
				near = d - (eye.y - level)
				best = Vector2(level, smoothstep(REACH, REACH * 0.7, near))
				water = box if bool(w[2]) else Rect2()
	_tell(water, best.x, _sun.light_color.srgb_to_linear() * _sun.light_energy * GLINT if _sun else Color.BLACK)
	if best.y <= 0.0 and (world == null or world.def.id == &"city") and -cam.global_basis.z.y < sin(deg_to_rad(cam.fov * 0.5)):
		best = Vector2(0.0, smoothstep(RAIN.x, RAIN.y, WeatherManager.rain))
	return best


static func _in_sight(cam: Camera3D, box: Rect2, nearest: Vector2, level: float) -> bool:
	var points: Array[Vector2] = [nearest, box.get_center()]
	for i: int in 8:
		points.append(box.get_center() + box.size * 0.5 * [Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
			Vector2(-1, 1), Vector2(-1, 0)][i])
	return points.any(func(p: Vector2) -> bool: return cam.is_position_in_frustum(Vector3(p.x, level, p.y)))


## Tells caustics.gdshaderinc about the open water in reach ({}: none).
func _tell(box: Rect2, level: float, light: Color) -> void:
	RenderingServer.global_shader_parameter_set(&"water_area", Vector4(box.position.x, box.position.y, box.end.x, box.end.y))
	var on: float = 1.0 if box.has_area() else 0.0
	RenderingServer.global_shader_parameter_set(&"water_glint", Vector4(light.r * on, light.g * on, light.b * on, level))
