class_name Fire
extends Node3D
## A burning patch (spec 9.4): flames, a smoke column, a flickering light,
## and a little damage over time to whatever stands in it (mech, monster,
## props: a burning car can go off). Started by City.start_fire, which caps
## how many burn at once.

const TICK: float = 0.5
const FADE: float = 3.0

var radius: float = 0.0
var life: float = 0.0
var dps: float = 0.0

var _age: float = 0.0
var _tick: float = 0.0
var _light: OmniLight3D = null


func _ready() -> void:
	VfxManager.attach(&"fire", self, Vector3.ZERO, Vector3.UP, life)
	VfxManager.attach(&"smoke_column", self, Vector3(0.0, 3.0, 0.0), Vector3.UP, life)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.omni_range = radius * 3.0 + 8.0
	_light.position = Vector3(0.0, 3.0, 0.0)
	add_child(_light)


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"fire.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	_age += delta
	if _age >= life:
		queue_free()
		return
	var fade: float = clampf((life - _age) / FADE, 0.0, 1.0)
	_light.light_energy = 3.0 * fade * (0.75 + 0.25 * sin(_age * 23.0) * sin(_age * 7.3 + 1.0))
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	var info := DamageInfo.make(dps * TICK, DamageInfo.Type.FIRE, global_position, Vector3.UP, self)
	Combat.explode(get_world_3d().direct_space_state, global_position + Vector3(0.0, 2.0, 0.0), radius, info,
		Layers.MECH_HITBOX | Layers.MONSTER_HITBOX | Layers.PROPS, false)
