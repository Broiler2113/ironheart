extends Scenario
## M5: the monster fights an idle mech for real (no god mode; monster damage
## x4 to keep the run short). Blows spread over several components, the
## fight is lost through one of the lose triggers, the flow and the wreck
## follow, and the monster stands down.

var lost: StringName = &""
var hits: Dictionary = {}  ## component -> hits taken
var destroyed_parts: Array[StringName] = []


func run() -> void:
	timeout_sec = 600.0
	var diff: DifficultyPreset = GameState.difficulty.duplicate() as DifficultyPreset
	diff.monster_damage_mult = 4.0
	GameState.difficulty = diff
	arena.monster.ai.brain.rng.seed = 99
	arena.mech.set_controller(ScriptedPilot.new())
	Events.mech_damaged.connect(func(c: StringName, _a: float, _t: int, _p: Vector3) -> void: hits[c] = int(hits.get(c, 0)) + 1)
	Events.mech_component_destroyed.connect(func(c: StringName) -> void: destroyed_parts.append(c))
	Events.fight_lost.connect(func(r: StringName) -> void: lost = r)
	var t: float = 0.0
	while lost == &"" and t < 240.0:
		await wait(1.0)
		t += 1.0
	var mech: Mech = arena.mech
	check([&"reactor", &"cockpit", &"structure"].has(lost), "the idle mech is destroyed: %s after %.0f s" % [lost, t])
	check(hits.size() >= 3, "blows land on several components %s" % [hits])
	print("destroyed before the end: %s" % [destroyed_parts])
	check(lost == mech.integrity.loss_reason(), "the reported reason matches the damage")
	check(GameState.flow == GameState.Flow.LOST, "flow is LOST")
	check(mech.destroyed and mech.weapons_locked() and not mech.controls_enabled, "the wreck is dead")
	await wait(3.0)
	check(arena.monster.ai.brain.state == MonsterBrain.State.IDLE, "the monster stands down")
