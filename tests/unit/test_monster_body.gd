extends GutTest
## The Monster node: hitboxes route damage with the right hit kind, severed
## parts detach as falling rigid bodies, plates come off, a lost leg
## collapses the body, and the core only dies in phase 4.

var monster: Monster
var debris: Node3D


func before_each() -> void:
	var ground := StaticBody3D.new()
	ground.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(800.0, 2.0, 800.0)
	cs.shape = box
	cs.position = Vector3(0.0, -1.0, 0.0)
	ground.add_child(cs)
	add_child_autofree(ground)
	debris = Node3D.new()
	add_child_autofree(debris)
	monster = Monster.new()
	monster.debris_parent = debris
	add_child_autofree(monster)
	watch_signals(Events)
	await wait_physics_frames(2)


func _hit(amount: float) -> DamageInfo:
	return DamageInfo.make(amount, DamageInfo.Type.KINETIC, Vector3.ZERO, Vector3.FORWARD, null)


func _severed_body(id: StringName) -> RigidBody3D:
	for c: Node in debris.get_children():
		if c is RigidBody3D and c.get_meta(&"severed_part", &"") == id:
			return c as RigidBody3D
	return null


func test_every_part_has_hitboxes_routed_to_the_monster() -> void:
	for id: StringName in monster.model.ids:
		assert_true(monster.body.hitboxes.has(id), "%s has hitboxes" % id)
		assert_not_null(monster.part_node(id), "%s has an aim node" % id)
		for a: Area3D in monster.body.hitboxes[id]:
			assert_eq(a.get_meta(&"damage_target"), monster)
			assert_eq(a.collision_layer, Layers.MONSTER_HITBOX)
	assert_eq(monster.target_candidates().size(), monster.model.ids.size())


func test_hit_kinds_and_weak_points() -> void:
	assert_eq(Combat.hit(monster.part_node(&"head"), _hit(100.0)), DamageInfo.Hit.FLESH)
	var after_skull: float = float(monster.model.hp[&"head"])
	var eye: Area3D = null
	for a: Area3D in monster.body.hitboxes[&"head"]:
		if int(a.get_meta(&"zone_kind", -1)) == DamageInfo.Hit.WEAK:
			eye = a
	assert_not_null(eye, "eyes are weak-point zones")
	assert_eq(Combat.hit(eye, _hit(100.0)), DamageInfo.Hit.WEAK)
	assert_gt(after_skull - float(monster.model.hp[&"head"]), monster.model.max_hp[&"head"] - after_skull, "eyes take more damage")
	assert_eq(Combat.hit(monster.part_node(&"plate_2"), _hit(100.0)), DamageInfo.Hit.ARMOR)
	assert_eq(Combat.hit(monster.part_node(&"core"), _hit(100.0)), DamageInfo.Hit.ARMOR, "protected core reads as armor")
	assert_signal_emitted(Events, "monster_part_damaged")


func test_severed_arm_detaches_as_a_falling_rigid_body() -> void:
	monster.kill_part(&"left_arm")
	var rb: RigidBody3D = _severed_body(&"left_arm")
	assert_not_null(rb, "arm became a rigid body")
	if rb == null:
		return
	assert_false(rb.freeze)
	assert_signal_emitted_with_parameters(Events, "monster_part_severed", [&"left_arm", (monster.body.limb_roots[&"left_arm"] as Node3D).global_position])
	assert_false((monster.body.limb_roots[&"left_arm"] as Node3D).visible, "limb hidden on the monster")
	assert_true((monster.body.stumps[&"left_arm"] as Node3D).visible, "stump shown")
	for a: Area3D in monster.body.hitboxes[&"left_arm"]:
		assert_eq(a.collision_layer, 0, "severed hitboxes are off")
	for c: Dictionary in monster.target_candidates():
		assert_ne(c["id"], &"left_arm", "severed part is no longer targetable")
	assert_true(monster.model.is_staggered())
	var com: Vector3 = rb.global_transform * _shape_center(rb)
	await wait_physics_frames(60)
	assert_lt((rb.global_transform * _shape_center(rb)).y, com.y - 3.0, "it falls")


func _shape_center(rb: RigidBody3D) -> Vector3:
	var sum := Vector3.ZERO
	var n: int = 0
	for c: Node in rb.get_children():
		if c is CollisionShape3D:
			sum += (c as CollisionShape3D).position
			n += 1
	return sum / maxf(float(n), 1.0)


func test_tail_severs_behind_the_first_segment() -> void:
	monster.kill_part(&"tail")
	assert_not_null(_severed_body(&"tail"))
	assert_true(monster.body.tail[0].visible)
	assert_false(monster.body.tail[1].visible)
	assert_lt(monster.model.poise_threshold(), monster.stats.poise_threshold)


func test_broken_plate_comes_off_and_exposes_the_core_more() -> void:
	var before: float = monster.model.core_mult()
	monster.kill_part(&"plate_1")
	assert_false((monster.body.plates[&"plate_1"] as Node3D).visible)
	assert_eq(debris.get_child_count(), 1, "the plate fell off as debris")
	assert_gt(monster.model.core_mult(), before)
	assert_signal_emitted_with_parameters(Events, "monster_part_broken", [&"plate_1"])


func test_leg_loss_collapses_the_body() -> void:
	var standing: float = monster.body.pelvis.position.y
	monster.kill_part(&"left_leg")
	assert_true(monster.model.is_collapsed())
	assert_signal_emitted_with_parameters(Events, "monster_staggered", [true])
	await wait_physics_frames(110)
	assert_lt(monster.body.pelvis.position.y, standing - 12.0, "the monster is down")


func test_core_dies_only_in_phase_four() -> void:
	monster.kill_part(&"core")
	assert_false(monster.dead)
	assert_signal_not_emitted(Events, "monster_died")
	monster.model.phase = 4
	monster.force_core_open()
	assert_eq(Combat.hit(monster.part_node(&"core"), _hit(10.0)), DamageInfo.Hit.WEAK, "open core is a weak point")
	monster.kill_part(&"core")
	assert_true(monster.dead)
	assert_signal_emitted(Events, "monster_died")
	assert_eq(Combat.hit(monster.part_node(&"head"), _hit(100.0)), DamageInfo.Hit.NONE, "no hits after death")
