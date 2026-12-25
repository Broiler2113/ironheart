class_name AcidPool
extends Node3D
## Acid left where the monster's spit lands: a boiling, fuming puddle that
## burns the mech's legs while it stands in it and melts building cells and
## props it touches, then dries to a burn.

const BUBBLE_SHADER: Shader = preload("res://shaders/acid_bubble.gdshader")
const TICK: float = 0.25
const SPREAD_TIME: float = 0.8
const DRY_TIME: float = 2.0
const BUBBLES: int = 60

var radius: float = 0.0
var life: float = 0.0
var dps: float = 0.0
var building_dps: float = 0.0
var source: Node = null

var _age: float = 0.0
var _tick: float = 0.0
var _spill: Decal = null
var _bubbles: MultiMeshInstance3D = null


func _ready() -> void:
	_spill = VfxManager.puddle(&"acid_pool", self)
	_bubble()
	_spread(0.0)
	VfxManager.attach(&"acid_boil", self, Vector3.ZERO, Vector3.UP, life - DRY_TIME)
	VfxManager.attach(&"acid_fumes", self, Vector3.ZERO, Vector3.UP, life)


func _spread(share: float) -> void:
	var across: float = radius * 2.2 * lerpf(0.3, 1.0, sqrt(share))  # the drawings leave a margin
	_spill.size = Vector3(across, VfxManager.DECAL_DEPTH, across)
	_bubbles.scale = Vector3.ONE * across


## The bubbles that boil up all over it: places on a spill 1 m across.
func _bubble() -> void:
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = MeshUtil.from_scene(ContentRegistry.resolve_path("vfx.acid_bubble"))
	mm.instance_count = BUBBLES
	for i: int in BUBBLES:
		var at: Vector2 = Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * 0.42
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * rng.randf_range(0.006, 0.03)), Vector3(at.x, 0.0, at.y)))
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), at.x + 0.5, at.y + 0.5))
	var m := ShaderMaterial.new()
	m.shader = BUBBLE_SHADER
	m.set_shader_parameter(&"tint", _spill.modulate)
	m.set_shader_parameter(&"drawing", _spill.texture_albedo)
	_bubbles = MultiMeshInstance3D.new()
	_bubbles.multimesh = mm
	_bubbles.material_override = m
	_spill.add_child(_bubbles)


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"acid_pool.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	_age += delta
	if _age >= life:
		queue_free()
		return
	if _age - delta < SPREAD_TIME:
		_spread(minf(_age / SPREAD_TIME, 1.0))
	if _age - delta <= life - DRY_TIME and _age > life - DRY_TIME:
		VfxManager.decal(&"acid", global_position, Vector3.UP, radius * 2.0)
	_spill.modulate.a = 1.0 - smoothstep(life - DRY_TIME, life, _age)
	(_bubbles.material_override as ShaderMaterial).set_shader_parameter(&"there", _spill.modulate.a)
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	if building_dps > 0.0:
		var melt := DamageInfo.make(building_dps * TICK, DamageInfo.Type.ACID, global_position, Vector3.DOWN, source)
		melt.radius = radius
		Combat.explode(get_world_3d().direct_space_state, global_position + Vector3(0.0, 1.0, 0.0), radius, melt,
			Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.PROPS, false)
	var mech: Mech = GameState.mech as Mech
	if mech == null:
		return
	var d: Vector3 = mech.global_position - global_position
	if Vector2(d.x, d.z).length() > radius + 3.0 or absf(d.y) > 4.0:
		return
	var info := DamageInfo.make(dps * TICK, DamageInfo.Type.ACID, mech.global_position, Vector3.UP, source)
	Combat.hit(mech.body.hitboxes[&"legs"], info)
