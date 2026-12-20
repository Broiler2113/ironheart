class_name AcidPool
extends Node3D
## Acid left where the monster's spit lands: a glowing, steaming puddle that
## burns the mech's legs while it stands in it and melts building cells and
## props it touches, then dries to a stain.

const TICK: float = 0.25

var radius: float = 0.0
var life: float = 0.0
var dps: float = 0.0
var building_dps: float = 0.0
var source: Node = null

var _age: float = 0.0
var _tick: float = 0.0
var _mat: StandardMaterial3D = null


func _ready() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.2
	disc.radial_segments = 24
	disc.rings = 1
	_mat = MeshUtil.mat(Color(0.35, 0.85, 0.1, 0.85), 0.15, 0.0, Color(0.3, 0.9, 0.1), 1.2)
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi: MeshInstance3D = MeshUtil.add(disc, _mat, self, Vector3(0.0, 0.12, 0.0))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	VfxManager.attach(&"steam", self, Vector3.ZERO, Vector3.UP, life)


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"acid_pool.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	_age += delta
	if _age >= life:
		VfxManager.decal(&"acid", global_position, Vector3.UP, radius * 2.0)
		queue_free()
		return
	_mat.albedo_color.a = 0.85 * (1.0 - smoothstep(life - 2.0, life, _age))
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
