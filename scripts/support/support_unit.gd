class_name SupportUnit
extends Node3D
## One support call in the world (spec v2 10.1): the aircraft, shell or
## drone that brings `def` to `target`, then its payload in `count` pulses
## (bombs along a line, shells over a zone, drone shots) or one. An
## interceptable carrier within the monster's intercept_range gets one roll
## of its intercept_chance; a hit lands intercept_time later and the unit
## is lost with whatever payload it had left.

const ALTITUDE: float = 90.0
const PLANE_SPEED: float = 140.0
const SHELL_HEIGHT: float = 400.0
const DRONE_HEIGHT: float = 30.0
const GROUND_MASK: int = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE

var def: SupportDef = null
var target: Vector3 = Vector3.ZERO
var mech: Mech = null
var t: float = 0.0
var lost: bool = false
var pulses_done: int = 0

var _rolled: bool = false
var _hit_at: float = -1.0
var _dir: Vector3 = Vector3.FORWARD
var _start: Vector3 = Vector3.ZERO
var _mesh: Node3D = null
var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	var flat: Vector3 = target - mech.global_position
	flat.y = 0.0
	if flat.length() < 1.0:
		flat = -mech.global_basis.z
		flat.y = 0.0
	_dir = flat.normalized()
	_mesh = Node3D.new()
	add_child(_mesh)
	var dark := MeshUtil.mat(Color(0.25, 0.27, 0.3), 0.6, 0.4)
	match def.carrier:
		SupportDef.Carrier.AIRCRAFT:
			_start = target - _dir * (def.spread * 0.5 + PLANE_SPEED * def.call_delay) + Vector3.UP * ALTITUDE
			MeshUtil.box(Vector3(3.0, 2.5, 16.0), dark, _mesh)
			MeshUtil.box(Vector3(18.0, 0.5, 4.0), dark, _mesh, Vector3(0.0, 0.0, 1.0))
		SupportDef.Carrier.DRONE:
			_start = mech.global_position + Vector3.UP * 12.0
			MeshUtil.box(Vector3(2.4, 0.6, 2.4), dark, _mesh)
			MeshUtil.box(Vector3(0.5, 0.5, 0.5), MeshUtil.mat(Color.RED, 0.5, 0.0, Color.RED, 3.0), _mesh, Vector3(0.0, -0.4, -1.0))
		SupportDef.Carrier.SHELL:
			_start = target + Vector3.UP * SHELL_HEIGHT
			MeshUtil.box(Vector3(0.6, 14.0, 0.6), MeshUtil.mat(Color(1.0, 0.8, 0.5), 0.5, 0.0, Color(1.0, 0.7, 0.3), 4.0), _mesh)
	global_position = _start
	_move()


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"support_unit.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	t += delta
	_move()
	_intercept()
	if lost:
		return
	var n: int = maxi(def.count, 1)
	while pulses_done < n and t >= pulse_time(pulses_done):
		_pulse(pulses_done)
		pulses_done += 1
	if t >= end_time():
		queue_free()


## Seconds the payload is spread over.
func window() -> float:
	match def.effect:
		SupportDef.Effect.LINE:
			return def.spread / PLANE_SPEED
		SupportDef.Effect.BARRAGE, SupportDef.Effect.DRONES:
			return def.duration
	return 0.0


func pulse_time(k: int) -> float:
	var n: int = maxi(def.count, 1)
	return def.call_delay + window() * (float(k) + 0.5) / float(n)


func end_time() -> float:
	var after: float = 3.0 if def.carrier != SupportDef.Carrier.SHELL else 0.2
	if def.effect == SupportDef.Effect.FLARE:
		after = def.duration
	return def.call_delay + window() + after


func _move() -> void:
	match def.carrier:
		SupportDef.Carrier.AIRCRAFT:
			global_position = _start + _dir * PLANE_SPEED * t
			_mesh.look_at(global_position + _dir, Vector3.UP)
		SupportDef.Carrier.SHELL:
			var k: float = clampf(t / maxf(def.call_delay, 0.01), 0.0, 1.0)
			global_position = _start.lerp(target, k)
			_mesh.visible = def.call_delay - t < 1.5 and k < 1.0
		SupportDef.Carrier.DRONE:
			var station: Vector3 = _station()
			if t < def.call_delay:
				global_position = _start.lerp(station, t / def.call_delay)
			elif t > def.call_delay + window():
				global_position += Vector3.UP * 20.0 * get_physics_process_delta_time()
			else:
				global_position = global_position.lerp(station, 0.05)


## Where a drone hovers: off the monster's flank toward the mech (attack
## drones), else over the mech.
func _station() -> Vector3:
	var mon := GameState.monster as Monster
	if def.effect == SupportDef.Effect.DRONES and mon and is_instance_valid(mon) and not mon.dead:
		var away: Vector3 = mech.global_position - mon.global_position
		away.y = 0.0
		return mon.global_position + away.normalized() * 35.0 + Vector3.UP * DRONE_HEIGHT
	if def.effect == SupportDef.Effect.DRONES:
		return target + Vector3.UP * DRONE_HEIGHT
	return mech.global_position + Vector3.UP * 14.0


