extends Scenario
## Spec v2.2 Q0 bot accuracy baseline: BotPilot with the starter loadout
## fights generated monsters of each size class (god mode, so every fight
## runs to the kill or the limit) and reports hit rate from HitTelemetry,
## time to kill and damage taken. The "before" numbers for Q1 and S1.
##   godot --headless --path . --fixed-fps 60 res://tests/balance/hit_baseline.tscn
## Writes user://hit_baseline.md and user://telemetry/hit_baseline.csv.
## tests/scenarios/hit_rate.tscn runs it short in check.sh and holds the
## spec v2.3 3.4 floor (MIN_RATE per class).

const ARENA: String = "res://scenes/arena/arena.tscn"
const SIZES: PackedStringArray = ["standard", "large"]
const MIN_RATE: Dictionary = {"standard": 0.55, "large": 0.70}

@export var seeds: int = 2
@export var limit: float = 300.0

var rows: Array[Dictionary] = []
var _taken: float = 0.0
var _csv: PackedStringArray = []


func _init() -> void:
	scene_path = ""


func run() -> void:
	timeout_sec = SIZES.size() * seeds * (limit + 30.0) + 300.0
	Events.mech_damaged.connect(func(_c: StringName, a: float, _t: int, _p: Vector3) -> void: _taken += a)
	for size: int in SIZES.size():
		for k: int in seeds:
			rows.append(await _fight(size, 3000 + size * 10 + k))
	_report()


func _fight(size: int, p_seed: int) -> Dictionary:
	RunRng.start(p_seed)
	arena = (load(ARENA) as PackedScene).instantiate() as Arena
	arena.play_intro = false
	arena.monster_stats = MonsterGenerator.generate(p_seed, size)
	add_child(arena)
	await get_tree().physics_frame
	GameState.god_mode = true
	_taken = 0.0
	arena.mech.set_controller(BotPilot.new())
	var tel: HitTelemetry = GameState.projectiles.telemetry
	while not arena.monster.dead and GameState.fight_time < limit:
		await wait(2.0)
	var s: MonsterStats = arena.monster.stats
	var t: Vector2i = tel.shots.get(s.size_class, Vector2i.ZERO) as Vector2i
	var row: Dictionary = {"size": SIZES[size], "plan": String(BodyPlan.Style.keys()[s.plan]).to_lower(), "name": s.display_name,
		"shots": t.x, "hits": t.y, "rate": tel.hit_rate(s.size_class), "proxy": tel.proxy_share(s.size_class), "killed": arena.monster.dead,
		"ttk": GameState.fight_time, "taken": _taken, "health": arena.monster.model.overall_health()}
	if _csv.is_empty():
		_csv.append("seed," + HitTelemetry.HEADER)
	for r: String in tel.rows:
		_csv.append("%d,%s" % [p_seed, r])
	print("hit_baseline: %s %s: %d/%d hits (%.0f%%, %.0f%% through the proxy), %s at %.0f s (health %.0f%%), taken %.0f" % [row["size"], row["plan"], t.y, t.x,
		100.0 * float(row["rate"]), 100.0 * float(row["proxy"]), "killed" if row["killed"] else "alive", row["ttk"], 100.0 * float(row["health"]), _taken])
	check(t.x > 0, "%s fight fired shots" % row["size"])
	GameState.god_mode = false
	arena.queue_free()
	arena = null
	await get_tree().physics_frame
	return row


func _report() -> void:
	var out: PackedStringArray = ["# Hit baseline (spec v2.2 Q0)", "",
		"BotPilot, starter loadout, god mode, %d generated monsters per size class, %d s limit." % [seeds, int(limit)],
		"", "| Size | Plan | Monster | Shots | Hits | Hit rate | Proxy share | Killed | Time | Health left | Damage taken |", "|---|---|---|---|---|---|---|---|---|---|---|"]
	for r: Dictionary in rows:
		out.append("| %s | %s | %s | %d | %d | %.0f%% | %.0f%% | %s | %.0f s | %.0f%% | %.0f |" % [r["size"], r["plan"], r["name"], r["shots"],
			r["hits"], 100.0 * float(r["rate"]), 100.0 * float(r["proxy"]), "yes" if r["killed"] else "no", r["ttk"], 100.0 * float(r["health"]), r["taken"]])
	out.append_array(["", "| Size | Hit rate | Median time to kill |", "|---|---|---|"])
	for size: String in SIZES:
		var sel: Array = rows.filter(func(r: Dictionary) -> bool: return r["size"] == size)
		var shots: int = 0
		var hits: int = 0
		var ttk: Array[float] = []
		for r: Dictionary in sel:
			shots += int(r["shots"])
			hits += int(r["hits"])
			if r["killed"]:
				ttk.append(float(r["ttk"]))
		ttk.sort()
		out.append("| %s | %.0f%% | %s |" % [size, 100.0 * hits / maxf(shots, 1.0),
			"%.0f s" % ttk[ttk.size() >> 1] if not ttk.is_empty() else "no kill"])
		check(hits >= float(MIN_RATE[size]) * shots, "bot hits %.0f%% vs %s (spec floor %.0f%%)" % [100.0 * hits / maxf(shots, 1.0), size, 100.0 * float(MIN_RATE[size])])
	var text: String = "\n".join(out) + "\n"
	print(text)
	FileAccess.open("user://hit_baseline.md", FileAccess.WRITE).store_string(text)
	DirAccess.make_dir_recursive_absolute("user://telemetry")
	FileAccess.open("user://telemetry/hit_baseline.csv", FileAccess.WRITE).store_string("\n".join(_csv) + "\n")
