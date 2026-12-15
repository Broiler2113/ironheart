extends Scenario
## Spec v2 19 / M21: balance bot runs. BotPilot fights a Hunt node's
## generated monster at each region depth (no god mode, the starter build)
## and the report gives clear times and survival per depth and body plan,
## flagging wins outside 5 to 8 minutes and depths the bot rarely survives.
## Not part of check.sh (about 40 minutes):
##   godot --headless --path . --fixed-fps 60 res://tests/balance/balance_runs.tscn
## Writes user://balance_report.md; it always exits 0 unless a fight breaks.

const ARENA: String = "res://scenes/arena/arena.tscn"
const SEEDS: int = 4
const LIMIT: float = 900.0  ## a fight still going after this counts as a loss
const CLEAR: Vector2 = Vector2(300.0, 480.0)  ## spec 19: 5 to 8 minutes

var rows: Array[Dictionary] = []


func _init() -> void:
	in_run = true
	scene_path = ""


func run() -> void:
	timeout_sec = 3.0 * SEEDS * (LIMIT + 60.0) + 600.0
	for region: int in 3:
		for k: int in SEEDS:
			RunState.new_run(1000 + region * 100 + k)
			RunState.active = true
			var n: RunMap.MapNode = _hunt_in(region)
			if n == null:
				continue
			rows.append(await _fight(n))
	_report()


## Walks the map (clearing nodes without fighting) to the first Hunt node
## of `region` and travels there.
func _hunt_in(region: int) -> RunMap.MapNode:
	while not RunState.choices().is_empty():
		var options: PackedInt32Array = RunState.choices()
		for i: int in options:
			var n: RunMap.MapNode = RunState.map.nodes[i]
			if n.region == region and n.type == RunMap.Type.HUNT:
				n.biome = &"city"
				RunState.choose(i)
				return n
		RunState.choose(options[0])
		RunState.clear_node()
	return null


func _fight(n: RunMap.MapNode) -> Dictionary:
	arena = (load(ARENA) as PackedScene).instantiate() as Arena
	arena.play_intro = false
	add_child(arena)
	await get_tree().physics_frame
	arena.mech.set_controller(BotPilot.new())
	var s: MonsterStats = arena.monster.stats
	while not arena.flow.menu.showing_end and GameState.fight_time < LIMIT:
		await wait(5.0)
	var row: Dictionary = {
		"region": n.region, "plan": String(BodyPlan.Style.keys()[s.plan]).to_lower(), "size": String(s.size_class),
		"name": s.display_name, "traits": ", ".join(s.traits), "won": GameState.flow == GameState.Flow.WON,
		"time": GameState.fight_time, "health": arena.monster.overall_health(),
		"end": "won" if GameState.flow == GameState.Flow.WON else (String(arena.flow.loss_reason) if arena.flow.menu.showing_end else "time")}
	print("balance: region %d %s %s (%s): %s at %d:%02d, monster health %.2f" % [n.region + 1, row["size"], row["plan"],
		row["traits"], row["end"], int(row["time"] / 60.0), int(row["time"]) % 60, row["health"]])
	check(true, "region %d fight ran" % (n.region + 1))
	arena.queue_free()
	arena = null
	await get_tree().physics_frame
	return row


func _report() -> void:
	var out: PackedStringArray = ["# Balance bot runs", "",
		"BotPilot, starter build, no god mode, %d Hunt fights per region; a fight past %d min counts as lost." % [SEEDS, int(LIMIT / 60.0)],
		"", "| Region | Monster | Size | Plan | Traits | Result | Time | Monster health |", "|---|---|---|---|---|---|---|---|"]
	for r: Dictionary in rows:
		out.append("| %d | %s | %s | %s | %s | %s | %d:%02d | %.2f |" % [int(r["region"]) + 1, r["name"], r["size"], r["plan"],
			r["traits"], r["end"], int(float(r["time"]) / 60.0), int(r["time"]) % 60, r["health"]])
	out.append_array(["", "| Region | Survival | Mean clear time | Flags |", "|---|---|---|---|"])
	for region: int in 3:
		var fights: Array = rows.filter(func(r: Dictionary) -> bool: return int(r["region"]) == region)
		var wins: Array = fights.filter(func(r: Dictionary) -> bool: return bool(r["won"]))
		var mean: float = 0.0
		var flags: PackedStringArray = []
		for r: Dictionary in wins:
			mean += float(r["time"]) / wins.size()
			if float(r["time"]) < CLEAR.x or float(r["time"]) > CLEAR.y:
				flags.append("%s won in %d:%02d" % [r["name"], int(float(r["time"]) / 60.0), int(r["time"]) % 60])
		if fights.size() > 0 and wins.size() * 2 < fights.size():
			flags.append("survival under 50%")
		out.append("| %d | %d / %d | %s | %s |" % [region + 1, wins.size(), fights.size(),
			"%d:%02d" % [int(mean / 60.0), int(mean) % 60] if not wins.is_empty() else "-", "; ".join(flags)])
	var text: String = "\n".join(out) + "\n"
	print(text)
	var f := FileAccess.open("user://balance_report.md", FileAccess.WRITE)
	f.store_string(text)
