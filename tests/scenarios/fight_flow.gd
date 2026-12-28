extends Scenario
## M11 fight flow: the intro (HUD boot, comms, the monster walking in up
## the avenue, mech held) and skipping it; a grapple on a staggered monster
## that tears an arm off with alternating presses; the pile bunker
## finisher on the downed phase 4 monster (lock, charge, thrust, blood on
## the glass, cockpit shake, death; time never slows); the victory screen
## with the stats; and pause.

var lines: Array[String] = []
var grapples: Array = []
var started: bool = false
var won: bool = false


func configure_arena(a: Arena) -> void:
	a.play_intro = true


func run() -> void:
	timeout_sec = 300.0
	GameState.god_mode = true
	var mon: Monster = arena.monster
	var mech: Mech = arena.mech
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	Events.comms.connect(func(text: String, _d: float) -> void: lines.append(text))
	Events.grapple_finished.connect(func(p: StringName, ok: bool) -> void: grapples.append([p, ok]))
	Events.fight_started.connect(func() -> void: started = true)
	Events.fight_won.connect(func() -> void: won = true)

	check(GameState.flow == GameState.Flow.INTRO, "the fight opens on the intro")
	var start_z: float = mon.global_position.z
	pilot.target.move = 1.0
	await wait(3.0)
	check(not mech.controls_enabled and absf(mech.speed) < 0.01, "the mech is held during the intro")
	check(arena.hud.canvas.boot > 0.0 and arena.hud.canvas.boot < 1.0, "the HUD is booting (%.2f)" % arena.hud.canvas.boot)
	await wait(5.0)
	check(arena.hud.canvas.boot >= 1.0, "the HUD has booted")
	check(mon.global_position.z > start_z + 40.0, "the monster walks in (%.0f m)" % (mon.global_position.z - start_z))
	check(lines.size() >= 2, "comms chatter during the intro %s" % [lines])
	check(not started and GameState.fight_time == 0.0, "the fight has not started")
	var skip := InputEventAction.new()
	skip.action = &"skip_intro"
	skip.pressed = true
	Input.parse_input_event(skip)
	await wait(0.2)
	pilot.target.move = 0.0
	check(started and GameState.flow == GameState.Flow.FIGHT and mech.controls_enabled, "skipping starts the fight")
	check(mon.global_position.distance_to(Arena.MONSTER_START) < 2.0, "the monster jumps to its start")

	mon.ai.frozen = true
	await _stand_before(mon, mech, 22.0)
	mon.model.stagger(10.0)
	pilot.aim_node = mon.part_node(&"left_arm")
	var tries: int = 0
	while mech.target_id != &"left_arm" and tries < 20:
		pilot.press(&"cycle_target", 1)
		await get_tree().physics_frame
		tries += 1
	await get_tree().physics_frame
	check(str(mech.prompt.get("text", "")) == "GRAPPLE LEFT ARM", "the grapple prompt shows (%s)" % [mech.prompt])
	pilot.press(&"melee_pressed")
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(mech.grapple.state == MechGrapple.State.GRAPPLE, "melee starts the grapple")
	var melee: bool = true
	var t: float = 0.0
	while mech.grapple.active() and t < 8.0:
		melee = not melee
		pilot.press(&"melee_pressed" if melee else &"alt_left_pressed")
		await wait(0.2)
		t += 0.2
	check(grapples.has([&"left_arm", true]) and bool(mon.model.severed[&"left_arm"]), "alternating presses tear the arm off %s" % [grapples])
	check(t >= 2.5 and t <= 5.5, "the struggle took %.1f s" % t)

	mon.model.phase = 4
	mon.force_core_open()
	var core: Node3D = mon.part_node(&"core")
	Combat.hit(core, DamageInfo.make(1.0e7, DamageInfo.Type.EXPLOSIVE, core.global_position, Vector3.FORWARD, mech))
	check(mon.model.finishable() and not mon.dead, "the phase 4 core hit knocks it down for the finisher")
	await wait(2.0)
	check(str(mech.prompt.get("text", "")) == "FINISHER", "the finisher prompt shows (%s)" % [mech.prompt])
	mech.cockpit.glass_state.wash()  # the hit before has covered it
	var on_glass: float = mech.cockpit.glass_state.blood
	var stood: Vector3 = mech.global_position
	pilot.press(&"alt_left_pressed")
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(GameState.flow == GameState.Flow.FINISHER and mech.grapple.state == MechGrapple.State.FINISHER, "the bunker starts the finisher")
	var shake: float = 0.0
	t = 0.0
	while not mon.dead and t < 6.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		shake = maxf(shake, mech.rig.trauma)
	check(mon.dead and won and GameState.flow == GameState.Flow.WON, "the thrust kills the monster and wins (%.1f s)" % t)
	for i: int in 90:
		await get_tree().physics_frame
		shake = maxf(shake, mech.rig.trauma)
	check(mech.cockpit.glass_state.blood > on_glass + 0.02, "the burst core's blood lands on the glass (%.2f -> %.2f)" % [on_glass, mech.cockpit.glass_state.blood])
	check(mech.global_position.distance_to(stood) > 15.0, "the thrust throws the mech clear of the body (%.0f m)" % mech.global_position.distance_to(stood))
	check(shake >= 0.9 and is_equal_approx(Engine.time_scale, 1.0), "the thrust shakes the cockpit, time keeps its speed (%.2f)" % shake)
	check(grapples.has([&"core", true]), "the finisher reports success")
	await wait(arena.flow.stats.victory_delay + 1.0)
	check(arena.flow.menu.showing_end and arena.flow.menu._title.text.contains("DESTROYED"), "the victory screen shows")
	check(arena.flow.menu._body.text.contains("PARTS SEVERED  1"), "with the stats:\n%s" % arena.flow.menu._body.text)

	arena.flow.set_paused(true)
	await get_tree().process_frame
	check(get_tree().paused and arena.flow.menu._title.text == "PAUSED", "pause stops the game and shows the menu")
	arena.flow.set_paused(false)
	check(not get_tree().paused, "resume")


## Moves the mech `d` m in front of the monster, facing it.
func _stand_before(mon: Monster, mech: Mech, d: float) -> void:
	var fwd: Vector3 = -mon.global_basis.z
	var p: Vector3 = mon.global_position + fwd * d
	mech.global_position = Vector3(p.x, mech.global_position.y, p.z)
	mech.legs_heading = atan2(fwd.x, fwd.z)
	await wait(0.5)
