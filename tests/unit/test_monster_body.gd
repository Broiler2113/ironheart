extends GutTest
## The Monster node: hitboxes route damage with the right hit kind, severed
## parts detach as falling rigid bodies, plates come off, a lost leg
## collapses the body, and the core only dies in phase 4.

var monster: Monster
var debris: Node3D


func before_each() -> void:
	VfxManager.clear()  # sprays from the last test still in the air land nowhere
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


func test_dorsal_plate_hitboxes_do_not_overlap() -> void:
	var boxes: Array[AABB] = []
	for id: StringName in MonsterBody.PLATE_IDS:
		var area: Area3D = monster.body.aim_nodes[id] as Area3D
		var cs: CollisionShape3D = area.get_child(0) as CollisionShape3D
		var shape: BoxShape3D = cs.shape as BoxShape3D
		var xf: Transform3D = monster.body.torso.global_transform.affine_inverse() * area.global_transform
		boxes.append(xf * AABB(-shape.size * 0.5, shape.size))
	for i: int in range(boxes.size() - 1):
		assert_false(boxes[i].intersects(boxes[i + 1]), "plate %d does not overlap plate %d" % [i + 1, i + 2])


func test_core_hitbox_sits_behind_the_rib_cage() -> void:
	var core: Area3D = monster.body.aim_nodes[&"core"] as Area3D
	var to_torso: Transform3D = monster.body.torso.global_transform.affine_inverse()
	var core_z: float = (to_torso * core.global_transform).origin.z
	var rib_z: float = -1000.0
	for rib: Node3D in monster.body.ribs:
		rib_z = maxf(rib_z, (to_torso * rib.global_transform).origin.z)
	assert_gt(core_z, rib_z + 1.0, "the heart is recessed behind the ribs")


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
	var stump: MeshInstance3D = monster.body.stump_mesh(&"left_arm")
	assert_true(stump.visible, "the body's cut face shows")
	var cut: Vector4 = stump.get_instance_shader_parameter(&"cap")
	assert_gt(cut.w, 0.0, "cut faces carry their cross-section disc")
	var caps: int = 0
	for c: Node in rb.get_children():
		var v: Variant = (c as MeshInstance3D).get_instance_shader_parameter(&"cap") if c is MeshInstance3D else null
		if v is Vector4 and (v as Vector4).w > 0.0:
			caps += 1
	assert_eq(caps, 1, "the severed arm takes its own cut face")
	assert_true(monster.body._torn[stump].is_visible_in_tree(), "torn flesh stands out of the stump")
	assert_eq(monster.body._torn.values().filter(func(t: Node3D) -> bool: return rb.is_ancestor_of(t) and t.is_visible_in_tree()).size(), 1, "and out of the arm")
	for a: Area3D in monster.body.hitboxes[&"left_arm"]:
		assert_eq(a.collision_layer, 0, "severed hitboxes are off")
	for c: Dictionary in monster.target_candidates():
		assert_ne(c["id"], &"left_arm", "severed part is no longer targetable")
	assert_true(monster.model.is_staggered())
	var com: Vector3 = rb.global_transform * _shape_center(rb)
	await wait_physics_frames(90)  # thrown up at 3 m/s first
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
	var hp: float = monster.model.hp[&"head"]
	assert_eq(Combat.hit(monster.part_node(&"head"), _hit(100.0)), DamageInfo.Hit.FLESH, "a corpse is still meat")
	assert_eq(monster.model.hp[&"head"], hp, "with no life left to lose")


# --- gore (M9) ---------------------------------------------------------------

func _gore(level: int) -> void:
	Settings.gore = level
	Settings.changed.emit()


func _grew(before: Dictionary, key: StringName) -> int:
	return int(VfxManager.spawned.get(key, 0)) - int(before.get(key, 0))


func test_wounds_follow_part_hp() -> void:
	for id: StringName in [&"head", &"jaw", &"left_arm", &"right_arm", &"left_leg", &"right_leg", &"tail", &"core"]:
		assert_gt((monster.body.skin_meshes[id] as Array).size(), 0, "%s wears the wound shader" % id)
	for id: StringName in MonsterDamageModel.PLATES:
		assert_eq((monster.body.skin_meshes.get(id, []) as Array).size(), 0, "plates are bone, not skin")
	assert_eq(monster.body.wound(&"head"), 0.0)
	Combat.hit(monster.part_node(&"head"), _hit(monster.model.max_hp[&"head"] * 0.4))
	assert_gt(monster.body.wound(&"head"), 0.2)
	assert_almost_eq(monster.body.wound(&"head"), 1.0 - monster.model.fraction(&"head"), 0.001)
	assert_eq(monster.body.wound(&"jaw"), 0.0, "only the hit part opens up")


