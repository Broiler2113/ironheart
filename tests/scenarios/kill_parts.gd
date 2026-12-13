extends Scenario
## M3: destroys every monster part in turn with real hits through its
## hitboxes and checks the consequences: jaw and head break, arms and tail
## sever into rigid bodies that land, plates come off and expose the core,
## leg loss collapses the monster (then it gets up), the core holds at
## 1 HP; in phase 4 that floor knocks the monster down and the finisher
## kills it and wins the fight.

var severed: Array[StringName] = []
var died: bool = false


func run() -> void:
	var mon: Monster = arena.monster
	mon.ai.frozen = true
	Events.monster_part_severed.connect(func(id: StringName, _p: Vector3) -> void: severed.append(id))
	Events.monster_died.connect(func() -> void: died = true)
	await wait(1.0)
	await _punch(mon)
	await _missiles_on_plate(mon)
	var health: float = mon.overall_health()

	await _destroy(mon, &"jaw")
	check(mon.model.jaw_broken(), "jaw breaks")
	await _destroy(mon, &"head")
	check(bool(mon.model.broken[&"head"]), "head breaks")

	for id: StringName in [&"left_arm", &"right_arm", &"tail"]:
		await _destroy(mon, id)
		check(severed.has(id), "%s is severed" % id)
		var rb: RigidBody3D = _severed_body(id)
		check(rb != null, "%s detaches as a rigid body" % id)
		await wait(6.0)
		if rb:
			check(rb.global_position.y < 25.0 and rb.linear_velocity.length() < 3.0, "%s falls and settles (y %.1f v %.1f w %.2f sleep %s)" % [id, rb.global_position.y, rb.linear_velocity.length(), rb.angular_velocity.length(), rb.sleeping])

	var core_mult: float = mon.model.core_mult()
	for id: StringName in MonsterDamageModel.PLATES:
		await _destroy(mon, id)
		check(mon.model.core_mult() > core_mult, "%s raises core exposure" % id)
		core_mult = mon.model.core_mult()
	check(mon.model.core_exposed(), "all plates broken exposes the core")

	for id: StringName in MonsterDamageModel.LEGS:
		await wait(mon.model.collapse_left + mon.model.stagger_left + 0.5)
		await _destroy(mon, id)
		check(mon.model.is_collapsed(), "%s loss collapses the monster" % id)
		await wait(2.0)
		check(mon.body.pelvis.position.y < MonsterBody.PELVIS_Y - 12.0, "the body goes down")
	await wait(mon.model.collapse_left + 0.5)
	check(not mon.model.is_collapsed() and mon.model.alive(&"left_leg"), "it gets back up on regrown legs")
	check(mon.overall_health() < health, "overall health dropped (%.2f)" % mon.overall_health())

	_hit_part(mon, &"core", 1.0e7)
	check(not mon.dead and mon.model.alive(&"core"), "the core survives a killing blow before phase 4")
	GameState.phase = 4
	mon.model.phase = 4
	mon.force_core_open()
	_hit_part(mon, &"core", 1.0e7)
	check(not mon.dead and mon.model.finishable(), "in phase 4 the core holds at 1 HP and the monster goes down for the finisher")
	await wait(1.0)
	check(mon.finish(arena.mech.aim_origin()) and died, "the finisher kills the monster")
	check(GameState.flow == GameState.Flow.WON, "the monster dying wins the fight")
	check(mon.overall_health() < 0.1, "overall health near zero (%.3f)" % mon.overall_health())
	await wait(3.0)


## The mech's fists against the real monster: three taps, 26 m out, aimed
## at its hips.
func _punch(mon: Monster) -> void:
	var mech: Mech = arena.mech
	mech.set_controller(ScriptedPilot.new())
	var fwd: Vector3 = -mon.global_basis.z
	var p: Vector3 = mon.global_position + fwd * 26.0
	mech.global_position = Vector3(p.x, mech.global_position.y, p.z)
	mech.legs_heading = atan2(fwd.x, fwd.z)
	mech.input.aim_target = mon.global_position + Vector3(0.0, 22.0, 0.0)
	await wait(1.0)
	var hits: Array[StringName] = []
	var on_hit := func(kind: StringName, _p: Vector3, _d: float) -> void: hits.append(kind)
	Events.hit_confirmed.connect(on_hit)
	var before: float = mon.overall_health()
	for i: int in 3:
		(mech.controller as ScriptedPilot).press(&"melee_pressed")
		await wait(0.2)
	await wait(0.8)
	Events.hit_confirmed.disconnect(on_hit)
	check(hits.size() == 3 and mon.overall_health() < before, "a three-punch combo lands on the monster (%s)" % [hits])
	mech.input.aim_target = Vector3.INF


## A back plate picked with Tab from 60 degrees off the monster's facing:
## the missile trigger keeps it, and the salvo climbs over the body and
## dives onto it.
func _missiles_on_plate(mon: Monster) -> void:
	var mech: Mech = arena.mech
	var pilot := mech.controller as ScriptedPilot
	var dir: Vector3 = (-mon.global_basis.z).rotated(Vector3.UP, deg_to_rad(60.0))
	var p: Vector3 = mon.global_position + dir * 70.0
	mech.global_position = Vector3(p.x, mech.global_position.y, p.z)
	mech.legs_heading = atan2(dir.x, dir.z)
	pilot.aim_node = mon.part_node(&"plate_3")
	await wait(1.0)
	var n: int = 0
	while mech.target_id != &"plate_3" and n < 20:
		pilot.press(&"cycle_target", 1)
		await wait(0.1)
		n += 1
	var dmg: Dictionary = {}
	var on_dmg := func(id: StringName, a: float, _f: float) -> void: dmg[id] = float(dmg.get(id, 0.0)) + a
	Events.monster_part_damaged.connect(on_dmg)
	mech.input.fire_missiles = true
	await wait(2.7)
	var salvo: int = mech.weapons.salvo
	mech.input.fire_missiles = false
	await wait(4.0)
	Events.monster_part_damaged.disconnect(on_dmg)
	pilot.aim_node = null
	check(mech.weapons._launch_target == mon.part_node(&"plate_3"), "a Tab-picked back plate stays the missile target")
	check(float(dmg.get(&"plate_3", 0.0)) >= mech.weapons.missiles.damage * salvo * 0.25, "locked missiles dive onto the back plate (%d missiles: %s)" % [salvo, dmg])


func _destroy(mon: Monster, id: StringName) -> void:
	var n: int = 0
	while mon.model.alive(id) and n < 3000:
		_hit_part(mon, id, 450.0)
		n += 1
		if n % 4 == 0:
			await get_tree().physics_frame
	check(not mon.model.alive(id) or (id == &"core" and mon.dead), "%s destroyed by %d hits" % [id, n])


func _hit_part(mon: Monster, id: StringName, amount: float) -> void:
	var node: Node3D = mon.part_node(id)
	var info := DamageInfo.make(amount, DamageInfo.Type.EXPLOSIVE, node.global_position, -mon.global_basis.z * -1.0, arena.mech)
	info.sever_mult = 1.5
	Combat.hit(node, info)


func _severed_body(id: StringName) -> RigidBody3D:
	for c: Node in arena.get_children():
		if c is RigidBody3D and c.get_meta(&"severed_part", &"") == id:
			return c as RigidBody3D
	return null
