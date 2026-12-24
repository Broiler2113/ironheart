extends GutTest
## The far horizon: a full 360-degree ring of static, non-colliding scenery
## past the smallest map's edge, with a skyline only for urban/dam arenas.


func test_city_horizon_wraps_the_arena() -> void:
	var world := HorizonWorld.new()
	add_child_autofree(world)
	world.setup(HorizonWorld.HALF, BiomeDef.get_def(&"city"), 1)
	var skyline := world.get_node_or_null("Horizon/Skyline") as MeshInstance3D
	var mountains: Node = world.get_node_or_null("Horizon/Mountains")
	assert_not_null(skyline)
	assert_not_null(mountains)
	assert_eq(world.find_children("*", "CollisionObject3D", true, false).size(), 0, "static scenery only")
	assert_eq(mountains.find_children("*", "MeshInstance3D", false, false).size(), 8, "the range's eight sectors")
	var box: AABB = skyline.mesh.get_aabb()
	assert_gt(box.size.x, HorizonWorld.HALF * 2.0, "the skyline spans the whole map on x")
	assert_gt(box.size.z, HorizonWorld.HALF * 2.0, "the skyline spans the whole map on z")
	for part: MeshInstance3D in mountains.find_children("*", "MeshInstance3D", false, false):
		var foot: AABB = part.mesh.get_aabb()
		var reach := Vector2(maxf(-foot.position.x, foot.end.x), maxf(-foot.position.z, foot.end.z))
		assert_gt(maxf(reach.x, reach.y), HorizonWorld.HALF, "%s stands past the edge" % part.name)


func test_natural_biome_keeps_mountains_but_no_city_skyline() -> void:
	var world := HorizonWorld.new()
	add_child_autofree(world)
	world.setup(HorizonWorld.HALF, BiomeDef.get_def(&"forest"), 2)
	assert_null(world.get_node_or_null("Horizon/Skyline"))
	var mountains: Node = world.get_node_or_null("Horizon/Mountains")
	assert_not_null(mountains)
	assert_gt(mountains.get_child_count(), 0)
