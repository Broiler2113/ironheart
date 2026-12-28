extends Scenario
## M9: the death sequence. Wounds burst open one by one, a limb tears off,
## then the body topples sideways onto the city: the building on the fall
## side is crushed and a large pool spreads where it lands.

var landed: Vector3 = Vector3.INF
var died_at: float = -1.0
var landed_at: float = -1.0


func run() -> void:
	timeout_sec = 60.0
	GameState.god_mode = true
	Settings.gore = Settings.Gore.FULL
	Settings.changed.emit()
	var monster: Monster = arena.monster
	monster.ai.frozen = true
	await wait(0.5)
	var city: City = arena.city
	var side_x: Vector3 = monster.global_basis.x
	var left: Building = _add(city, Vector3(monster.global_position.x, 0.0, monster.global_position.z) - side_x * 28.0)
	var right: Building = _add(city, Vector3(monster.global_position.x, 0.0, monster.global_position.z) + side_x * 28.0)
	var cells_before: Array[int] = [_alive(left), _alive(right)]
	var pools_before: float = VfxManager.flow.pooled
	Events.monster_died.connect(func() -> void: died_at = _now())
	Events.monster_landed.connect(func(p: Vector3) -> void:
		landed = p
		landed_at = _now())

	monster.model.phase = 4
	monster.force_core_open()
	monster.kill_part(&"core")
	check(monster.dead and died_at >= 0.0, "the core kill ends the fight")
	var s: MonsterStats = monster.stats
	var limit: float = _now() + s.death_fall_start + s.death_fall_time + 2.0
	while landed == Vector3.INF and _now() < limit:
		await get_tree().physics_frame
	check(landed != Vector3.INF, "the body lands")
	var took: float = landed_at - died_at
	check(absf(took - (s.death_fall_start + s.death_fall_time)) < 0.3, "it lands at the end of the sequence (%.1f s)" % took)
	var burst: int = 0
	for id: StringName in monster.body.skin_meshes:
		if monster.body.wound(id) >= 1.0:
			burst += 1
	check(burst >= 3, "wounds burst open (%d parts)" % burst)
	var torn: int = 0
	for c: Node in monster.get_parent().get_children():
		if c is RigidBody3D and c.has_meta(&"severed_part"):
			torn += 1
	check(torn == 1, "one limb tears off on the way down (%d)" % torn)
	check(absf(absf(monster.body.rotation.z) - Monster.DEATH_LEAN) < 0.01, "the body lies on its side")
	await wait(1.0)
	var fall_side: int = 1 if monster.body.rotation.z < 0.0 else 0
	var lost: Array[int] = [cells_before[0] - _alive(left), cells_before[1] - _alive(right)]
	check(lost[fall_side] >= 6, "the building it falls on is crushed (%d cells)" % lost[fall_side])
	check(lost[1 - fall_side] * 4 < lost[fall_side], "the other side is hardly touched, by a limb flung out (%d cells)" % lost[1 - fall_side])
	check(VfxManager.flow.pooled > pools_before, "a pool spreads where it lands (%.1f m3)" % (VfxManager.flow.pooled - pools_before))


## Game time: --fixed-fps runs faster than the wall clock.
func _now() -> float:
	return float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)


func _alive(b: Building) -> int:
	var n: int = 0
	for i: int in b.grid.size():
		n += int(b.grid.is_alive(i))
	return n


func _add(city: City, pos: Vector3) -> Building:
	var b := Building.new()
	city.add_child(b)
	b.setup({"archetype": load("res://data/city/building_archetype_warehouse.tres"), "pos": pos,
		"nx": 5, "ny": 3, "nz": 5, "seed": 7}, city.layout, city)
	city.buildings.append(b)
	return b
