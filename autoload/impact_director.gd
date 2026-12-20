extends Node
## Central impact feedback director (spec v2.1 section 4).
## Routes ImpactEvents through ImpactProfiles to camera, cockpit, audio, VFX,
## physics, destruction and haptics subscribers with distance/facing falloff,
## trauma/flash/photosensitivity budgets, and accessibility scaling.
## Never modifies simulation speed.

const CONFIG_PATH: String = "res://data/impact/impact_config.tres"
const BANK_PATH: String = "res://data/impact/impact_bank.tres"
const PROFILE_OVERRIDES_DIR: String = "res://data/impact/profiles"
const SPEED_OF_SOUND: float = 343.0

var config: ImpactConfig = null
var bank: ImpactBank = null
var profiles: Dictionary = {}  ## StringName -> ImpactProfile
var subscribers: Array[ImpactSubscriber] = []

## Live budget state & telemetry (read by tests and Impact Lab).
var recent_trauma_added: float = 0.0
var active_flash_lights: int = 0
var flashes_last_second: int = 0
var last_event: ImpactEvent = null
var last_profile: ImpactProfile = null
var events_dispatched: int = 0
var budget_clamps: int = 0

var _clock: float = 0.0
var _trauma_window: Array[Vector2] = []  ## x = timestamp, y = trauma amount
var _flash_timestamps: PackedFloat64Array = PackedFloat64Array()
var _flash_expiries: PackedFloat64Array = PackedFloat64Array()
var _default_profile: ImpactProfile = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reload_data()
	_register_default_subscribers()


func reload_data() -> void:
	config = load(CONFIG_PATH) as ImpactConfig
	if config == null:
		config = ImpactConfig.new()
		config.max_trauma_cap = 1.0
		config.max_trauma_per_sec = 2.0
		config.max_flash_lights = 4
		config.max_flashes_per_sec = 3
		config.max_shake_cap = 1.0
		config.default_falloff_range = 400.0
		config.facing_bias = 0.35
		config.delay_scale = 4.0
		config.max_distance_delay = 1.5
		config.duck_recovery_speed = 18.0
		config.concussion_cutoff_hz = 600.0
		config.contrast_dip_db = -6.0
		config.contrast_dip_duration = 0.7
	bank = load(BANK_PATH) as ImpactBank
	profiles.clear()
	if bank:
		for p: ImpactProfile in bank.profiles:
			if p and p.id != &"":
				profiles[p.id] = p
	_load_profile_overrides()
	_default_profile = ImpactProfile.new()
	_default_profile.id = &"default"
	_default_profile.category = &"generic"
	_default_profile.base_energy = 100.0
	_default_profile.tier = ImpactEvent.Tier.LIGHT
	_default_profile.camera_trauma = 0.1
	_default_profile.camera_falloff_range = config.default_falloff_range


func _load_profile_overrides() -> void:
	if not DirAccess.dir_exists_absolute(PROFILE_OVERRIDES_DIR):
		return
	var dir := DirAccess.open(PROFILE_OVERRIDES_DIR)
	if dir == null:
		return
	for f: String in dir.get_files():
		if f.ends_with(".tres"):
			var p: ImpactProfile = load(PROFILE_OVERRIDES_DIR.path_join(f)) as ImpactProfile
			if p and p.id != &"":
				profiles[p.id] = p


func _register_default_subscribers() -> void:
	subscribers.clear()
	subscribers.append(ImpactSubscribers.CameraImpact.new())
	subscribers.append(ImpactSubscribers.CockpitImpact.new())
	subscribers.append(ImpactSubscribers.AudioImpact.new())
	subscribers.append(ImpactSubscribers.VfxImpact.new())
	subscribers.append(ImpactSubscribers.PhysicsImpact.new())
	subscribers.append(ImpactSubscribers.DestructionImpact.new())
	subscribers.append(ImpactSubscribers.HapticsImpact.new())


func register_subscriber(sub: ImpactSubscriber) -> void:
	if sub and not subscribers.has(sub):
		subscribers.append(sub)


func unregister_subscriber(sub: ImpactSubscriber) -> void:
	subscribers.erase(sub)


