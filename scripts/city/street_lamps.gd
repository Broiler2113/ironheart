class_name StreetLamps
extends Node3D
## The street lamps of a City (user request: at night they light the
## streets). WorldGen.lamps says where they stand. Round the player they are
## Props of the city's field, to be shot, toppled and shaken, and after dark
## each has a spot light, small and without shadows, drawn out to
## QualityPreset.lamp_reach. From there on a lamp is a point of light and the
## pool it throws on the ground (`lamp_glow.gdshader`, a MultiMesh per
## chunk). By day they are only props.

## Where the light hangs in the lamp's own space (z: over the street) and
## the way it points; what it looks like (light_set_param's units).
const HEAD := Vector3(0.0, 9.4, 0.6)
const TILT: float = 18.0  ## degrees off straight down, towards the street
const COLOR := Color(1.0, 0.68, 0.38)
const ENERGY: float = 48.0
const RANGE: float = 32.0
const CONE: float = 80.0  ## degrees from its axis to its edge
const FALLOFF: float = 1.0
const IN_AIR: float = 3.0  ## how much of that shows in the air (volumetric fog)
const SOFT: float = 0.9
const BATCH: int = 8  ## posts put up in a step

var power: float = 0.0  ## how bright they burn now (TimeOfDayDef.street_light)
var _city: City = null
var _stats: PropStats = null
var _light: RID  ## the one all of them share
var _mesh: ArrayMesh = null
var _posts: Dictionary[Vector2i, Array] = {}  ## chunk -> its Props, in WorldGen.lamps' order
var _glows: Dictionary[Vector2i, MultiMeshInstance3D] = {}
var _dark: Array[Vector2] = []  ## substations that are cut


func setup(city: City) -> void:
	_city = city
	for st: PropStats in city.layout.props:
		if st.kind == PropStats.Kind.LAMP:
			_stats = st
	power = WeatherManager.time_def().street_light
	Prop.bulb(true).emission_energy_multiplier = 5.0 * power
	if power <= 0.0:
		return
	_light = RenderingServer.spot_light_create()
	RenderingServer.light_set_color(_light, COLOR)
	RenderingServer.light_set_param(_light, RenderingServer.LIGHT_PARAM_ENERGY, ENERGY * power)
	RenderingServer.light_set_param(_light, RenderingServer.LIGHT_PARAM_VOLUMETRIC_FOG_ENERGY, IN_AIR)
	RenderingServer.light_set_param(_light, RenderingServer.LIGHT_PARAM_RANGE, RANGE)
	RenderingServer.light_set_param(_light, RenderingServer.LIGHT_PARAM_ATTENUATION, FALLOFF)
	RenderingServer.light_set_param(_light, RenderingServer.LIGHT_PARAM_SPOT_ANGLE, CONE)
	RenderingServer.light_set_param(_light, RenderingServer.LIGHT_PARAM_SPOT_ATTENUATION, SOFT)
	RenderingServer.light_set_cull_mask(_light, ~Layers.RENDER_CABIN & 0xFFFFFFFF)
	RenderingServer.light_set_bake_mode(_light, RenderingServer.LIGHT_BAKE_DISABLED)
	_mesh = _quads()
	_on_settings_changed()
	Settings.changed.connect(_on_settings_changed)


func _on_settings_changed() -> void:
	var reach: float = Settings.quality_preset().lamp_reach
	RenderingServer.light_set_distance_fade(_light, true, reach * 0.75, reach, reach * 0.25)
	(_mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter(&"reach", reach)


## The light's place in a lamp's own space (a light shines along its -z).
static func head() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-90.0 - TILT)), HEAD)


