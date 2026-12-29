extends Scenario
## Spec v2.1 X2 (replaces v2 M8 HUD): the cockpit runs 7 diegetic screens S1..S7
## plus the glass-projected HUD (zero flat overlay, zero enemy health displays).
## Verifies live S1..S7 data, EMP static, glass cracks & wiper, exterior low-pass,
## interior lighting alerts, glass projection + strut occlusion, sensor degradation,
## and non-numeric enemy analysis / condition events.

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
	var hud_node: Node = arena.hud
	check(not (hud_node is CanvasLayer), "no flat CanvasLayer HUD overlay in missions")
	check(cp.screens.size() == 7, "seven required cockpit screens S1..S7 (%d)" % cp.screens.size())
	check(canvas.objective != "", "the objective is shown (%s)" % canvas.objective)
	check(canvas.comms_text().contains(": "), "fight start comms (%s)" % canvas.comms_text())

	var s1: CockpitScreen = cp.screen_by_id(&"S1")
	check(is_equal_approx(float(s1.data["parts"][&"legs"]), 1.0), "S1 schematic: legs intact")
	_hp(&"legs", 0.4)
	await wait(0.1)
	check(is_equal_approx(float(s1.data["parts"][&"legs"]), 0.4), "S1 schematic: legs at %.2f" % float(s1.data["parts"][&"legs"]))

	var s2: CockpitScreen = cp.screen_by_id(&"S2")
	var mon: Monster = arena.monster
	var dist: float = Vector2(mon.global_position.x - mech.global_position.x, mon.global_position.z - mech.global_position.z).length()
	check(absf((s2.data["monster"] as Vector2).length() - dist) < 1.0, "S2 tactical: monster at %.0f m" % dist)
	var yaw: float = mech.torso_world_yaw()
	mon.global_position = mech.global_position + Vector3(cos(yaw), 0.0, -sin(yaw)) * 160.0  # too far off for its own blood to get here
	await wait(0.1)
	var blip: Vector2 = s2.data["monster"]
	check(blip.x > 150.0 and absf(blip.y) < 10.0, "S2 tactical: blip tracks monster right (%s)" % blip)
	var standing: int = arena.city.buildings.filter(func(b: Building) -> bool: return not b.destroyed).size()
	check((s2.data["map"] as CityMap).size() == standing, "S2 tactical: the %d standing buildings (%d)" % [standing, (s2.data["map"] as CityMap).size()])
	check((s2.data["hazards"] as Array).size() == 10, "S2 tactical: 10 hazards (%d)" % (s2.data["hazards"] as Array).size())

	var s3: CockpitScreen = cp.screen_by_id(&"S3")
	mon.kill_part(&"tail")
	await wait(0.1)
	check(not s3.data.has("health"), "S3 analysis: ZERO enemy health key")
	var tail: Array = (s3.data["rows"] as Array).filter(func(r: Array) -> bool: return str(r[0]) == "TAIL")
	check(tail.size() == 1 and str(tail[0][1]) == "SEVERED", "S3 analysis: tail qualitative state SEVERED (%s)" % [tail])

	var s4: CockpitScreen = cp.screen_by_id(&"S4")
	var alloc: Vector3 = s4.data["alloc"]
	mech.power.select(PowerSystem.Preset.WEAPONS)
	mech.heat.add(mech.heat.max_heat * 0.5)
	await wait(1.0)
	check((s4.data["alloc"] as Vector3).x > alloc.x + 0.1, "S4 systems: weapons preset shows (%s)" % s4.data["alloc"])
	check(float(s4.data["heat"]) > 0.3, "S4 systems: heat %.2f" % float(s4.data["heat"]))

	var s5: CockpitScreen = cp.screen_by_id(&"S5")
	var s6: CockpitScreen = cp.screen_by_id(&"S6")
	var s7: CockpitScreen = cp.screen_by_id(&"S7")
	check(str(s5.data["objective"]) != "", "S5 comms: shows live objective")
	check(s6.data.has("slots"), "S6 support: shows deck status")
	check(int(s7.data["bpm"]) >= 58, "S7 feed: live pilot vitals BPM (%d)" % int(s7.data["bpm"]))

	# Glass projection test: pane center hits glass; point behind physical strut is occluded.
	var pane_dir: Vector3 = (cp.glass_regions[0].local_center - cp.eye_position).normalized()
	var ahead_world: Vector3 = cp.to_global(cp.eye_position + pane_dir * 50.0)
	var p_ahead: Dictionary = cp.project_world_to_glass(ahead_world, cp.to_global(cp.eye_position))
	check(bool(p_ahead["visible"]) and not bool(p_ahead["occluded_by_strut"]), "glass projection: center target visible on glass")
	var strut_dir: Vector3 = (cp.strut_boxes[0].get_center() - cp.eye_position).normalized()
	var behind_strut: Vector3 = cp.to_global(cp.eye_position + strut_dir * 50.0)
	var p_strut: Dictionary = cp.project_world_to_glass(behind_strut, cp.to_global(cp.eye_position))
	check(not bool(p_strut["visible"]) and bool(p_strut["occluded_by_strut"]), "glass projection: physical strut occludes target behind it")

	Events.emp_hit.emit(0.5)
	await wait(0.05)
	check(cp.screens.all(func(s: CockpitScreen) -> bool: return s.emp_active()), "an EMP turns all 7 screens to static")
	await wait(0.6)
	check(not cp.screens.any(func(s: CockpitScreen) -> bool: return s.emp_active()), "and they come back")

	var muffled: float = AudioManager.external_cutoff()
	check(is_equal_approx(muffled, AudioManager.bank.muffled_cutoff_hz), "intact glass muffles the outside (%.0f Hz)" % muffled)
	Events.glass_impact.emit(Vector2(0.4, 0.5), 0.6)
	Events.glass_splatter.emit(&"blood", 0.6)
	Events.glass_splatter.emit(&"acid", 0.4)
	await wait(0.3)
	var glass: GlassState = cp.glass_state
	check(glass.cracks.size() == 1 and glass.blood > 0.03 and glass.acid > 0.02, "the glass cracks and takes blood and acid")
	check(AudioManager.external_cutoff() > muffled * 1.2, "the crack lets outside sound in (low-pass %.0f Hz)" % AudioManager.external_cutoff())
	pilot.press(&"wipe_pressed")
	await wait(1.2)
	check(glass.blood < 0.05 and glass.acid < 0.01 and glass.cracks.size() == 1, "the wiper clears the fluids (but for what runs down after the blade), not the crack (blood %.4f acid %.4f dirt %.4f dust %.4f)" % [glass.blood, glass.acid, glass.dirt, glass.dust])
	AudioManager._last.clear()
	var ahead: Vector3 = -cp.global_basis.z
	glass.wash()
	for i: int in 4:
		VfxManager.spray(&"fan", cp.global_position + ahead * 20.0, -ahead, 2.0)
	check(glass.blood < 0.001, "blood that bursts out 20 m away is still in the air")
	await wait(2.0)
	check(glass.blood > 0.05, "then it lands on the glass (%.2f)" % glass.blood)
	for id: StringName in [&"glass_splat", &"glass_patter", &"hull_splat", &"glass_drip"]:
		check(AudioManager._last.has(id), "and is heard: %s" % id)
	pilot.press(&"wipe_pressed")
	await wait(1.2)
	await wait(1.0)
	VfxManager.gouts.clear()  # what was flung high comes down late
	var left: float = glass.blood
	for i: int in 4:
		VfxManager.spray(&"fan", cp.global_position + ahead * 200.0, -ahead, 2.0)
	await wait(4.0)
	check(glass.blood < left + 0.001, "none comes from 200 m away (blood %.4f, was %.4f)" % [glass.blood, left])
	var pool: DebrisPool = arena.city.debris
	var flesh: int = pool.looks.find_custom(func(l: DebrisPool.Look) -> bool: return l.soft)
	var pane: GlassRegion = cp.glass_regions[0]
	var window: Vector3 = cp.to_global(pane.local_center)
	pool.launch(Transform3D(Basis.IDENTITY, window + ahead * 10.0 + Vector3.UP * (0.5 * BloodGouts.GRAVITY * 0.4 * 0.4)), Vector3.ONE * 0.5, ahead * -25.0 + mech.velocity, Color.WHITE, null, flesh)
	await wait(0.7)
	check(AudioManager._last.has(&"flesh_slap") and glass.blood > left, "a shred of flesh slaps against the window (blood %.4f, was %.4f)" % [glass.blood, left])
	var inside: int = 0
	for f: ShredFlight.Flock in pool.shreds._flocks.values():
		for i: int in f.mm.visible_instance_count:
			inside += int(cp.to_local(pool.to_global(f.mm.get_instance_transform(i).origin)).length() < 1.5)
	check(inside == 0, "and stays outside")
	Events.glass_splatter.emit(&"blood", 0.3)
	var gore: int = Settings.gore
	Settings.gore = Settings.Gore.OFF
	Settings.changed.emit()
	check(glass.blood < 0.001, "gore Off washes blood off the glass")
	Events.glass_splatter.emit(&"blood", 0.6)
	VfxManager.spray(&"fan", cp.global_position + ahead * 20.0, -ahead, 2.0)
	await wait(2.0)
	check(glass.blood < 0.001, "and none lands while it is Off")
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
	check(canvas.comms_text() == "TEST: line", "a comms line shows (after %.1f s)" % t)
	# Adaptive density (spec v2.6 4.6): nothing near, then a spike, then calm.
	arena.monster.ai.frozen = true
	arena.monster.global_position = mech.global_position + Vector3(600.0, 0.0, 0.0)
	canvas.threats.clear()
	await wait(6.0)
	check(canvas.fade_of(&"glass.part_frames") == 1.0, "calm: everything on the glass (density %.2f)" % canvas.attention.density)
	for i: int in 3:
		Events.mech_damaged.emit(&"torso", 200.0, DamageInfo.Type.KINETIC, mech.global_position)
	Events.monster_telegraph.emit(&"claw_swipe", mech.global_position)
	await wait(1.5)
	check(canvas.fade_of(&"glass.compass") == 0.0 and canvas.fade_of(&"glass.reticle") == 1.0, "a blow leaves the essentials within 1.5 s (density %.2f)" % canvas.attention.density)
	check(Comms.intensity > 0.5, "the radio hears how hectic it is (%.2f)" % Comms.intensity)
	pilot.target.peek = true
	await wait(0.1)
	check(canvas.fade_of(&"glass.compass") == 1.0, "a peek shows all of it")
	pilot.target.peek = false
	canvas.threats.clear()
	await wait(6.0)
	check(canvas.fade_of(&"glass.part_frames") == 1.0, "and calm brings it back within 6 s (density %.2f)" % canvas.attention.density)

	_hp(&"sensors", 0.1)
	await wait(0.1)
	check(arena.hud.degradation > 0.4 and float(s2.data["noise"]) > 0.4, "damaged sensors: HUD %.2f, tactical noise %.2f" % [arena.hud.degradation, float(s2.data["noise"])])
	_hp(&"sensors", 0.0)
	await wait(0.1)
	check(arena.hud.degradation == 1.0 and bool(s2.data["blank"]), "destroyed sensors: full distortion, tactical blank")


func _hp(c: StringName, frac: float) -> void:
	mech.integrity.hp[c] = mech.integrity.max_hp(c) * frac