func get_subscriber(sub_id: StringName) -> ImpactSubscriber:
	for s: ImpactSubscriber in subscribers:
		if s.id == sub_id:
			return s
	return null


func has_profile(profile_id: StringName) -> bool:
	return profiles.has(profile_id)


func get_profile(profile_id: StringName) -> ImpactProfile:
	return profiles.get(profile_id, null) as ImpactProfile


func set_profile(profile: ImpactProfile) -> void:
	if profile and profile.id != &"":
		profiles[profile.id] = profile


func all_profile_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for k: Variant in profiles.keys():
		out.append(k as StringName)
	out.sort()
	return out


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"impact_director.process", probe_t0)


func _probed_process(delta: float) -> void:
	step_budgets(delta)


## Advances sliding budget windows (exposed so headless unit tests can step
## deterministically without waiting wall-clock time).
func step_budgets(delta: float) -> void:
	_clock += maxf(delta, 0.0)
	var cutoff: float = _clock - 1.0
	var kept_trauma: Array[Vector2] = []
	var sum: float = 0.0
	for entry: Vector2 in _trauma_window:
		if entry.x >= cutoff:
			kept_trauma.append(entry)
			sum += entry.y
	_trauma_window = kept_trauma
	recent_trauma_added = sum

	var kept_flashes := PackedFloat64Array()
	for t: float in _flash_timestamps:
		if t >= cutoff:
			kept_flashes.append(t)
	_flash_timestamps = kept_flashes
	flashes_last_second = _flash_timestamps.size()

	var kept_exp := PackedFloat64Array()
	for t: float in _flash_expiries:
		if t > _clock:
			kept_exp.append(t)
	_flash_expiries = kept_exp
	active_flash_lights = _flash_expiries.size()


func reset_budgets() -> void:
	_trauma_window.clear()
	_flash_timestamps = PackedFloat64Array()
	_flash_expiries = PackedFloat64Array()
	recent_trauma_added = 0.0
	active_flash_lights = 0
	flashes_last_second = 0
	events_dispatched = 0
	budget_clamps = 0


## Distance acoustic delay (spec v2.1 4.6): distance / (343 * delay_scale),
## capped at max_distance_delay (default 1.5 s).
func compute_distance_delay(distance: float) -> float:
	if distance <= 0.0:
		return 0.0
	var scale: float = maxf(config.delay_scale, 0.1)
	return minf(distance / (SPEED_OF_SOUND * scale), config.max_distance_delay)


## Quadratic distance falloff in 0..1.
func compute_falloff(distance: float, falloff_range: float) -> float:
	var r: float = falloff_range if falloff_range > 0.0 else config.default_falloff_range
	if r <= 0.0:
		return 1.0
	var t: float = clampf(1.0 - distance / r, 0.0, 1.0)
	return t * t


## Facing factor in [1 - facing_bias, 1.0]: impacts in front hit brighter/harder.
func compute_facing(event_pos: Vector3, listener_pos: Vector3, listener_fwd: Vector3) -> float:
	var to_ev: Vector3 = event_pos - listener_pos
	if to_ev.length_squared() < 0.01:
		return 1.0
	var dot: float = clampf(listener_fwd.normalized().dot(to_ev.normalized()), -1.0, 1.0)
	var front: float = 0.5 + 0.5 * dot
	return lerpf(1.0 - clampf(config.facing_bias, 0.0, 0.8), 1.0, front)


## Convenience entry point to build and emit an ImpactEvent.
func trigger(kind: StringName, source_id: StringName, pos: Vector3, dir: Vector3 = Vector3.FORWARD,
		energy_override: float = -1.0, target_kind: StringName = &"", instigator: Node = null,
		extra: Dictionary = {}) -> ImpactEvent:
	var p: ImpactProfile = resolve_profile(source_id, kind, target_kind)
	var energy: float = energy_override if energy_override >= 0.0 else p.base_energy
	var ev := ImpactEvent.make(kind, source_id, pos, dir, energy, p.tier, target_kind, instigator)
	emit_impact(ev, extra)
	return ev


