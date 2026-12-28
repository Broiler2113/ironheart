class_name ShockwaveManager
extends Node
## Propagates expanding shockwave rings, aftershocks, and towering dust columns
## across the city (spec v2.1 4.5). Subscribes to Events.shockwave_pulse.
##
## As each ring front sweeps from r_prev to r_now:
## - Parked cars hop upward with a visual impulse.
## - Building window cells shatter in a cascade of glass particles and sound.
## - Lamp posts and trees sway away from the blast.
## - Birds scatter from trees and rooftops.
## - Ground tremor adds camera trauma when passing the player mech.
## - Nearby active debris chunks are displaced outward.

const RING_SPEED: float = 165.0  ## m/s expansion speed of visible/physical front
const MAX_ACTIVE_RINGS: int = 12
const MAX_WINDOWS_PER_STEP: int = 18
const AFTERSHOCK_SITE: float = 120.0  ## m: pending aftershocks this close block a new batch

var city: City = null
var active_rings: Array[Dictionary] = []
var aftershocks: Array[Dictionary] = []

## Telemetry counters (verified by tests and Impact Lab).
var rings_launched: int = 0
var cars_hopped: int = 0
var windows_burst: int = 0
var props_swayed: int = 0
var birds_scattered: int = 0
var debris_displaced: int = 0
var tremors_triggered: int = 0
var aftershocks_fired: int = 0
var dust_columns_spawned: int = 0


func setup(p_city: City) -> void:
	city = p_city
	if not Events.shockwave_pulse.is_connected(_on_shockwave_pulse):
		Events.shockwave_pulse.connect(_on_shockwave_pulse)


func _exit_tree() -> void:
	if Events.shockwave_pulse.is_connected(_on_shockwave_pulse):
		Events.shockwave_pulse.disconnect(_on_shockwave_pulse)


func reset_counters() -> void:
	rings_launched = 0
	cars_hopped = 0
	windows_burst = 0
	props_swayed = 0
	birds_scattered = 0
	debris_displaced = 0
	tremors_triggered = 0
	aftershocks_fired = 0
	dust_columns_spawned = 0


func _on_shockwave_pulse(origin: Vector3, radius: float, energy: float, speed: float, after: int) -> void:
	spawn_shockwave(origin, radius, energy, speed)
	if after > 0:
		schedule_aftershocks(origin, energy, after)


## Starts an expanding shockwave ring. Radius is scaled up by energy when not
## given; `speed` 0 means RING_SPEED.
func spawn_shockwave(origin: Vector3, radius: float, energy: float, speed: float = 0.0) -> void:
	if not origin.is_finite():
		return
	var eff_radius: float = radius if radius > 0.0 else clampf(sqrt(maxf(energy, 100.0)) * 2.5, 35.0, 260.0)
	if active_rings.size() >= MAX_ACTIVE_RINGS:
		active_rings.pop_front()
	active_rings.append({
		"origin": origin,
		"radius": 0.0,
		"max_radius": eff_radius,
		"speed": speed if speed > 0.0 else RING_SPEED,
		"energy": maxf(energy, 50.0),
		"tremor_sent": false,
		"birds_sent": false,
		"hit_props": {},
		"buildings": _buildings_within(origin, eff_radius + 4.0),
	})
	rings_launched += 1


## The standing buildings a ring of `radius` reaches, found once (the city
## lists every streamed building too).
func _buildings_within(origin: Vector3, radius: float) -> Array[Building]:
	var out: Array[Building] = []
	if city == null or not is_instance_valid(city):
		return out
	for b: Building in city.buildings:
		if is_instance_valid(b) and not b.destroyed:
			var fp: Vector2 = b.footprint_size()
			if Vector2(b.global_position.x - origin.x, b.global_position.z - origin.z).length() - maxf(fp.x, fp.y) * 0.75 <= radius:
				out.append(b)
	return out


## Schedules `count` (at most 3) secondary low-energy aftershocks after a big
## collapse or blast. A site that still has aftershocks pending gets no more,
## so a building falling in several sections shakes once.
func schedule_aftershocks(origin: Vector3, energy: float, count: int) -> int:
	if not origin.is_finite() or count <= 0:
		return 0
	for a: Dictionary in aftershocks:
		if (a["origin"] as Vector3).distance_to(origin) < AFTERSHOCK_SITE:
			return 0
	count = mini(count, 3)
	var rng: RandomNumberGenerator = RunRng.stream(&"fx")
	var t_accum: float = 0.0
	for i: int in count:
		t_accum += rng.randf_range(0.9, 1.8)
		var e: float = clampf(energy * 0.25 / float(i + 1), 90.0, 380.0)
		aftershocks.append({
			"origin": origin + Vector3(rng.randf_range(-8.0, 8.0), 0.0, rng.randf_range(-8.0, 8.0)),
			"delay": t_accum,
			"energy": e,
			"radius": clampf(35.0 + sqrt(e) * 1.4, 30.0, 85.0),
		})
	return count


## Spawns a tall dust column visible from kilometres (spec v2.1 4.5).
func spawn_dust_column(origin: Vector3, scale: float = 1.4) -> void:
	if not origin.is_finite():
		return
	VfxManager.spawn(&"dust_column", origin, Vector3.UP, clampf(scale, 0.8, 3.0))
	dust_columns_spawned += 1


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"shockwave_manager.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	step(delta)


