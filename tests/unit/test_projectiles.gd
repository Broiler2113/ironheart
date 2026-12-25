extends GutTest
## Projectile sweeps: fast rounds hit thin walls (no tunnelling), hitboxes
## route damage through their damage_target, missiles home, shields block.

var pm: ProjectileManager
var impacts: Array = []


class Target extends Node3D:
	var hits: int = 0
	var last: DamageInfo = null

	func take_hit(info: DamageInfo, _collider: Object) -> int:
		hits += 1
		last = info
		return DamageInfo.Hit.FLESH


class Shield extends RefCounted:
	var calls: int = 0

	func intercept_projectile(from: Vector3, to: Vector3, _info: DamageInfo) -> int:
		calls += 1
		return 1 if from.z > -50.0 and to.z <= -50.0 else 0

	func reflect_target() -> Node3D:
		return null


func before_each() -> void:
	impacts.clear()
	pm = ProjectileManager.new()
	add_child_autofree(pm)
	pm.impacted.connect(func(kind: int, collider: Object, pos: Vector3, hit: int) -> void: impacts.append([kind, collider, pos, hit]))


func _wall(z: float, thickness: float, layer: int) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	b.position = Vector3(0.0, 0.0, z)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20.0, 20.0, thickness)
	cs.shape = box
	b.add_child(cs)
	add_child_autofree(b)
	return b


class Mover extends AnimatableBody3D:
	var speed: float = 0.0

	func _physics_process(delta: float) -> void:
		position.z += speed * delta


func _hitbox(target: Node3D, pos: Vector3, radius: float) -> Area3D:
	var area := Area3D.new()
	area.collision_layer = Layers.MONSTER_HITBOX
	area.position = pos
	area.set_meta(&"damage_target", target)
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	cs.shape = sphere
	area.add_child(cs)
	add_child_autofree(area)
	return area


func _info(amount: float = 10.0) -> DamageInfo:
	return DamageInfo.make(amount, DamageInfo.Type.KINETIC, Vector3.ZERO, Vector3.FORWARD, null)


func test_fast_bullet_does_not_tunnel_through_thin_wall() -> void:
	var wall: StaticBody3D = _wall(-120.0, 0.05, Layers.BUILDINGS)
	await wait_physics_frames(2)
	# 3000 m/s moves 50 m per physics frame: 1000x the wall's thickness.
	pm.fire(ProjectileManager.Kind.BULLET, Vector3.ZERO, Vector3(0.0, 0.0, -3000.0), _info(), Layers.PLAYER_SHOTS, 2.0)
	await wait_physics_frames(6)
	assert_eq(impacts.size(), 1)
	if impacts.size() == 1:
		assert_eq(impacts[0][1], wall)
		assert_almost_eq((impacts[0][2] as Vector3).z, -119.975, 0.05, "impact on the wall's near face")
	assert_eq(pm.active_count(), 0)


func test_hitbox_routes_damage_to_target() -> void:
	var target := Target.new()
	add_child_autofree(target)
	var area := Area3D.new()
	area.collision_layer = Layers.MONSTER_HITBOX
	area.position = Vector3(0.0, 0.0, -80.0)
	area.set_meta(&"damage_target", target)
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 2.0
	cs.shape = sphere
	area.add_child(cs)
	add_child_autofree(area)
	await wait_physics_frames(2)
	pm.fire(ProjectileManager.Kind.BULLET, Vector3.ZERO, Vector3(0.0, 0.0, -650.0), _info(9.0), Layers.PLAYER_SHOTS, 2.0)
	await wait_physics_frames(12)
	assert_eq(target.hits, 1)
	assert_eq(impacts.size(), 1)
	if impacts.size() == 1:
		assert_eq(impacts[0][3], DamageInfo.Hit.FLESH)


func test_mask_ignores_other_layers() -> void:
	_wall(-60.0, 1.0, Layers.MONSTER_BODY)
	await wait_physics_frames(2)
	pm.fire(ProjectileManager.Kind.BULLET, Vector3.ZERO, Vector3(0.0, 0.0, -1000.0), _info(), Layers.PLAYER_SHOTS, 0.2)
	await wait_physics_frames(16)
	assert_eq(impacts.size(), 0, "player shots pass through monster bodies (hitboxes take the hits)")
	assert_eq(pm.active_count(), 0, "expired")


