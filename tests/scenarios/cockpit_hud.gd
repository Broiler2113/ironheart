extends Scenario
## M8: the cockpit and HUD run on live data. Each console screen follows the
## game (damage schematic, radar, monster status, power / heat) and turns
## to static under an EMP; the windshield takes cracks and fluids and the
## wiper clears the fluids; the interior lighting follows the alert state;
## the HUD shows the objective, comms and threat arrows, and degrades with
## sensor damage while the radar gets noisy, then goes blank. M10: cracks
## in the glass open the External bus low-pass.

var mech: Mech = null


func run() -> void:
	timeout_sec = 120.0
	arena.monster.ai.frozen = true
	mech = arena.mech
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	var cp: Cockpit = mech.cockpit
	var canvas: HudCanvas = arena.hud.canvas
	await wait(0.3)
	var screens: Dictionary = {}
	for s: CockpitScreen in cp.screens:
		screens[s.kind] = s
	check(screens.size() == 4, "four console screens")
	check(canvas.objective != "", "the objective is shown (%s)" % canvas.objective)
	check(canvas.comms_text().begins_with("CONTROL"), "fight start comms (%s)" % canvas.comms_text())

	var sch: CockpitScreen = screens[CockpitScreen.Kind.SCHEMATIC]
	check(is_equal_approx(float(sch.data["parts"][&"legs"]), 1.0), "schematic: legs intact")
	_hp(&"legs", 0.4)
	await wait(0.1)
	check(is_equal_approx(float(sch.data["parts"][&"legs"]), 0.4), "schematic: legs at %.2f" % float(sch.data["parts"][&"legs"]))

	var radar: CockpitScreen = screens[CockpitScreen.Kind.RADAR]
	var mon: Monster = arena.monster
	var dist: float = Vector2(mon.global_position.x - mech.global_position.x, mon.global_position.z - mech.global_position.z).length()
	check(absf((radar.data["monster"] as Vector2).length() - dist) < 1.0, "radar: monster at %.0f m" % dist)
	var yaw: float = mech.torso_world_yaw()
	mon.global_position = mech.global_position + Vector3(cos(yaw), 0.0, -sin(yaw)) * 100.0
	await wait(0.1)
	var blip: Vector2 = radar.data["monster"]
	check(blip.x > 90.0 and absf(blip.y) < 10.0, "radar: the blip follows the monster to the right (%s)" % blip)
	var standing: int = arena.city.buildings.filter(func(b: Building) -> bool: return b.grid.alive_count > 0).size()
	check((radar.data["buildings"] as Array).size() == standing, "radar: %d buildings" % standing)
	check((radar.data["hazards"] as Array).size() == 10, "radar: the 10 explosive hazards (%d)" % (radar.data["hazards"] as Array).size())

	var ms: CockpitScreen = screens[CockpitScreen.Kind.MONSTER]
	mon.kill_part(&"tail")
	await wait(0.1)
	var tail: Array = (ms.data["rows"] as Array).filter(func(r: Array) -> bool: return r[0] == "TAIL")
	check(tail.size() == 1 and tail[0][2] == "SEVERED", "monster status: tail severed (%s)" % [tail])

	var pw: CockpitScreen = screens[CockpitScreen.Kind.POWER]
	var alloc: Vector3 = pw.data["alloc"]
	mech.power.select(PowerSystem.Preset.WEAPONS)
	mech.heat.add(mech.heat.max_heat * 0.5)
	await wait(1.0)
	check((pw.data["alloc"] as Vector3).x > alloc.x + 0.1, "power: the weapons preset shows (%s)" % pw.data["alloc"])
	check(float(pw.data["heat"]) > 0.3, "power: heat %.2f" % float(pw.data["heat"]))

	Events.emp_hit.emit(0.5)
	await wait(0.05)
	check(cp.screens.all(func(s: CockpitScreen) -> bool: return s.emp_active()), "an EMP turns every screen to static")
	await wait(0.6)
	check(not cp.screens.any(func(s: CockpitScreen) -> bool: return s.emp_active()), "and they come back")

	var muffled: float = AudioManager.external_cutoff()
	check(is_equal_approx(muffled, AudioManager.bank.muffled_cutoff_hz), "intact glass muffles the outside (%.0f Hz)" % muffled)
	Events.glass_impact.emit(Vector2(0.4, 0.5), 0.6)
	Events.glass_splatter.emit(&"blood", 0.6)
	Events.glass_splatter.emit(&"acid", 0.4)
	await wait(0.05)
	var glass: GlassState = cp.glass_state
	check(glass.cracks.size() == 1 and glass.blood > 0.5 and glass.acid > 0.3, "the glass cracks and takes blood and acid")
	check(AudioManager.external_cutoff() > muffled * 1.2, "the crack lets outside sound in (low-pass %.0f Hz)" % AudioManager.external_cutoff())
	pilot.press(&"wipe_pressed")
	await wait(1.2)
	check(glass.is_clean() and glass.streaks > 0.0 and glass.cracks.size() == 1, "the wiper clears the fluids, leaves blood streaks, not the crack")
	Events.hit_confirmed.emit(&"flesh", cp.global_position + Vector3(0.0, 0.0, -20.0), 900.0)
	Events.hit_confirmed.emit(&"armor", cp.global_position + Vector3(0.0, 0.0, -20.0), 900.0)
	check(glass.blood > 0.1, "flesh struck at close range spatters the glass (%.2f)" % glass.blood)
	Events.hit_confirmed.emit(&"flesh", cp.global_position + Vector3(0.0, 0.0, -200.0), 900.0)
	var near_only: float = glass.blood
	var gore: int = Settings.gore
	Settings.gore = Settings.Gore.OFF
	Settings.changed.emit()
	check(glass.blood == 0.0 and glass.streaks == 0.0, "gore Off washes blood off the glass")
	Events.glass_splatter.emit(&"blood", 0.6)
	Events.hit_confirmed.emit(&"flesh", cp.global_position + Vector3(0.0, 0.0, -20.0), 900.0)
	check(glass.blood == 0.0 and near_only < 0.4, "and none lands while it is Off")
	Settings.gore = gore
	Settings.changed.emit()

	check(cp.alert == MechIntegrity.Alert.WARNING, "damaged legs: amber warning")
	_hp(&"reactor", 0.3)
	await wait(0.1)
	check(cp.alert == MechIntegrity.Alert.LEAK and cp.interior_light.light_color == Cockpit.LIGHT_LEAK, "reactor leak lighting")
	_hp(&"cockpit", 0.3)
	await wait(0.1)
	check(cp.alert == MechIntegrity.Alert.CRITICAL and cp.interior_light.light_color == Cockpit.LIGHT_CRIT, "critical lighting")

	Events.monster_telegraph.emit(&"claw_swipe", mech.global_position + Vector3(60.0, 0.0, 0.0))
	await wait(0.05)
	check(canvas.threats.size() == 1, "a threat arrow for the telegraph")
	Events.comms.emit("TEST: line", 1.0)
	var t: float = 0.0
	while canvas.comms_text() != "TEST: line" and t < 20.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	check(canvas.comms_text() == "TEST: line", "comms lines queue up and show in turn (after %.1f s)" % t)

	_hp(&"sensors", 0.1)
	await wait(0.1)
	check(arena.hud.degradation > 0.4 and float(radar.data["noise"]) > 0.4, "damaged sensors: HUD %.2f, radar noise %.2f" % [arena.hud.degradation, float(radar.data["noise"])])
	_hp(&"sensors", 0.0)
	await wait(0.1)
	check(arena.hud.degradation == 1.0 and bool(radar.data["blank"]), "destroyed sensors: full distortion, radar blank")


func _hp(c: StringName, frac: float) -> void:
	mech.integrity.hp[c] = mech.integrity.max_hp(c) * frac
