class_name MotionBlur
extends CompositorEffect
## The blur of a film camera (user request): dashes, fast turns and a kaiju's
## swings smear the world (`shaders/motion_blur.glsl`), never the cabin. The
## shutter is open for `SHUTTER` seconds at any frame rate. On the pilot's
## camera only (CameraRig); `Settings.motion_blur` switches it off.
## ponytail: not with MSAA (Ultra), whose picture is not resolved yet at this
## point; blur after the glass there if Ultra should have it.

const SHUTTER: float = 1.0 / 50.0  ## s
const MOST: float = 0.07  ## the longest streak, as a share of the picture's height
const JUMP: float = 20.0  ## m a frame: a cut or a shifted origin, not a movement

var step: float = 1.0 / 60.0  ## s, the last frame's
var _rd: RenderingDevice = RenderingServer.get_rendering_device()
var _shader: RID
var _pipeline: RID
var _sampler: RID
var _frame: int = 0
var _cam := Transform3D(Basis(), Vector3.INF)
var _view := Projection()


func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	needs_motion_vectors = true
	if _rd:
		RenderingServer.call_on_render_thread(_build)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _shader.is_valid():
		_rd.free_rid(_sampler)
		_rd.free_rid(_shader)  # takes the pipeline with it


func _build() -> void:
	_shader = _rd.shader_create_from_spirv((load("res://shaders/motion_blur.glsl") as RDShaderFile).get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	var smooth := RDSamplerState.new()
	smooth.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	smooth.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _rd.sampler_create(smooth)


func _render_callback(_type: int, data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var cam: Transform3D = data.get_render_scene_data().get_cam_transform()
	var view: Projection = data.get_render_scene_data().get_cam_projection()
	var before: Projection = _view * Projection(_cam.affine_inverse() * cam) * view.inverse()
	var jumped: bool = _cam.origin.distance_to(cam.origin) > JUMP
	_cam = cam
	_view = view
	_frame = (_frame + 1) % 64
	if jumped or not _pipeline.is_valid() or buffers.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED:
		return
	var size: Vector2i = buffers.get_internal_size()
	var colour: RID = buffers.get_color_layer(0)
	var other: RID = buffers.create_texture(&"motion_blur", &"smeared", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
		RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var list: int = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	for back: int in 2:
		var push := PackedFloat32Array()
		for k: int in 4:
			push.append_array([before[k].x, before[k].y, before[k].z, before[k].w])
		push.append_array([size.x, size.y, SHUTTER / maxf(step, 0.004), MOST, 0.5, float(_frame), float(back), 0.0])
		var bytes: PackedByteArray = push.to_byte_array()
		var uniforms: Array[RDUniform] = []
		for tex: RID in [other if back else colour, buffers.get_depth_layer(0), buffers.get_velocity_layer(0), colour if back else other]:
			var u := RDUniform.new()
			u.binding = uniforms.size()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE if u.binding < 3 else RenderingDevice.UNIFORM_TYPE_IMAGE
			if u.binding < 3:
				u.add_id(_sampler)
			u.add_id(tex)
			uniforms.append(u)
		_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shader, 0, uniforms), 0)
		_rd.compute_list_set_push_constant(list, bytes, bytes.size())
		_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
		_rd.compute_list_add_barrier(list)
	_rd.compute_list_end()


# --- instances and where they were a frame ago ----------------------------------------
# The engine takes that from the same row of the MultiMesh a frame ago. For a new row
# that is nowhere: a wall just broken off came flying from the building's foot.

## Fills `mm` from float `from` on, for rows that never move or whose shader moves
## them by the clock (`stir` their node meanwhile): past the engine's memory of them.
static func fill(mm: MultiMesh, data: PackedFloat32Array, from: int = 0) -> void:
	var rd: RenderingDevice = RenderingServer.get_rendering_device()
	if rd == null:
		mm.buffer = data
		return
	var bytes: PackedByteArray = (data.slice(from) if from > 0 else data).to_byte_array()
	if not bytes.is_empty():
		rd.buffer_update(RenderingServer.multimesh_get_buffer_rd_rid(mm.get_rid()), from * 4, bytes.size(), bytes)


## Fills a new `mm` whose rows are changed one by one later: they have always been there.
static func lay(mm: MultiMesh, data: PackedFloat32Array) -> void:
	mm.set_instance_transform(0, Transform3D())  # keeps the data on the CPU, or the first change reads them back from the GPU
	mm.buffer = data
	if RenderingServer.get_rendering_device():
		fill(mm, data)  # the other half: a frame ago


## Only what moves is drawn with a velocity of its own: once a frame, a hair to and fro.
static func stir(node: Node3D) -> void:
	node.position.x = 0.0005 * float(Engine.get_process_frames() & 1)