func test_homing_missile_turns_onto_target() -> void:
	var target := Target.new()
	add_child_autofree(target)
	var area := Area3D.new()
	area.collision_layer = Layers.MONSTER_HITBOX
	area.position = Vector3(60.0, 0.0, -100.0)
	area.set_meta(&"damage_target", target)
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 3.0
	cs.shape = sphere
	area.add_child(cs)
	add_child_autofree(area)
	await wait_physics_frames(2)
	pm.fire(ProjectileManager.Kind.MISSILE, Vector3.ZERO, Vector3(0.0, 40.0, -20.0), _info(60.0), Layers.PLAYER_SHOTS, 6.0, 0.0, area, 2.6, 150.0)
	await wait_physics_frames(150)
	assert_eq(target.hits, 1, "missile curved onto an off-axis target")


func test_shield_provider_blocks_monster_shots() -> void:
	var shield := Shield.new()
	pm.shield_provider = shield
	pm.fire(ProjectileManager.Kind.ACID, Vector3.ZERO, Vector3(0.0, 0.0, -300.0), _info(), Layers.MONSTER_SHOTS, 2.0)
	pm.fire(ProjectileManager.Kind.BULLET, Vector3.ZERO, Vector3(0.0, 0.0, -300.0), _info(), Layers.PLAYER_SHOTS, 0.1)
	await wait_physics_frames(20)
	assert_eq(impacts.size(), 1, "only the monster shot hits the shield")
	if impacts.size() == 1:
		assert_eq(impacts[0][3], DamageInfo.Hit.SHIELD)
	assert_eq(pm.active_count(), 0)


func test_rounds_hit_plates_closing_at_100_mps() -> void:
	# A 600 m/s round and a 5 cm plate closing at 100 m/s can pass each other
	# between two sweeps unless the sweep starts behind the round. Twelve
	# lanes start their plates 1 m apart, so every phase of the frame is tried.
	var plates: Array[Node3D] = []
	for k: int in 12:
		var b := Mover.new()
		b.sync_to_physics = false
		b.speed = ProjectileManager.CLOSING_SPEED
		b.collision_layer = Layers.BUILDINGS
		b.collision_mask = 0
		b.position = Vector3(30.0 * k, 0.0, -60.0 - float(k))
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(4.0, 4.0, 0.05)
		cs.shape = box
		b.add_child(cs)
		add_child_autofree(b)
		plates.append(b)
	await wait_physics_frames(2)
	for k: int in 12:
		pm.fire(ProjectileManager.Kind.BULLET, Vector3(30.0 * k, 0.0, 0.0), Vector3(0.0, 0.0, -600.0), _info(), Layers.PLAYER_SHOTS, 1.0)
	await wait_physics_frames(20)
	var hit: Array[Object] = []
	for e: Array in impacts:
		hit.append(e[1] as Object)
	for b: Node3D in plates:
		assert_eq(hit.count(b), 1, "lane at x %.0f" % b.position.x)
	assert_eq(pm.active_count(), 0)


func test_shell_bursts_at_the_end_of_its_life() -> void:
	var target := Target.new()
	add_child_autofree(target)
	_hitbox(target, Vector3(0.0, 0.0, -50.0), 2.0)
	await wait_physics_frames(2)
	var info := _info(50.0)
	info.radius = 16.0
	# 380 m/s for six frames: the shell bursts 12 m short of the hitbox.
	pm.fire(ProjectileManager.Kind.SHELL, Vector3.ZERO, Vector3(0.0, 0.0, -380.0), info, Layers.PLAYER_SHOTS, 0.09)
	await wait_physics_frames(12)
	assert_eq(impacts.size(), 1)
	if impacts.size() == 1:
		assert_null(impacts[0][1], "it touched nothing")
	assert_eq(target.hits, 1, "the burst reaches the part anyway")
	assert_lt(target.last.amount if target.last else 0.0, 50.0, "less at a distance")


func test_burning_shots_carry_a_few_lights() -> void:
	for i: int in ProjectileManager.LIT_MOST + 2:
		pm.fire(ProjectileManager.Kind.PLASMA, Vector3(i * 5.0, 40.0, 0.0), Vector3(0.0, 0.0, -100.0), _info(), 0, 5.0)
	pm.fire(ProjectileManager.Kind.BULLET, Vector3(0.0, 40.0, 0.0), Vector3(0.0, 0.0, -100.0), _info(), 0, 5.0)
	pm._update_visuals()
	var on: Array = pm._lamps.filter(func(l: OmniLight3D) -> bool: return l.visible)
	assert_eq(on.size(), ProjectileManager.LIT_MOST, "no more than the cap")
	assert_eq(VfxManager.shot_lights, on.size(), "the light budget knows of them")
	pm.clear()
	pm._update_visuals()
	assert_eq(VfxManager.shot_lights, 0, "out with their shots")
