class_name LightBudget
extends RefCounted
## Spec v2.3 7.2: pooled dynamic lights under the global budget (PerfBudgets
## lights_shadowless / lights_shadowed). Registered lights (fires, flares,
## the monster's core) are switched on by priority over distance, the
## nearest that ask for it cast shadows; effect flashes keep their own cap
## (VfxManager.max_flashes) inside the same budget, as `reserved`. Any
## Node3D works (VfxManager.hazes caps the heat haze cards the same way).

var shadowless: int = 0
var shadowed: int = 0
var on: int = 0  ## lights on after the last update
var _lights: Array = []  ## [Node3D, priority, casts shadows]


func _init(p_shadowless: int, p_shadowed: int) -> void:
	shadowless = p_shadowless
	shadowed = p_shadowed


func add(light: Node3D, priority: float = 1.0, shadow: bool = false) -> void:
	_lights.append([light, priority, shadow])


## Switches the best lights on as seen from `eye`; `reserved` are in use
## elsewhere (flashes).
func update(eye: Vector3, reserved: int) -> void:
	var scored: Array = []
	for i: int in range(_lights.size() - 1, -1, -1):
		var e: Array = _lights[i]
		if not is_instance_valid(e[0]):
			_lights.remove_at(i)
			continue
		var l: Node3D = e[0]
		scored.append([float(e[1]) / (1.0 + l.global_position.distance_to(eye) / 40.0), e])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	on = 0
	var shadows: int = 0
	for s: Array in scored:
		var l: Node3D = s[1][0]
		l.visible = on < shadowless - reserved
		on += 1 if l.visible else 0
		if l is Light3D:
			(l as Light3D).shadow_enabled = l.visible and bool(s[1][2]) and shadows < shadowed
			shadows += 1 if (l as Light3D).shadow_enabled else 0


func count() -> int:
	return _lights.size()