## What a lamp is from afar: two quads (see the shader).
static func _quads() -> ArrayMesh:
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	for kind: int in 2:
		for c: Vector2 in [Vector2(-1.0, -1.0), Vector2(1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, -1.0), Vector2(-1.0, 1.0), Vector2(1.0, 1.0)]:
			verts.append(Vector3(c.x, c.y, kind))
	a[Mesh.ARRAY_VERTEX] = verts
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/lamp_glow.gdshader")
	mat.set_shader_parameter(&"color", COLOR)
	mat.set_shader_parameter(&"energy", ENERGY)
	mat.set_shader_parameter(&"beam", Vector4(RANGE, cos(deg_to_rad(CONE)), FALLOFF, SOFT))
	mat.set_shader_parameter(&"axis", -head().basis.z)
	mat.set_shader_parameter(&"height", HEAD.y)
	m.surface_set_material(0, mat)
	return m


## One step towards what chunk `key` should show of its lamps (`spots`:
## WorldGen.lamps); false when it does. The posts put up near by stay.
func step(key: Vector2i, spots: PackedVector3Array, near: bool) -> bool:
	if spots.is_empty() or _stats == null:
		return false
	if power > 0.0 and not _glows.has(key):
		_glow(key, spots)
		return true
	if not _posts.has(key):
		_posts[key] = []
	var posts: Array = _posts[key]
	if not near or posts.size() == spots.size():
		return false
	for i: int in range(posts.size(), mini(posts.size() + BATCH, spots.size())):
		var s: Vector3 = spots[i]
		var p: Prop = _city.prop_field.add(_stats, _city, Color.WHITE, hash(s), Vector3(s.x, 0.0, s.y), s.z)
		posts.append(p)
		p.lit = not is_dark(Vector2(s.x, s.y))
		if power > 0.0:
			p.light = RenderingServer.instance_create2(_light, get_world_3d().scenario)
	if posts.size() == spots.size():
		_city.prop_field.build()
	return true


## Chunk `key` is out of sight.
func drop(key: Vector2i) -> void:
	if _glows.has(key):
		_glows[key].queue_free()
		_glows.erase(key)


func _glow(key: Vector2i, spots: PackedVector3Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _mesh
	mm.instance_count = spots.size()
	var box := AABB(Vector3(spots[0].x, 0.0, spots[0].y), Vector3.ZERO)
	var posts: Array = _posts.get(key, [])
	for i: int in spots.size():
		var s: Vector3 = spots[i]
		var at := Vector3(s.x, 0.0, s.y)
		box = box.expand(at)
		var on: bool = (posts[i] as Prop).lit if i < posts.size() else not is_dark(Vector2(s.x, s.y))
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, s.z) if on else Basis.from_scale(Vector3.ZERO), at))
	mm.custom_aabb = AABB(box.position - Vector3(RANGE, 1.0, RANGE), box.size + Vector3(RANGE * 2.0, 12.0, RANGE * 2.0))
	var mi := MultiMeshInstance3D.new()
	mi.name = "Glow%d_%d" % [key.x, key.y]
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers |= Layers.RENDER_MIRROR
	add_child(mi)
	_glows[key] = mi


## `p` broke or lost its power: from afar it is dark too.
func went_out(p: Prop) -> void:
	for key: Vector2i in _glows:
		var i: int = (_posts.get(key, []) as Array).find(p)
		if i >= 0:
			_glows[key].multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), p.position))
			return


func is_dark(at: Vector2) -> bool:
	return _dark.any(func(s: Vector2) -> bool: return s.distance_to(at) < _city.layout.substation_range)


## The substation at `at` is cut: the lamps it fed go out.
func black_out(at: Vector2) -> void:
	_dark.append(at)
	for key: Vector2i in _posts:
		for p: Prop in _posts[key]:
			if p.lit and is_dark(Vector2(p.position.x, p.position.z)):
				p.set_lit(false)
	for key: Vector2i in _glows:  # and those that never were more than a glow
		var mm: MultiMesh = _glows[key].multimesh
		for i: int in range((_posts.get(key, []) as Array).size(), mm.instance_count):
			var o: Vector3 = mm.get_instance_transform(i).origin
			if is_dark(Vector2(o.x, o.z)):
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), o))


func _exit_tree() -> void:
	if _light.is_valid():
		RenderingServer.free_rid(_light)
		_light = RID()
