extends Scenario
## Spec v2.1 X6 live scenario: spawns an enemy mech in the 3D Arena alongside
## the player mech, verifies ENEMY_MECH_HITBOX hit detection, S2 tactical faction
## blip, Glass HUD target frame (zero enemy health), Jammer ECM degradation,
## visual damage flags, and clean defeat via component/structure destruction.


func run() -> void:
	timeout_sec = 90.0
	arena.monster.ai.frozen = true
	arena.monster.global_position = Vector3(0.0, 0.0, 900.0)
	var player: Mech = arena.mech
	var pilot := ScriptedPilot.new()
	player.set_controller(pilot)

	var bank: EnemyMechBank = EnemyMechBank.get_bank()
	var enemy_pos: Vector3 = player.global_position + player.aim_direction() * 140.0
	enemy_pos.y = 0.0
	var enemy: Mech = Mech.spawn_enemy(arena, bank.get_archetype(&"jammer"),
		bank.get_profile(PilotProfile.Tier.VETERAN), enemy_pos, 101, 2, player, false, null, "VIPER-1")

	await wait(0.35)
	check(GameState.enemy_mechs.has(enemy), "enemy mech registered in GameState.enemy_mechs")
	check(enemy.body.hitboxes[&"torso"].collision_layer == Layers.ENEMY_MECH_HITBOX, "enemy hitboxes sit on ENEMY_MECH_HITBOX layer")

	# Verify S2 tactical radar shows faction blip and Glass HUD tracks enemy mech with ZERO health.
	var s2: CockpitScreen = player.cockpit.screen_by_id(&"S2")
	check((s2.data["hostiles"] as Array).size() >= 1, "S2 tactical shows enemy mech faction blip")
	var canvas: HudCanvas = arena.hud.canvas
	var found_frame: bool = canvas.tracked_targets.any(func(t: Dictionary) -> bool: return t.get("kind") == &"mech")
	check(found_frame, "Glass HUD tracks enemy mech target frame")
	for t: Dictionary in canvas.tracked_targets:
		check(not t.has("hp") and not t.has("health"), "Glass HUD target frame carries ZERO health fields")
	check(canvas.ecm_level > 0.1, "Jammer enemy mech degrades player Glass HUD via ECM (%.2f)" % canvas.ecm_level)

	# Player damages enemy right arm -> triggers WEAPON_DISABLED condition cue & clean disarm tracking.
	var cues: Array[StringName] = []
	var cb: Callable = func(ev_id: StringName, _sub: String) -> void: cues.append(ev_id)
	Events.condition_event.connect(cb)
	var arm_box: Area3D = enemy.body.hitboxes[&"right_arm"] as Area3D
	# Controlled kinetic shots strip the right arm cleanly (post-armor overkill <= 150%).
	for _s: int in 12:
		if enemy.integrity.destroyed(&"right_arm"):
			break
		var arm_hit := DamageInfo.make(220.0, DamageInfo.Type.KINETIC, arm_box.global_position, player.aim_direction(), player)
		Combat.hit(arm_box, arm_hit)
	await wait(0.1)
	check(enemy.integrity.destroyed(&"right_arm"), "enemy right arm disabled via Combat.hit")
	check(cues.has(&"WEAPON_DISABLED"), "disabling enemy arm emits WEAPON_DISABLED condition cue")
	check(enemy.clean_disarms.size() >= 1, "clean arm removal recorded for salvage drop")
	check(bool(enemy.visual_damage_flags()["dangling_parts"]), "visual damage flags report dangling part")
	Events.condition_event.disconnect(cb)

	# Defeating enemy emits enemy_mech_defeated without losing the player's fight!
	var defeated: Array[bool] = []
	var dcb: Callable = func(em: Node, _ej: bool) -> void:
		if em == enemy:
			defeated.append(true)
	Events.enemy_mech_defeated.connect(dcb)
	var reactor_box: Area3D = enemy.body.hitboxes[&"reactor"] as Area3D
	Combat.hit(reactor_box, DamageInfo.make(5000.0, DamageInfo.Type.EXPLOSIVE, reactor_box.global_position, Vector3.FORWARD, player))
	await wait(0.15)
	check(enemy.destroyed and not defeated.is_empty(), "destroying enemy reactor defeats enemy mech")
	check(not player.destroyed and GameState.in_fight(), "defeating enemy mech does not end player's life")
	Events.enemy_mech_defeated.disconnect(dcb)
