class_name Fire
extends Node3D
## A burning patch (spec 9.4): flames, a smoke column, a flickering light,
## heat haze,
## and a little damage over time to whatever stands in it (mech, monster,
## props: a burning car can go off). Started by City.start_fire, which caps
## how many burn at once.

const TICK: float = 0.5
const FADE: float = 3.0

var radius: float = 0.0
var life: float = 0.0
var dps: float = 0.0
var smoke: bool = false  ## has its own smoke column (a fire near one that does shares it)

var _age: float = 0.0
var _tick: float = 0.0
var _light: OmniLight3D = null
var _flames: Array[GPUParticles3D] = []


func _ready() -> void:
	# Spec v2.3 7.3: core, tongues, embers and smoke, a heat haze and a light.
	for e: StringName in [&"fire", &"fire_tongues", &"fire_embers"]:
		var p: GPUParticles3D = VfxManager.attach(e, self, Vector3(0.0, 0.5 * _flames.size(), 0.0), Vector3.UP, life)
		if p:
			_flames.append(p)
	# Neighbouring fires' smoke merges into one column (spec v2.3 7.1 overdraw control).
	smoke = get_parent().get_children().all(func(o: Node) -> bool:
		return o == self or not (o is Fire and (o as Fire).smoke \
			and (o as Fire).position.distance_to(position) < VfxManager.budget.cfg.smoke_merge))
	if smoke:
		VfxManager.attach(&"smoke_column", self, Vector3(0.0, 3.0, 0.0), Vector3.UP, life)
	VfxManager.heat_haze(self, radius)
	_light = EffectLibrary.lamp(Color(1.0, 0.55, 0.2), radius * 4.0 + 12.0)
	if not smoke:  # one glow in the air for each column: these lights go through walls, and six of them made a wall of orange haze
		_light.light_volumetric_fog_energy = 0.0
	_light.position = Vector3(0.0, 3.0, 0.0)
	add_child(_light)
	VfxManager.lights.add(_light, 1.0, true)  # the nearest fires cast shadows, within the budget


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
	_light.light_energy = 3.5 * fade * (0.75 + 0.25 * sin(_age * 23.0) * sin(_age * 7.3 + 1.0))
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	# Spec v2.3 7.3: a far fire is its smoke column and its light's glow.
	var cam: Camera3D = get_viewport().get_camera_3d()
	var near: bool = cam == null or cam.global_position.distance_to(global_position) \
			< VfxManager.budget.cfg.flames_far * VfxManager.effect_lod
	for f: GPUParticles3D in _flames:
		f.visible = near
	var info := DamageInfo.make(dps * TICK, DamageInfo.Type.FIRE, global_position, Vector3.UP, self)
	Combat.explode(get_world_3d().direct_space_state, global_position + Vector3(0.0, 2.0, 0.0), radius, info,
		Layers.MECH_HITBOX | Layers.MONSTER_HITBOX | Layers.PROPS, false)