func test_gore_setting_reaches_skin_and_stumps() -> void:
	var saved: int = Settings.gore
	_gore(Settings.Gore.FULL)
	var skin: ShaderMaterial = ((monster.body.skin_meshes[&"head"] as Array)[0] as MeshInstance3D).material_override as ShaderMaterial
	assert_eq(float(skin.get_shader_parameter(&"gore")), 1.0)
	_gore(Settings.Gore.OFF)
	assert_eq(float(skin.get_shader_parameter(&"gore")), 0.0, "wounds show no flesh with gore Off")
	var before: Dictionary = VfxManager.spawned.duplicate()
	monster.kill_part(&"left_arm")
	var stump: ShaderMaterial = monster.body.stump_mesh(&"left_arm").material_override as ShaderMaterial
	assert_eq(float(stump.get_shader_parameter(&"emission_energy")), 0.0, "the stump reads as capped carapace")
	assert_lt((stump.get_shader_parameter(&"base_color") as Color).r, 0.2)
	for e: StringName in EffectLibrary.ORGANIC:
		assert_eq(_grew(before, e), 0, "no %s when severing with gore Off" % e)
	assert_false(monster.body._torn[monster.body.stump_mesh(&"left_arm")].visible, "and no torn flesh")
	_gore(saved)


func test_a_fist_draws_blood_even_from_the_guarded_core() -> void:
	var saved: int = Settings.gore
	_gore(Settings.Gore.FULL)
	var core: Node3D = monster.part_node(&"core")
	var before: Dictionary = VfxManager.spawned.duplicate()
	Combat.hit(core, _hit(20.0))
	assert_eq(_grew(before, &"spray_fan"), 0, "a round only knocks sparks off it")
	var fist: DamageInfo = _hit(90.0)
	fist.is_melee = true
	Combat.hit(core, fist)
	assert_eq(_grew(before, &"spray_fan"), 1)
	_gore(saved)


func test_hits_scale_their_gore_with_damage() -> void:
	var saved: int = Settings.gore
	_gore(Settings.Gore.FULL)
	var head: Node3D = monster.part_node(&"head")
	var before: Dictionary = VfxManager.spawned.duplicate()
	Combat.hit(head, DamageInfo.make(20.0, DamageInfo.Type.KINETIC, head.global_position, Vector3.FORWARD, null))
	assert_eq(_grew(before, &"spray_puff"), 1)
	assert_eq(_grew(before, &"bone_shards"), 0, "light hits only puff")
	Combat.hit(head, DamageInfo.make(600.0, DamageInfo.Type.KINETIC, head.global_position, Vector3.FORWARD, null))
	assert_eq(_grew(before, &"bone_shards"), 1, "heavy hits break bone")
	assert_eq(_grew(before, &"spray_fan") + _grew(before, &"spray_exit"), 1, "heavy hits spray")
	_gore(saved)


func test_wounds_go_on_bleeding() -> void:
	var saved: int = Settings.gore
	_gore(Settings.Gore.FULL)
	var poured: float = VfxManager.gouts.poured
	var arm: Node3D = monster.body.aim_nodes[&"left_arm"]
	monster.blood.open(&"left_arm", arm, arm.global_position, Vector3.UP, 3.0)
	await wait_physics_frames(40)
	assert_gt(VfxManager.gouts.poured, poured, "the arm bleeds")
	_gore(saved)


## Spec v2 14: hits leave marks on the part's skin; burns char instead of
## opening wounds. The biped is a skinned model: marks sit in bind space on
## every skin material, so they stay put as the body bends.
func test_hits_mark_the_hide() -> void:
	var box: Area3D = monster.body.hitboxes[&"left_arm"][0]
	var at: Vector3 = box.global_position
	Combat.hit(box, DamageInfo.make(60.0, DamageInfo.Type.KINETIC, at, Vector3.FORWARD, null))
	Combat.hit(box, DamageInfo.make(60.0, DamageInfo.Type.FIRE, at + Vector3.UP, Vector3.FORWARD, null))
	assert_eq(monster.body.mark_count(&"left_arm"), 2)
	assert_eq(monster.body.mark_count(&"right_arm"), 0)
	assert_not_null(monster.body.model, "the biped wears a sculpted model")
	for mi: MeshInstance3D in monster.body.skin_meshes[&"left_arm"]:
		var mat := mi.material_override as ShaderMaterial
		assert_eq(int(mat.get_shader_parameter(&"mark_count")), 2)
		var info: PackedVector2Array = mat.get_shader_parameter(&"mark_info")
		assert_eq([int(info[0].y), int(info[1].y)], [DamageMarks.Type.WOUND, DamageMarks.Type.SCORCH])
		var v: Vector4 = (mat.get_shader_parameter(&"marks") as PackedVector4Array)[0]
		assert_almost_eq(Vector3(v.x, v.y, v.z), monster.body.to_local(monster.body.skin_at(box, at, Vector3.FORWARD)), Vector3.ONE * 3.0,
			"in bind space (the body stands near its bind pose)")
