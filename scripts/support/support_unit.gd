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
const ROOF_ROOM: float = 20.0  ## m an aircraft clears the roofs on its way by,
const CLIMB: float = 0.35  ## m up or down for each m it flies
const SHELL_HEIGHT: float = 400.0
const DRONE_HEIGHT: float = 30.0
const GROUND_MASK: int = Layers.WORLD | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.RUBBLE
## Each carrier's model (assets/models/support/support_kit.glb, tools/derive_support.py).
const KIT_SLOT: Dictionary = {SupportDef.Carrier.AIRCRAFT: "support.carrier.aircraft.mesh",
	SupportDef.Carrier.DRONE: "support.carrier.drone.mesh", SupportDef.Carrier.SHELL: "support.carrier.shell.mesh"}
## Spinning pieces and their axes (radians a second about the local axis).
const SPIN: Dictionary = {"Rotor": Vector3(0.0, 40.0, 0.0), "TailRotor": Vector3(60.0, 0.0, 0.0)}
const CHAR := Color(0.2, 0.18, 0.17)  ## a wreck's soot

var def: SupportDef = null
var _spoke: bool = false
var target: Vector3 = Vector3.ZERO
var mech: Mech = null
var t: float = 0.0
var lost: bool = false
var pulses_done: int = 0

var _rolled: bool = false
var _hit_at: float = -1.0
var _dir: Vector3 = Vector3.FORWARD
var _start: Vector3 = Vector3.ZERO
var _roofs: Array[Vector2] = []  ## under an aircraft's way: m along it, the height to be at there
var _mesh: Node3D = null
var _rotors: Array[Node3D] = []
var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	var flat: Vector3 = target - mech.global_position
	flat.y = 0.0
	if flat.length() < 1.0:
		flat = -mech.global_basis.z
		flat.y = 0.0
	_dir = flat.normalized()
	_mesh = ContentRegistry.instantiate_piece(KIT_SLOT[def.carrier])
	if _mesh == null:
		_mesh = Node3D.new()
	add_child(_mesh)
	_dress(_mesh, 1.0)
	for spin: String in SPIN:
		var r := _mesh.get_node_or_null(spin) as Node3D
		if r:
			_rotors.append(r)
	match def.carrier:
		SupportDef.Carrier.AIRCRAFT:
			_start = target - _dir * (def.spread * 0.5 + PLANE_SPEED * def.call_delay) + Vector3.UP * ALTITUDE
			var city := GameState.city as City
			for b: Building in (city.buildings if city and is_instance_valid(city) else []):
				var to: Vector3 = b.global_position - _start
				if not b.destroyed and absf(to.dot(_dir.cross(Vector3.UP))) < 12.0 + b.footprint_size().length() * 0.5:
					_roofs.append(Vector2(to.dot(_dir), b.global_position.y + b.height() + ROOF_ROOM))
		SupportDef.Carrier.DRONE:
			_start = mech.global_position + Vector3.UP * 12.0
		SupportDef.Carrier.SHELL:
			_start = target + Vector3.UP * SHELL_HEIGHT
			VfxManager.attach(&"missile_trail", _mesh, Vector3(0.0, 2.5, 0.0), Vector3.UP)
	global_position = _start
	_move()


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"support_unit.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	t += delta
	_move()
	for r: Node3D in _rotors:
		r.rotation += SPIN[String(r.name)] * delta
	_intercept()
	if lost:
		return
	if not _spoke and t > def.call_delay * 0.4:
		_spoke = true
		_say(&"danger_close" if def.danger_close and target.distance_to(mech.global_position) < def.radius + def.spread else &"support_inbound")
	var n: int = maxi(def.count, 1)
	while pulses_done < n and t >= pulse_time(pulses_done):
		_pulse(pulses_done)
		pulses_done += 1
		var mon := GameState.monster as Monster
		if pulses_done == n and def.effect == SupportDef.Effect.SUPPLY:
			_say(&"supply_drop")
		elif pulses_done == n and def.damage > 0.0 and mon and not mon.dead and mon.global_position.distance_to(target) < def.radius + def.spread:
			_say(&"support_hit")
	if t >= end_time():
		queue_free()


func _say(id: StringName) -> void:
	Comms.say(id, {"callsign": Comms.CALLSIGNS[def.carrier], "carrier": String(SupportDef.Carrier.keys()[def.carrier]).to_lower()})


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
			var along: float = PLANE_SPEED * t
			global_position = _start + _dir * along
			global_position.y = _altitude(along)
			_mesh.look_at(global_position + _dir * 50.0 + Vector3.UP * (_altitude(along + 25.0) - _altitude(along - 25.0)), Vector3.UP)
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


## How high an aircraft is `along` its way: at its altitude, or over the towers.
func _altitude(along: float) -> float:
	var y: float = _start.y
	for r: Vector2 in _roofs:
		y = maxf(y, r.y - absf(r.x - along) * CLIMB)
	return y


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


## Spec v2.3 5.7: a downed aircraft or drone falls as a wreck that stays:
## its model charred, tumbling to the ground under it, then burning.
func _wreck() -> void:
	var city := GameState.city as City
	if city == null or not is_instance_valid(city) or def.carrier == SupportDef.Carrier.SHELL:
		return
	var w := ContentRegistry.instantiate_piece(KIT_SLOT[def.carrier])
	if w == null:
		return
	city.add_child(w)
	w.global_transform = _mesh.global_transform
	_dress(w, 0.0)
	var ground: Vector3 = _ground(global_position)
	var fall: float = sqrt(2.0 * maxf(global_position.y - ground.y, 1.0) / 9.8)
	var tw := w.create_tween().set_parallel()
	tw.tween_property(w, "global_position", ground + _dir * PLANE_SPEED * 0.3 * fall, fall).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(w, "rotation", w.rotation + Vector3(-0.7, 0.9, 0.5), fall)
	tw.chain().tween_callback(func() -> void:
		VfxManager.spawn(&"explosion", w.global_position, Vector3.UP, 1.0)
		VfxManager.attach(&"fire", w, Vector3.ZERO, Vector3.UP, 0.0))


## A carrier's model surfaces: the drone's untextured body in painted metal,
## all of it charred to `soot` (1 clean, 0 burnt out).
func _dress(n: Node, soot: float) -> void:
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		for i: int in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if m == null:
				continue
			if m.albedo_texture == null:
				m = MeshUtil.pbr_mat("metal_plate_02", Color(0.3, 0.32, 0.35), 0.5, 0.7)
				m.uv1_world_triplanar = false  # in its own space: no swimming in flight
			else:
				m = m.duplicate() as StandardMaterial3D
			m.albedo_color *= Color.WHITE.lerp(CHAR, 1.0 - soot)
			m.rim_enabled = true  # its outline catches the light, as the mechs' and the kaiju's do
			m.rim = soot
			m.rim_tint = 0.2
			mi.set_surface_override_material(i, m)


func _intercept() -> void:
	if not def.interceptable or lost:
		return
	if _hit_at >= 0.0:
		if t >= _hit_at:
			lost = true
			VfxManager.spawn(&"explosion", global_position, Vector3.UP, 1.2)
			AudioManager.play_3d(&"explosion", global_position)
			Events.support_intercepted.emit(def.id)
			_say(&"support_lost")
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
			VfxManager.spawn(&"smoke_screen", target, Vector3.UP, def.spread / 20.0)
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
			mech.cockpit.glass_state.sprays = GlassState.TANK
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