## Spec v2.3 5.7: a downed aircraft or drone falls as a wreck that stays.
func _wreck() -> void:
	var city := GameState.city as City
	if city == null or not is_instance_valid(city) or def.carrier == SupportDef.Carrier.SHELL:
		return
	var size := Vector3(9.0, 2.5, 12.0) if def.carrier == SupportDef.Carrier.AIRCRAFT else Vector3(2.0, 1.0, 2.0)
	city.debris.spawn(global_position, size, -global_basis.z * 30.0 + Vector3.DOWN * 10.0, Color(0.22, 0.23, 0.24), GameState.monster)  # it never hurts the monster that shot it down


func _intercept() -> void:
	if not def.interceptable or lost:
		return
	if _hit_at >= 0.0:
		if t >= _hit_at:
			lost = true
			VfxManager.spawn(&"explosion", global_position, Vector3.UP, 1.2)
			AudioManager.play_3d(&"explosion", global_position)
			Events.support_intercepted.emit(def.id)
			_wreck()
			queue_free()
		return
	var mon := GameState.monster as Monster
	if _rolled or mon == null or not is_instance_valid(mon) or mon.dead:
		return
	if global_position.distance_to(mon.global_position) > mon.stats.intercept_range:
		return
	_rolled = true
	if RunRng.stream(&"combat").randf() < mon.stats.intercept_chance:
		_hit_at = t + mon.stats.intercept_time
		var mouth: Vector3 = mon.global_position + Vector3.UP * 20.0
		VfxManager.spawn(&"acid_splash", mouth, (global_position - mouth).normalized(), 1.5)
		AudioManager.play_3d(&"acid_spit", mouth)


func _pulse(k: int) -> void:
	var city := GameState.city as City
	match def.effect:
		SupportDef.Effect.LINE:
			var p: Vector3 = _ground(target + _dir * ((float(k) + 0.5) / float(maxi(def.count, 1)) - 0.5) * def.spread)
			_blast(p)
			if def.damage_type == DamageInfo.Type.FIRE and city:
				city.start_fire(p, def.radius * 0.6, def.duration)
		SupportDef.Effect.STRIKE:
			_blast(mech.target_node.global_position if is_instance_valid(mech.target_node) else target)
		SupportDef.Effect.BARRAGE:
			var r: RandomNumberGenerator = RunRng.stream(&"combat")
			var off: Vector2 = Vector2.from_angle(r.randf() * TAU) * sqrt(r.randf()) * def.spread
			_blast(_ground(target + Vector3(off.x, 0.0, off.y)))
		SupportDef.Effect.SMOKE:
			if city:
				city.add_smoke(target, def.amount)
			VfxManager.spawn(&"smoke_column", target, Vector3.UP, def.spread / 20.0)
		SupportDef.Effect.EMP:
			VfxManager.spawn(&"electric_arcs", target + Vector3.UP * 5.0, Vector3.UP, 4.0)
			var mon := GameState.monster as Monster
			if mon and is_instance_valid(mon) and not mon.dead and mon.global_position.distance_to(target) < def.spread \
					and mon.model.stagger(def.duration):
				Events.monster_staggered.emit(false)
		SupportDef.Effect.FLARE:
			var light := OmniLight3D.new()
			light.top_level = true
			light.light_color = Color(1.0, 0.75, 0.5)
			light.light_energy = 6.0
			light.omni_range = def.spread
			light.shadow_enabled = false
			add_child(light)
			light.global_position = target + Vector3.UP * 60.0
			VfxManager.lights.add(light, 4.0)
		SupportDef.Effect.DRONES:
			var mon := GameState.monster as Monster
			if mon and is_instance_valid(mon) and not mon.dead:
				var at: Vector3 = mech.target_node.global_position if is_instance_valid(mech.target_node) \
					else mon.global_position + Vector3.UP * 14.0
				VfxManager.spawn(&"muzzle_flash", global_position, (at - global_position).normalized(), 1.0)
				_blast(at)
		SupportDef.Effect.REPAIR:
			mech.integrity.regen(def.amount)
			AudioManager.play(&"repair_done")
		SupportDef.Effect.SUPPLY:
			mech.weapons.ammo = float(mech.weapons.missiles.ammo_max)
			mech.heat.heat = 0.0
			mech.integrity.charges += roundi(def.amount)
			AudioManager.play(&"repair_done")


func _blast(p: Vector3) -> void:
	var info := DamageInfo.make(def.damage, def.damage_type, p, Vector3.DOWN, mech)
	var mask: int = Layers.PLAYER_SHOTS | (Layers.MECH_HITBOX if def.danger_close else 0)
	Combat.explode(get_world_3d().direct_space_state, p, def.radius, info, mask)
	VfxManager.spawn(&"explosion_large" if def.radius > 15.0 else &"explosion", p, Vector3.UP, clampf(def.radius / 12.0, 0.6, 6.0))


## The ground (or roof) under `p`.
func _ground(p: Vector3) -> Vector3:
	_ray.from = Vector3(p.x, p.y + 200.0, p.z)
	_ray.to = Vector3(p.x, p.y - 100.0, p.z)
	_ray.collision_mask = GROUND_MASK
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(_ray)
	return hit["position"] as Vector3 if not hit.is_empty() else Vector3(p.x, 0.0, p.z)
