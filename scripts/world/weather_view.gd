class_name WeatherView
extends Node3D
## Draws WeatherManager's weather and time of day (spec v2 12.3): sky, sun,
## fog and ambient light, particles around the mech, the windshield films,
## the city's window lights, and lightning strikes in a storm. In a fight
## it runs the weather clock (WeatherManager.update) while the fight does.

const BOLT_TIME: float = 0.18
const FLASH_TIME: float = 0.35

var mech: Mech = null
## True in the arena: the weather clock runs only during the fight.
var fight: bool = true
var strikes: int = 0
var _env: Environment = null
var _sky: ProceduralSkyMaterial = null
var _pano_sky: PanoramaSkyMaterial = null
var _hdri_key: StringName = &""
var _grading_cache: Dictionary = {}  ## key -> GradingPreset
var _grading_key: StringName = &""
var _sun: DirectionalLight3D = null
var _particles: GPUParticles3D = null
var _particle_kind: StringName = &""
var _next_strike: float = -1.0
var _flash: float = 0.0
var _bolt: MeshInstance3D = null
var _bolt_left: float = 0.0
var _stamp: String = ""


func setup(env_nodes: Dictionary, p_mech: Mech) -> void:
	_env = env_nodes["environment"] as Environment
	_sky = _env.sky.sky_material as ProceduralSkyMaterial
	_sun = env_nodes["sun"] as DirectionalLight3D
	mech = p_mech
	_bolt = MeshInstance3D.new()
	_bolt.name = "Bolt"
	_bolt.mesh = ImmediateMesh.new()
	_bolt.material_override = MeshUtil.mat(Color(0.8, 0.85, 1.0), 1.0, 0.0, Color(0.75, 0.82, 1.0), 12.0)
	(_bolt.material_override as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.visible = false
	_bolt.top_level = true  # drawn in world space
	add_child(_bolt)
	_apply()


func _physics_process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_physics_process(delta)
	PerfProbe.stop(&"weather_view.physics_process", probe_t0)


func _probed_physics_process(delta: float) -> void:
	if not fight or GameState.flow == GameState.Flow.FIGHT or GameState.flow == GameState.Flow.FINISHER:
		WeatherManager.update(delta)
		_lightning(delta)
	if mech and mech.cockpit:
		mech.cockpit.glass_state.weather(delta, WeatherManager.value(&"glass_wet"), WeatherManager.value(&"glass_frost"),
			WeatherManager.value(&"glass_dust"))


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"weather_view.process", probe_t0)


func _probed_process(delta: float) -> void:
	_flash = maxf(_flash - delta / FLASH_TIME, 0.0)
	_bolt_left -= delta
	_bolt.visible = _bolt_left > 0.0
	_apply()


func _pick_hdri_key(w_id: StringName, tod: StringName) -> StringName:
	if tod == &"night":
		return &"night"
	if w_id == &"storm" or w_id == &"blizzard" or w_id == &"ash" or w_id == &"sandstorm":
		return &"storm"
	if w_id == &"overcast" or w_id == &"rain" or w_id == &"fog" or w_id == &"snow":
		if tod == &"day":
			return &"overcast"
	if tod == &"dawn" or tod == &"dusk" or tod == &"day":
		return tod
	return &"overcast"


func _apply_hdri_sky(key: StringName, light: float) -> bool:
	var slot_id: String = "sky.hdri.%s" % String(key)
	if not ContentRegistry.has_asset(slot_id):
		return false
	if key != _hdri_key or _pano_sky == null:
		var p: String = ContentRegistry.resolve_path(slot_id)
		# Only a sky-only panorama (Poly Haven's "*_puresky"): a ground-level
		# one puts its streets and buildings in the sky behind the city.
		if not p.get_file().contains("puresky"):
			return false
		var tex: Texture2D = load(p) as Texture2D if p != "" and ResourceLoader.exists(p) else null
		if tex == null:
			return false
		if _pano_sky == null:
			_pano_sky = PanoramaSkyMaterial.new()
		_pano_sky.panorama = tex
		_hdri_key = key
		if _env and _env.sky:
			_env.sky.sky_material = _pano_sky
	_pano_sky.energy_multiplier = clampf(0.45 + light * 0.55, 0.25, 1.25)
	return true


func _apply_grading(key: StringName) -> void:
	if _env == null or key == _grading_key:
		return
	var preset: GradingPreset = _grading_cache.get(key) as GradingPreset
	if preset == null:
		preset = GradingPreset.load_preset(key)
		if preset != null:
			_grading_cache[key] = preset
	if preset != null:
		preset.apply_grading_only(_env)
		_grading_key = key