func resolve_profile(source_id: StringName, kind: StringName, target_kind: StringName = &"") -> ImpactProfile:
	if source_id != &"" and profiles.has(source_id):
		return profiles[source_id] as ImpactProfile
	if target_kind != &"":
		var hit_id := StringName("hit_" + String(target_kind))
		if profiles.has(hit_id):
			return profiles[hit_id] as ImpactProfile
	if kind != &"" and profiles.has(kind):
		return profiles[kind] as ImpactProfile
	return _default_profile


func emit_impact(event: ImpactEvent, extra: Dictionary = {}) -> void:
	if event == null:
		return
	var profile: ImpactProfile = resolve_profile(event.source_id, event.kind, event.target_kind)
	var listener_pos: Vector3 = Vector3.ZERO
	var listener_fwd: Vector3 = Vector3.FORWARD
	var has_listener: bool = false
	var mech: Mech = GameState.mech as Mech
	if mech and is_instance_valid(mech):
		has_listener = true
		listener_pos = mech.rig.global_position if mech.rig else mech.global_position
		listener_fwd = -mech.rig.global_basis.z if mech.rig else mech.aim_direction()
	var dist: float = 0.0
	var falloff: float = 1.0
	var facing: float = 1.0
	if has_listener and event.position.is_finite():
		dist = listener_pos.distance_to(event.position)
		if event.instigator == mech and event.kind == &"shot":
			falloff = 1.0
			facing = 1.0
		else:
			falloff = compute_falloff(dist, profile.camera_falloff_range)
			facing = compute_facing(event.position, listener_pos, listener_fwd)

	var reduced_mult: float = 0.35 if Settings.reduced_effects else 1.0
	var shake_scale: float = clampf(Settings.camera_shake * reduced_mult, 0.0, config.max_shake_cap)
	var flash_scale: float = clampf(Settings.flash_intensity * reduced_mult, 0.0, 1.0)
	var flicker_scale: float = clampf(Settings.flicker * reduced_mult, 0.0, 1.0)
	var haptics_scale: float = clampf(Settings.haptics * reduced_mult, 0.0, 1.0)
	var concussion_scale: float = clampf(Settings.concussion_audio * reduced_mult, 0.0, 1.0)

	var energy_scale: float = 1.0
	if profile.base_energy > 0.0 and event.energy > 0.0:
		energy_scale = clampf(sqrt(event.energy / profile.base_energy), 0.35, 2.2)

	# Enforce trauma per-second budget and trauma cap.
	var want_trauma: float = profile.camera_trauma * falloff * energy_scale * shake_scale
	var trauma_room: float = maxf(config.max_trauma_per_sec - recent_trauma_added, 0.0)
	var trauma_allowed: float = minf(want_trauma, trauma_room)
	trauma_allowed = minf(trauma_allowed, config.max_trauma_cap)
	if want_trauma > trauma_allowed + 0.001:
		budget_clamps += 1
	if trauma_allowed > 0.0:
		_trauma_window.append(Vector2(_clock, trauma_allowed))
		recent_trauma_added += trauma_allowed

	# Enforce flash light count & photosensitivity cap (<= 3 full flashes/s).
	var flash_allowed: bool = false
	if profile.cockpit_flash_energy > 0.0 and flash_scale > 0.01 and falloff > 0.05:
		if active_flash_lights < config.max_flash_lights and flashes_last_second < config.max_flashes_per_sec:
			flash_allowed = true
			_flash_timestamps.append(_clock)
			flashes_last_second = _flash_timestamps.size()
			var dur: float = maxf(profile.cockpit_flash_duration, 0.05)
			_flash_expiries.append(_clock + dur)
			active_flash_lights = _flash_expiries.size()
		else:
			budget_clamps += 1

	var context: Dictionary = extra.duplicate()
	context["distance"] = dist
	context["distance_delay"] = compute_distance_delay(dist)
	context["trauma_allowed"] = trauma_allowed
	context["flash_allowed"] = flash_allowed
	context["shake_scale"] = shake_scale
	context["flash_scale"] = flash_scale
	context["flicker_scale"] = flicker_scale
	context["haptics_scale"] = haptics_scale
	context["concussion_scale"] = concussion_scale
	context["energy_scale"] = energy_scale

	last_event = event
	last_profile = profile
	events_dispatched += 1

	for sub: ImpactSubscriber in subscribers:
		sub.handle(event, profile, falloff, facing, context)
	Events.impact_triggered.emit(event)