## Advances all active rings and scheduled aftershocks (callable directly in unit tests).
func step(delta: float) -> void:
	if not aftershocks.is_empty():
		var pending: Array[Dictionary] = []
		for a: Dictionary in aftershocks:
			var d: float = float(a["delay"]) - delta
			if d <= 0.0:
				aftershocks_fired += 1
				var orig: Vector3 = a["origin"] as Vector3
				var energy: float = float(a["energy"])
				var rad: float = float(a["radius"])
				VfxManager.spawn(&"debris_dust", orig, Vector3.UP, 1.2)
				Events.camera_trauma.emit(clampf(energy / 1600.0, 0.06, 0.22), orig)
				AudioManager.play_world_delayed(&"debris_small", orig, energy * 0.2)
				spawn_shockwave(orig, rad, energy)
			else:
				a["delay"] = d
				pending.append(a)
		aftershocks = pending

	if active_rings.is_empty():
		return
	var kept: Array[Dictionary] = []
	for ring: Dictionary in active_rings:
		var r_prev: float = float(ring["radius"])
		var r_max: float = float(ring["max_radius"])
		var r_now: float = minf(r_prev + float(ring["speed"]) * delta, r_max)
		ring["radius"] = r_now
		_dispatch_band(ring, r_prev, r_now)
		if r_now < r_max:
			kept.append(ring)
	active_rings = kept


func _dispatch_band(ring: Dictionary, r_prev: float, r_now: float) -> void:
	var origin: Vector3 = ring["origin"] as Vector3
	var r_max: float = maxf(float(ring["max_radius"]), 1.0)
	var energy: float = float(ring["energy"])
	var band_pad: float = 4.0
	var r0: float = maxf(r_prev - band_pad, 0.0)
	var r1: float = r_now + band_pad
	var hit_props: Dictionary = ring["hit_props"] as Dictionary

	# 1. Ground tremor when the wave front passes the player mech.
	if not bool(ring["tremor_sent"]):
		var mech: Node3D = GameState.mech
		if mech != null and is_instance_valid(mech):
			var d_mech: float = Vector2(mech.global_position.x - origin.x, mech.global_position.z - origin.z).length()
			if d_mech <= r_now:
				ring["tremor_sent"] = true
				var fall: float = clampf(1.0 - d_mech / r_max, 0.1, 1.0)
				Events.camera_trauma.emit(clampf(sqrt(energy) * 0.012 * fall, 0.08, 0.65), origin)
				tremors_triggered += 1

	if city == null or not is_instance_valid(city):
		return

	# 2. Street props: cars hop, lamp posts & trees sway, birds scatter from trees.
	var ring_props: Array[Prop] = []
	if city.prop_field != null:
		ring_props = city.prop_field.in_ring(origin, r0, r1)
	for p: Prop in ring_props:
		if p.broken or hit_props.has(p):
			continue
		var dx: float = p.global_position.x - origin.x
		var dz: float = p.global_position.z - origin.z
		var d_sq: float = dx * dx + dz * dz
		hit_props[p] = true
		var fall: float = clampf(1.0 - sqrt(d_sq) / r_max, 0.15, 1.0)
		var strength: float = clampf(energy / 1100.0, 0.4, 2.2) * fall
		var away := Vector3(dx, 0.0, dz)
		if p.stats.kind == PropStats.Kind.CAR:
			if p.apply_shockwave_hop(away, strength):
				cars_hopped += 1
		elif p.stats.kind == PropStats.Kind.LAMP or p.stats.kind == PropStats.Kind.TREE:
			if p.apply_shockwave_sway(away, strength):
				props_swayed += 1
			if p.stats.kind == PropStats.Kind.TREE and not bool(ring["birds_sent"]):
				ring["birds_sent"] = true
				VfxManager.spawn(&"bird_scatter", p.global_position + Vector3(0.0, p.stats.size.y, 0.0), Vector3.UP, 1.0)
				birds_scattered += 1

	# 3. Window burst cascade across buildings in the expanding band.
	var win_budget: int = MAX_WINDOWS_PER_STEP
	for o: Variant in ring["buildings"] as Array:  # untyped: a streamed one may be freed since
		if win_budget <= 0:
			break
		if not is_instance_valid(o) or (o as Building).destroyed:
			continue
		var b: Building = o
		var fp: Vector2 = b.footprint_size()
		var b_rad: float = maxf(fp.x, fp.y) * 0.75
		var bd: float = Vector2(b.global_position.x - origin.x, b.global_position.z - origin.z).length()
		if bd + b_rad < r0 or bd - b_rad > r1:
			continue
		var n_burst: int = b.burst_windows_in_band(origin, r0, r1, mini(win_budget, 6))
		if n_burst > 0:
			windows_burst += n_burst
			win_budget -= n_burst
		if not bool(ring["birds_sent"]) and b.height() >= 12.0:
			ring["birds_sent"] = true
			VfxManager.spawn(&"bird_scatter", b.global_position + Vector3(0.0, b.height() + 1.0, 0.0), Vector3.UP, 1.1)
			birds_scattered += 1

	# 4. Displace nearby active small debris chunks.
	if city.debris != null and is_instance_valid(city.debris):
		debris_displaced += city.debris.apply_shockwave(origin, r0, r1, energy)
