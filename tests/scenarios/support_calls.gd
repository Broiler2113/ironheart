extends Scenario
## M16: support calls in a fight. The deck (four with the Extra Support
## Slot relic) is called through the hotkey input; the monster shoots an
## interceptable bomber down before it drops anything, cannot touch a
## shell, and a bomber it misses hits; the repair drone repairs; the Hail
## Mary hits, spends the deck and is spent for the run; the tactical
## table marks a point ahead of the mech.

var called: Array[StringName] = []
var lost: Array[StringName] = []


func _init() -> void:
	in_run = true


func configure_arena(a: Arena) -> void:
	a.monster_stats = load(Monster.STATS_PATH) as MonsterStats  # the hand-made monster's known layout
	RunState.supports.assign([&"carpet_bomb", &"precision_strike", &"hail_mary", &"repair_drone"])
	RunState.relics.append(&"extra_support_slot")


func run() -> void:
	timeout_sec = 150.0
	GameState.god_mode = true
	var mech: Mech = arena.mech
	var mon: Monster = arena.monster
	mon.ai.frozen = true
	Events.support_called.connect(func(id: StringName, _p: Vector3) -> void: called.append(id))
	Events.support_intercepted.connect(func(id: StringName) -> void: lost.append(id))
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	pilot.aim_node = mon.part_node(&"plate_1")
	await wait(1.5)
	var deck: SupportDeck = mech.support.deck
	check(deck.slots.size() == 4, "the Extra Support Slot relic carries a fourth support (%d)" % deck.slots.size())

	mon.stats.intercept_chance = 1.0
	var health: float = mon.overall_health()
	pilot.press(&"support_pressed", 0)
	await wait(0.3)
	check(called.has(&"carpet_bomb") and not deck.ready(0), "the hotkey calls the bomber and starts its cooldown")
	await wait(11.0)
	check(lost.has(&"carpet_bomb"), "the monster shoots the bomber down")
	check(is_equal_approx(mon.overall_health(), health), "a downed bomber drops nothing")

	pilot.press(&"support_pressed", 1)
	await wait(5.0)
	check(mon.overall_health() < health, "a shell cannot be intercepted: the precision strike hits")
	check(not lost.has(&"precision_strike"), "nothing shot the shell down")

	mon.stats.intercept_chance = 0.0
	deck.slots[0].cooldown_left = 0.0
	health = mon.overall_health()
	pilot.press(&"support_pressed", 0)
	await wait(10.0)
	check(mon.overall_health() < health, "a bomber the monster misses bombs it (%.3f -> %.3f)" % [health, mon.overall_health()])

	mech.integrity.hp[&"torso"] = mech.integrity.max_hp(&"torso") * 0.3
	pilot.press(&"support_pressed", 3)
	await wait(6.0)
	check(mech.integrity.fraction(&"torso") > 0.31, "the repair drone repairs the torso (%.2f)" % mech.integrity.fraction(&"torso"))

	health = mon.overall_health()
	pilot.press(&"support_pressed", 2)
	await wait(0.3)
	check(deck.spent and not deck.ready(0) and not deck.ready(3), "the Hail Mary spends the whole deck")
	check(RunState.used_once.has(&"hail_mary"), "and is spent for the run")
	await wait(9.0)
	check(mon.overall_health() < health, "the Hail Mary hits")
	var next := SupportDeck.new()
	next.setup(RunState.supports, 4, RunState.used_once)
	check(not next.ready(2) and next.ready(0), "next mission the rest of the deck is back, the Hail Mary is not")

	var cam: Camera3D = mech.rig.camera
	var screen: MeshInstance3D = mech.cockpit.screen_quads[CockpitScreen.Kind.RADAR]
	var p: Vector3 = mech.cockpit.tactical_point(cam, cam.unproject_position(screen.global_position))
	var ahead: float = (p - mech.global_position).dot(-mech.body.upper_pivot.global_basis.z)
	check(p.is_finite() and ahead > 20.0 and ahead < 45.0, "the tactical table's centre marks a point %.0f m ahead" % ahead)
	pilot.press(&"mark", p)
	await wait(0.2)
	check(mech.support.mark == p, "a mark reaches the support manager")
