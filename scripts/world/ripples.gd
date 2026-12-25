class_name Ripples
extends RefCounted
## Waves on the water: whatever wades, falls or bursts in it stirs it, and a
## compute shader (shaders/ripples.glsl) runs the waves of a square of the map
## on the GPU, long ones and short ones, a step per physics tick. The water's
## shaders read their slopes, how they gather the light and how white the
## water is (ripples.gdshaderinc). Water left alone costs nothing.

const SIZE: int = 512  ## cells a side; also in both shaders
const CELL: float = 0.5  ## m
const MOST: int = 32  ## stirs a step
const CALM: float = 12.0  ## s from the last stir until it lies still again
## The square moves once the nearest stir is this far (m) off its middle.
const SLACK: float = 48.0
## What comes down (`drop`) lets the water swing: how hard (m/s2), for size 1
## (a mech's foot) how wide (m), how often a second and how long (s).
const FORCE: float = 30.0
const WIDE: float = 4.2
const SWING: float = 1.1
const LAST: float = 0.6

var awake: float = 0.0  ## s until it lies still
var middle := Vector2.ZERO  ## of the square (m)
var drops: Array[Vector4] = []  ## what came down: x, z, size, s ago
var stirs := PackedFloat32Array()  ## this tick's: x, z, radius, lift, push x and z, white, 0

var _rd: RenderingDevice = null  ## null without a renderer: only the lists run
var _shader := RID()
var _pipeline := RID()
var _buffer := RID()
var _cells: Array[RID] = []  ## the waves now and a step on, and what the shaders are shown
var _sets: Array[RID] = []
var _shown: Texture2DRD = null
var _turn: int = 0
var _was := Vector2i.ZERO


func _init() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd:
		_shown = Texture2DRD.new()
		RenderingServer.call_on_render_thread(_make)
		RenderingServer.global_shader_parameter_set(&"ripple_map", _shown.get_rid())


## Before the last use of it: gives back what the GPU holds.
func close() -> void:
	RenderingServer.global_shader_parameter_set(&"ripple_area", Vector4.ZERO)
	if _rd:
		RenderingServer.global_shader_parameter_set(&"ripple_map", RID())
		RenderingServer.call_on_render_thread(_free)
		_rd = null


## Pushes the water at `at`, `radius` m round, this tick: `lift` (m/s2) up or
## down, `push` along the ground; `white`: how much it foams (0 to 1).
func stir(at: Vector2, radius: float, lift: float, push := Vector2.ZERO, white: float = 0.0) -> void:
	if stirs.size() < MOST * 8:
		stirs.append_array([at.x, at.y, radius, lift, push.x, push.y, white, 0.0])


## Something came down there: rings run out from it.
func drop(at: Vector2, size: float) -> void:
	if drops.size() >= MOST:
		drops.pop_front()
	drops.append(Vector4(at.x, at.y, size, 0.0))


## One tick, seen from `eye`.
func step(delta: float, eye: Vector2) -> void:
	var left: Array[Vector4] = []
	for d: Vector4 in drops:
		var long: float = LAST * sqrt(d.z)
		var u: float = d.w / long
		if u < 4.0:
			stir(Vector2(d.x, d.y), WIDE * pow(d.z, 0.7) * (1.0 + 0.25 * minf(u, 2.0)),
				-FORCE * exp(-u) * cos(TAU * SWING / sqrt(d.z) * d.w), Vector2.ZERO, exp(-2.0 * u))
			left.append(d + Vector4(0.0, 0.0, 0.0, delta))
	drops = left
	var slept: bool = awake <= 0.0
	awake = CALM if not stirs.is_empty() else awake - delta
	if awake <= 0.0:
		if not slept:
			RenderingServer.global_shader_parameter_set(&"ripple_area", Vector4.ZERO)
		return
	_follow(eye)
	if _rd:
		var from := Vector2i((middle / CELL).round()) - Vector2i.ONE * (SIZE >> 1)
		@warning_ignore("integer_division")
		var push: PackedByteArray = PackedInt32Array([from.x, from.y, _was.x, _was.y, stirs.size() / 8]).to_byte_array()
		push.append_array(PackedFloat32Array([delta, 0.0, 0.0]).to_byte_array())
		_was = from
		RenderingServer.call_on_render_thread(_run.bind(push, stirs.to_byte_array()))
	stirs.clear()


## Keeps the square on the stir nearest to `eye`; what stays inside waves on.
func _follow(eye: Vector2) -> void:
	var best := Vector2.INF
	for i: int in range(0, stirs.size(), 8):
		var p := Vector2(stirs[i], stirs[i + 1])
		if p.distance_squared_to(eye) < best.distance_squared_to(eye):
			best = p
	if best.is_finite():
		var off: Vector2 = (best - middle).abs()
		if maxf(off.x, off.y) > SLACK:
			middle = (best / CELL).round() * CELL
	var wide: float = float(SIZE) * CELL
	RenderingServer.global_shader_parameter_set(&"ripple_area", Vector4(middle.x, middle.y, wide * 0.5, wide))


# --- on the render thread ---------------------------------------------------------

func _make() -> void:
	_shader = _rd.shader_create_from_spirv((load("res://shaders/ripples.glsl") as RDShaderFile).get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	_buffer = _rd.storage_buffer_create(MOST * 32)
	for i: int in 3:
		var f := RDTextureFormat.new()
		f.width = SIZE
		f.height = SIZE
		f.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT if i < 2 else RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
		_cells.append(_rd.texture_create(f, RDTextureView.new()))
		_rd.texture_clear(_cells[i], Color(0.0, 0.0, 0.0, 0.0), 0, 1, 0, 1)
	for i: int in 2:
		var uniforms: Array[RDUniform] = []
		for b: int in 4:
			var u := RDUniform.new()
			u.binding = b
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER if b == 3 else RenderingDevice.UNIFORM_TYPE_IMAGE
			u.add_id([_cells[i], _cells[1 - i], _cells[2], _buffer][b] as RID)
			uniforms.append(u)
		_sets.append(_rd.uniform_set_create(uniforms, _shader, 0))
	_shown.texture_rd_rid = _cells[2]


func _run(push: PackedByteArray, data: PackedByteArray) -> void:
	if _sets.is_empty():
		return
	if not data.is_empty():
		_rd.buffer_update(_buffer, 0, data.size(), data)
	var list: int = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _sets[_turn], 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, SIZE >> 3, SIZE >> 3, 1)
	_rd.compute_list_end()
	_turn = 1 - _turn


func _free() -> void:
	var rd: RenderingDevice = RenderingServer.get_rendering_device()
	_shown.texture_rd_rid = RID()
	for rid: RID in _cells + [_buffer, _shader] as Array[RID]:  # the sets and the pipeline go with them
		rd.free_rid(rid)
	_sets.clear()
