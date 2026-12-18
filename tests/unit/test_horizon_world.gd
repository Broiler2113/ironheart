extends GutTest
## The far horizon: a full 360-degree ring of static, non-colliding scenery
## past the 1.28 km city, with a skyline only for urban/dam arenas.


func test_city_horizon_wraps_the_arena() -> void:
	var world := HorizonWorld.new()
	add_child_autofree(world)
	world.setup(640.0, BiomeDef.get_def(&"city"), 1)
	var skyline: Node = world.get_node_or_null("Horizon/Skyline")
	var mountains: Node = world.get_node_or_null("Horizon/Mountains")
	assert_not_null(skyline)
	assert_not_null(mountains)
	assert_gt(skyline.get_child_count(), 0)
	assert_gt(mountains.get_child_count(), 0)
	for group: Node in [skyline, mountains]:
		for c: Node in group.get_children():
			assert_true(c is MeshInstance3D, "static scenery only")
	var batch: MeshInstance3D = skyline.get_child(0) as MeshInstance3D
	var box: AABB = batch.mesh.get_aabb()
	assert_gt(box.size.x, 1280.0, "the skyline spans the whole city on x")
	assert_gt(box.size.z, 1280.0, "the skyline spans the whole city on z")


func test_natural_biome_keeps_mountains_but_no_city_skyline() -> void:
	var world := HorizonWorld.new()
	add_child_autofree(world)
	world.setup(640.0, BiomeDef.get_def(&"forest"), 2)
	assert_null(world.get_node_or_null("Horizon/Skyline"))
	var mountains: Node = world.get_node_or_null("Horizon/Mountains")
	assert_not_null(mountains)
	assert_gt(mountains.get_child_count(), 0)
