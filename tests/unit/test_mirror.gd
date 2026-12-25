extends GutTest
## MirrorView: its camera's picture, read from right to left, shows a thing
## where the eye sees its reflection; it is taken for water in reach and in
## sight, else for streets in the rain, else not at all.

const LEVEL: float = 3.0


class Pond extends BiomeWorld:
	func waters() -> Array[Array]:
		return [[LEVEL, Rect2(-20.0, -20.0, 40.0, 40.0), true]]


var _cam: Camera3D
var _mirror: MirrorView


func before_each() -> void:
	_cam = Camera3D.new()
	_cam.fov = 70.0
	add_child_autofree(_cam)
	_cam.make_current()
	_mirror = MirrorView.new()
	autofree(_mirror)


func after_each() -> void:
	GameState.biome = null
	WeatherManager.set_plan(&"clear", &"summer", &"day")


func test_a_reflection_is_seen_where_it_belongs() -> void:
	_cam.look_at_from_position(Vector3(4.0, 21.0, 60.0), Vector3(-9.0, 6.0, 0.0))
	var eye: Transform3D = _cam.global_transform
	var size: Vector2 = get_viewport().get_visible_rect().size
	for p: Vector3 in [Vector3(-20.0, 14.0, -30.0), Vector3(12.0, 40.0, -80.0), Vector3(0.0, 5.0, 10.0)]:
		_cam.global_transform = eye
		var seen: Vector2 = _cam.unproject_position(Vector3(p.x, 2.0 * LEVEL - p.y, p.z)) / size
		_cam.global_transform = MirrorView.turned_over(eye, LEVEL)
		var taken: Vector2 = _cam.unproject_position(p) / size
		assert_almost_eq(Vector2(1.0 - taken.x, taken.y), seen, Vector2(0.001, 0.001), "%s" % p)


func test_water_in_reach_and_in_sight_is_mirrored() -> void:
	var pond := Pond.new()
	autofree(pond)
	pond.def = load("res://data/world/biomes/forest.tres") as BiomeDef
	GameState.biome = pond
	_cam.look_at_from_position(Vector3(0.0, 20.0, 90.0), Vector3.ZERO)
	assert_eq(_mirror.pick(_cam), Vector2(LEVEL, 1.0))
	_cam.look_at_from_position(Vector3(0.0, 20.0, 90.0), Vector3(0.0, 20.0, 300.0))
	assert_eq(_mirror.pick(_cam).y, 0.0, "behind the camera")
	_cam.look_at_from_position(Vector3(0.0, 20.0, 900.0), Vector3.ZERO)
	assert_eq(_mirror.pick(_cam).y, 0.0, "too far")
	_cam.look_at_from_position(Vector3(0.0, 1.0, 90.0), Vector3.ZERO)
	assert_eq(_mirror.pick(_cam).y, 0.0, "from under it")


func test_streets_are_mirrored_in_the_rain() -> void:
	_cam.look_at_from_position(Vector3(0.0, 20.0, 90.0), Vector3.ZERO)
	WeatherManager.set_plan(&"clear", &"summer", &"day")
	assert_eq(_mirror.pick(_cam).y, 0.0, "dry")
	WeatherManager.set_plan(&"rain", &"summer", &"day")
	assert_eq(_mirror.pick(_cam), Vector2(0.0, 1.0))
	_cam.look_at_from_position(Vector3(0.0, 20.0, 90.0), Vector3(0.0, 200.0, 0.0))
	assert_eq(_mirror.pick(_cam).y, 0.0, "looking at the sky")
