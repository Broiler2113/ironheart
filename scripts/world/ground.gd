class_name Ground
extends RefCounted
## What the maps stand on (spec v2.4 R8): real terrain sets, the slices of
## one pair of texture arrays (tools/fetch_world.py GROUND), on one plane
## (`ground` shader: the biome's two sets in patches), on the streets that
## lie on it (the same shader: roads, or tracks in the wild;
## WorldGen.Pieces.street) and on the city's block slabs (`pad` shader,
## WorldGen.Pieces.pad).

## In fetch_world.py's order; the shaders hold how many metres each covers.
enum Layer { YARD, PAVING, GRASS, LITTER, EARTH, STONES, SAND, MUD, TRACK, ASH, SNOW, SNOWFIELD, BASALT }

const DIR: String = "res://assets/textures/materials/"
## Per biome: what most of it is, what lies on that in patches and how much
## of it that covers. Only the city's streets are paved.
const BIOMES: Dictionary[StringName, Array] = {
	&"city": [Layer.EARTH, Layer.GRASS, 0.5], &"forest": [Layer.LITTER, Layer.GRASS, 0.45], &"swamp": [Layer.MUD, Layer.GRASS, 0.4],
	&"mountains": [Layer.STONES, Layer.GRASS, 0.35], &"dam": [Layer.STONES, Layer.EARTH, 0.4], &"tundra": [Layer.SNOW, Layer.SNOWFIELD, 0.45],
	&"volcanic": [Layer.ASH, Layer.BASALT, 0.4], &"desert": [Layer.SAND, Layer.EARTH, 0.3],
}

static var _pads: ShaderMaterial = null
static var _streets: ShaderMaterial = null


## The plane under a map: `extent` m a side, the city's yards out to `limit`
## m from the middle.
static func plane(extent: float, biome: StringName, limit: float) -> MeshInstance3D:
	var m := _surface(biome)
	m.set_shader_parameter(&"limit", limit)
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(extent, extent)
	mesh.material = m
	var mi := MeshInstance3D.new()
	mi.name = "Surface"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## What the streets wear.
static func streets(biome: StringName) -> ShaderMaterial:
	if _streets == null or _streets.get_meta(&"biome") != biome:
		_streets = _surface(biome)
		_streets.set_meta(&"biome", biome)
		_streets.set_shader_parameter(&"street", true)
	_dress(_streets)
	return _streets


static func _surface(biome: StringName) -> ShaderMaterial:
	var m := worn("ground")
	var how: Array = BIOMES.get(biome, BIOMES[&"city"])
	m.set_shader_parameter(&"marks", load(DIR + "street_marks.jpg"))
	m.set_shader_parameter(&"base", how[0])
	m.set_shader_parameter(&"over", how[1])
	m.set_shader_parameter(&"over_share", how[2])
	m.set_shader_parameter(&"paved", biome == &"city")
	return m


## What the block slabs wear, for the season.
static func pads() -> ShaderMaterial:
	if _pads == null:
		_pads = worn("pad")
	_dress(_pads)
	return _pads


## A shader (its name) on the ground's sets, for the season.
static func worn(shader: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % shader)
	m.set_shader_parameter(&"layers", load(DIR + "ground_albedo.jpg"))
	m.set_shader_parameter(&"layers_normal", load(DIR + "ground_normal.jpg"))
	_dress(m)
	return m


static func _dress(m: ShaderMaterial) -> void:
	RenderingServer.global_shader_parameter_set(&"snow_cover", WeatherManager.season_def().snow_cover)  # the roofs'
	m.set_shader_parameter(&"grass_tint", TreeKit.season_tint())
	m.set_shader_parameter(&"snow", WeatherManager.season_def().snow_cover)