## Pushes the blended weather into the environment; the sky only when it
## changes (each sky change re-renders its radiance).
func _apply() -> void:
	var w := WeatherManager
	var t: TimeOfDayDef = w.time_def()
	var light: float = w.value(&"light_mult")
	var stamp: String = "%s%s%s%.2f%.2f" % [w.weather, w.next_weather, w.time_of_day, w.blend, light]
	if stamp != _stamp:
		_stamp = stamp
		RenderingServer.global_shader_parameter_set(&"weather_wetness", w.rain)  # MasterOrganic: rain on the hide
		var active_w: StringName = w.next_weather if w.blend >= 0.5 else w.weather
		var sky_key: StringName = _pick_hdri_key(active_w, w.time_of_day)
		var used_hdri: bool = _apply_hdri_sky(sky_key, light)
		_apply_grading(sky_key)
		if not used_hdri and _sky != null:
			if _env and _env.sky and _env.sky.sky_material != _sky:
				_env.sky.sky_material = _sky
			var grey := Color(0.5, 0.52, 0.55)
			var dull: float = clampf(1.0 - light, 0.0, 0.7)  # overcast skies lose their colour
			_sky.sky_top_color = t.sky_top.lerp(grey * t.sky_top.get_luminance() * 2.0, dull) * light
			_sky.sky_horizon_color = t.sky_horizon.lerp(w.color(&"fog_color") * t.ambient_energy * 1.4, dull)
			_sky.ground_horizon_color = _sky.sky_horizon_color * 0.55
			_sky.ground_bottom_color = _sky.sky_horizon_color * 0.08
		_sun.rotation_degrees = Vector3(t.sun_pitch, -38.0, 0.0)
		_sun.light_color = t.sun_color
		_sun.light_energy = t.sun_energy * light
		_env.fog_light_color = w.color(&"fog_color") * clampf(t.ambient_energy * 1.4, 0.08, 1.0)
		_env.fog_density = w.value(&"fog_density") + (w.biome.fog_add if w.biome else 0.0)
		# Thick weather fog is gameplay (it hides the monster), so it shows on
		# every quality tier.
		_env.fog_enabled = Settings.quality_preset().fog or _env.fog_density > 0.002
		Building.set_window_glow(t.window_glow)
		_set_particles(active_w)
	_env.ambient_light_energy = t.ambient_energy * lerpf(1.0, light, 0.5) + _flash * 2.0
	Building.set_lights_left(w.lights_left())
	if _particles:
		_particles.amount_ratio = w.value(&"particle_amount") if Settings.weather else 0.0


func _set_particles(id: StringName) -> void:
	var kind: StringName = WeatherManager.def(id).particles
	if kind == _particle_kind:
		return
	_particle_kind = kind
	if _particles:
		_particles.queue_free()
		_particles = null
	if kind != &"" and mech:
		_particles = VfxManager.attach(kind, mech, Vector3(0.0, 25.0, 0.0), Vector3.DOWN)


# --- lightning ---------------------------------------------------------------------

func _lightning(delta: float) -> void:
	var every: float = WeatherManager.value(&"lightning_interval")
	if every <= 0.0 or WeatherManager.value(&"storm") < 0.5 or mech == null:
		_next_strike = -1.0
		return
	if _next_strike < 0.0:
		_next_strike = every * WeatherManager.rng.randf_range(0.5, 1.5)
	_next_strike -= delta
	if _next_strike <= 0.0:
		_next_strike = every * WeatherManager.rng.randf_range(0.5, 1.5)
		strike(_strike_point())


## The monster (the mech's lightning_assist share of strikes), the mech
## (lightning_mech_chance) or the tallest building within lightning_radius
## of it, else open ground near it.
func _strike_point() -> Vector3:
	var tbl: WeatherTable = WeatherManager.table
	var r: RandomNumberGenerator = WeatherManager.rng
	var m := GameState.monster as Monster
	if m and mech.stats.lightning_assist > 0.0 and r.randf() < mech.stats.lightning_assist:
		return (m.body.aim_nodes[&"core"] as Node3D).global_position
	if r.randf() < tbl.lightning_mech_chance:
		return mech.global_position + Vector3.UP * 14.0
	var best: Vector3 = mech.global_position + Vector3(r.randf_range(-1.0, 1.0), 0.0, r.randf_range(-1.0, 1.0)) * tbl.lightning_radius
	var top: float = 0.0
	var city := GameState.city as City
	if city:
		for b: Building in city.buildings:
			if is_instance_valid(b) and b.height() > top and b.global_position.distance_to(mech.global_position) < tbl.lightning_radius:
				top = b.height()
				best = b.global_position + Vector3.UP * top
	return best


## A strike at `pos`: shock damage around it, the bolt, a flash and thunder.
func strike(pos: Vector3) -> void:
	strikes += 1
	var info := DamageInfo.make(WeatherManager.table.lightning_damage, DamageInfo.Type.SHOCK, pos, Vector3.DOWN, null)
	Combat.explode(get_world_3d().direct_space_state, pos, 6.0,
		info, Layers.MECH_HITBOX | Layers.BUILDINGS | Layers.LOW_BUILDINGS | Layers.MONSTER_HITBOX, false)
	VfxManager.spawn(&"electric_arcs", pos, Vector3.UP, 2.0)
	AudioManager.play(&"thunder")
	_draw_bolt(pos)
	_flash = 1.0
	Events.lightning_strike.emit(pos)


func _draw_bolt(to: Vector3) -> void:
	var m := _bolt.mesh as ImmediateMesh
	m.clear_surfaces()
	m.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: RandomNumberGenerator = WeatherManager.rng
	var a: Vector3 = to + Vector3(r.randf_range(-40.0, 40.0), 380.0, r.randf_range(-40.0, 40.0))
	for i: int in 12:
		var f: float = float(i + 1) / 12.0
		var b: Vector3 = a.lerp(to, 1.0 / float(12 - i)) + (Vector3(r.randf_range(-8.0, 8.0), 0.0, r.randf_range(-8.0, 8.0)) if f < 1.0 else Vector3.ZERO)
		for side: Vector3 in [Vector3(0.8, 0.0, 0.0), Vector3(0.0, 0.0, 0.8)]:
			for v: Vector3 in [a - side, a + side, b + side, a - side, b + side, b - side]:
				m.surface_add_vertex(v)
		a = b
	m.surface_end()
	_bolt_left = BOLT_TIME
