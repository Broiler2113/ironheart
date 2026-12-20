class_name MechDuels
extends Scenario
## Spec v2.1 3.x / X6: real bot-vs-bot duels. BotPilot with the starter
## loadout (no god mode) fights one enemy mech per pilot tier across the
## duel archetypes; reports wins, time and damage left. Target: the bot
## beats Rookie and Regular consistently and loses sometimes to Ace and Rival.
##   godot --headless --path . --fixed-fps 60 res://tests/balance/mech_duels.tscn
## Writes user://mech_duels.md. tests/scenarios/mech_duel.tscn runs one
## Rookie duel in check.sh.

const ARENA: String = "res://scenes/arena/arena.tscn"
const TIERS: PackedStringArray = ["rookie", "regular", "veteran", "ace", "rival"]
const ARCHETYPES: Array[StringName] = [&"assault", &"skirmisher", &"sniper", &"flamer", &"siege"]

@export var seeds: int = 5
@export var limit: float = 240.0

var rows: Array[Dictionary] = []


func _init() -> void:
	scene_path = ""


func run() -> void:
	timeout_sec = TIERS.size() * seeds * (limit + 20.0) + 300.0
	for tier: int in TIERS.size():
		for k: int in seeds:
			rows.append(await duel(self, tier, ARCHETYPES[k % ARCHETYPES.size()], 5000 + tier * 100 + k, limit))
	_report()


## One duel to a kill, the bot's death or `limit` s of fight time.
static func duel(host: Scenario, tier: int, archetype: StringName, p_seed: int, p_limit: float) -> Dictionary:
	RunRng.start(p_seed)
	var a := (load(ARENA) as PackedScene).instantiate() as Arena
	a.play_intro = false
	a.enemy_squad = [{"archetype": archetype, "tier": tier, "is_rival": false, "callsign": "DUEL", "seed": p_seed}]
	host.arena = a
	host.add_child(a)
	await host.get_tree().physics_frame
	GameState.god_mode = false
	var bot: Mech = a.mech
	bot.set_controller(BotPilot.new())
	var foe: Mech = GameState.enemy_mechs[0] as Mech
	while GameState.fight_time < p_limit and not foe.destroyed and not bot.destroyed:
		await host.wait(1.0)
	var row: Dictionary = {"tier": TIERS[tier], "archetype": String(archetype), "won": foe.destroyed and not bot.destroyed,
		"lost": bot.destroyed, "time": GameState.fight_time, "bot_left": bot.integrity.structure / bot.stats.structure_max,
		"foe_left": foe.integrity.structure / foe.stats.structure_max}
	print("mech_duels: %s %s: %s at %.0f s (bot %.0f%%, foe %.0f%%)" % [row["tier"], row["archetype"],
		"won" if row["won"] else ("lost" if row["lost"] else "draw"), row["time"], 100.0 * float(row["bot_left"]), 100.0 * float(row["foe_left"])])
	a.queue_free()
	host.arena = null
	await host.get_tree().physics_frame
	return row


func _report() -> void:
	var out: PackedStringArray = ["# Mech duels (spec v2.1 X6)", "",
		"BotPilot, starter loadout, no god mode, %d duels per tier across %s, %d s limit." % [seeds, ", ".join(ARCHETYPES), int(limit)],
		"", "| Tier | Archetype | Result | Time | Bot structure | Foe structure |", "|---|---|---|---|---|---|"]
	for r: Dictionary in rows:
		out.append("| %s | %s | %s | %.0f s | %.0f%% | %.0f%% |" % [r["tier"], r["archetype"], "won" if r["won"] else ("lost" if r["lost"] else "draw"),
			r["time"], 100.0 * float(r["bot_left"]), 100.0 * float(r["foe_left"])])
	out.append_array(["", "| Tier | Bot wins | Losses | Draws |", "|---|---|---|---|"])
	for t: String in TIERS:
		var sel: Array = rows.filter(func(r: Dictionary) -> bool: return r["tier"] == t)
		var w: int = sel.filter(func(r: Dictionary) -> bool: return r["won"]).size()
		var l: int = sel.filter(func(r: Dictionary) -> bool: return r["lost"]).size()
		out.append("| %s | %d/%d | %d | %d |" % [t, w, sel.size(), l, sel.size() - w - l])
	var text: String = "\n".join(out) + "\n"
	print(text)
	FileAccess.open("user://mech_duels.md", FileAccess.WRITE).store_string(text)
