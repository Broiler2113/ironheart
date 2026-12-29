class_name WeatherView
extends Node3D
## Draws WeatherManager's weather and time of day (spec v2 12.3): sky, sun,
## fog and ambient light, particles around the mech, the windshield films,
## the city's window lights, and lightning strikes in a storm. In a fight
## it runs the weather clock (WeatherManager.update) while the fight does.

const BOLT_TIME: float = 0.18
const BOLT_SIZE := Vector2(95.0, 380.0)
const FLASH_TIME: float = 0.35
const SUN_YAW: float = -38.0
## The air thickens with the weather's own fog by this share of it, up to this
## much a metre; the plain fog thins out so that this far off (m) it is as before.
const AIR_FOG: float = 0.1
## What the lit streets throw up (on an even white: times its albedo), and its share in the haze.
const UP: float = 2.5
const IN_HAZE: float = 0.12
const AIR_MOST: float = 0.003
const AIR_EVEN: float = 1500.0

var mech: Mech = null
## True in the arena: the weather clock runs only during the fight.
var fight: bool = true
var strikes: int = 0
var _env: Environment = null
var _sun: DirectionalLight3D = null
var _particles: GPUParticles3D = null
var _particle_kind: StringName = &""
var _next_strike: float = -1.0
var _flash: float = 0.0
var _bolt: MeshInstance3D = null
var _bolt_left: float = 0.0
var _stamp: String = ""
var _haze: float = 0.0  ## the weather's fog (a metre), with the air's


func setup(env_nodes: Dictionary, p_mech: Mech) -> void:
	_env = env_nodes["environment"] as Environment
	_sun = env_nodes["sun"] as DirectionalLight3D
	mech = p_mech
	_bolt = MeshInstance3D.new()
	_bolt.name = "Bolt"
	var quad := QuadMesh.new()
	quad.size = BOLT_SIZE
	quad.center_offset.y = BOLT_SIZE.y * 0.5  # its foot strikes the node's spot
	var glare := ShaderMaterial.new()
	glare.shader = load("res://shaders/lightning.gdshader")
	glare.set_shader_parameter(&"strikes", load("res://assets/textures/vfx/lightning_strikes.png"))
	quad.material = glare
	_bolt.mesh = quad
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
			WeatherManager.value(&"glass_dust"), WeatherManager.value(&"glass_snow"), WeatherManager.value(&"glass_fog"),
			mech.get_real_velocity().length())


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"weather_view.process", probe_t0)


func _probed_process(delta: float) -> void:
	_flash = maxf(_flash - delta / FLASH_TIME, 0.0)
	_bolt_left -= delta
	_bolt.visible = _bolt_left > 0.0
	_apply()


## The sky and grading preset (data/art/grading) of a weather at a time of day.
static func sky_key(w_id: StringName, tod: StringName) -> StringName:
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


## Pushes the blended weather into the environment; the sky only when it
## changes (each sky change re-renders its radiance).
func _apply() -> void:
	var w := WeatherManager
	var t: TimeOfDayDef = w.time_def()
	var light: float = w.value(&"light_mult")
	var stamp: String = "%s%s%s%.2f%.2f%s" % [w.weather, w.next_weather, w.time_of_day, w.blend, light, _env.volumetric_fog_enabled]
	if stamp != _stamp:
		_stamp = stamp
		RenderingServer.global_shader_parameter_set(&"weather_wetness", w.rain)  # MasterOrganic: rain on the hide
		RenderingServer.global_shader_parameter_set(&"weather_wind", Vector3(w.wind.x, 0.0, w.wind.y))  # foliage
		var active_w: StringName = w.next_weather if w.blend >= 0.5 else w.weather
		var sky: StringName = sky_key(active_w, w.time_of_day)
		EnvironmentBuilder.set_sky(_env, sky, clampf(0.45 + light * 0.55, 0.25, 1.25))
		GradingPreset.load_preset(sky).apply_grading_only(_env)
		EnvironmentBuilder.set_glow(_env, t.glow_from)
		_sun.rotation_degrees = Vector3(t.sun_pitch, SUN_YAW, 0.0)
		_sun.light_color = t.sun_color
		_sun.light_energy = t.sun_energy * light
		_haze = w.value(&"fog_density") + (w.biome.fog_add if w.biome else 0.0)
		var air: float = minf(t.air + _haze * AIR_FOG, AIR_MOST) if _env.volumetric_fog_enabled else 0.0
		_env.volumetric_fog_density = air
		_env.fog_density = maxf(_haze - air * EnvironmentBuilder.AIR / AIR_EVEN, 0.0)
		# Thin air takes the sky's colour with distance; thick weather hides the sky.
		var thick: float = clampf(_haze / 0.015, 0.0, 1.0)
		_env.fog_aerial_perspective = 0.7 * (1.0 - thick)
		_env.fog_sky_affect = lerpf(0.15, 1.0, smoothstep(0.0025, 0.006, _haze))  # else mountains stand before it paler than it
		# Thick weather fog is gameplay (it hides the monster), so it shows on
		# every quality tier.
		_env.fog_enabled = Settings.quality_preset().fog or _haze > 0.002
		_set_particles(active_w)
	# Every lit street glows up into what stands in it and into the haze (at dusk
	# the daylight left drowns it: the 8th power); the wild has few.
	var up: Color = StreetLamps.COLOR.srgb_to_linear() * UP * pow(t.street_light, 8.0) * w.lights_left() * lerpf(0.15, 1.0, w.biome.traffic if w.biome else 1.0)
	_env.fog_light_color = w.color(&"fog_color") * clampf(t.ambient_energy * 1.4, 0.08, 1.0) + up * IN_HAZE
	_env.ambient_light_energy = t.ambient_energy * lerpf(1.0, light, 0.5) + _flash * 2.0
	set_rim(t, light, _flash)
	RenderingServer.global_shader_parameter_set(&"window_light", Vector2(t.window_glow, w.lights_left()))
	RenderingServer.global_shader_parameter_set(&"street_up", Vector3(up.r, up.g, up.b))
	RenderingServer.global_shader_parameter_set(&"street_light", Vector2(t.street_light, _haze if _env.fog_enabled else 0.0))
	if _particles:
		_particles.amount_ratio = w.value(&"particle_amount") if Settings.weather else 0.0


## The rim light of a time of day under a weather's `light`; lightning throws
## its own (`flash`).
static func set_rim(t: TimeOfDayDef, light: float, flash: float = 0.0) -> void:
	var c: Color = t.rim_color.srgb_to_linear() * t.rim_energy * lerpf(1.0, light, 0.5)
	RenderingServer.global_shader_parameter_set(&"rim_light", Vector3(c.r, c.g, c.b) + Vector3(2.4, 2.8, 4.0) * flash)
	RenderingServer.global_shader_parameter_set(&"rim_from",
		(Basis.from_euler(Vector3(deg_to_rad(t.sun_pitch), deg_to_rad(SUN_YAW), 0.0)).z + Vector3.UP * 0.4).normalized())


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
	_bolt.global_position = to
	((_bolt.mesh as QuadMesh).material as ShaderMaterial).set_shader_parameter(&"which", float(WeatherManager.rng.randi() % 4))
	_bolt_left = BOLT_TIME
