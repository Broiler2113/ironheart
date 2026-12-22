extends Scenario
## Spec v2 M11 acceptance: a 15-minute soak of the full combat loop. The
## bot fights in god mode against a monster with six times the HP per 15
## minutes, so the fight runs the whole time; check.sh fails on any error or
## warning. Also
## checks the AI still attacks at the end and nothing piles up (nodes,
## debris). It runs at night in a storm (lightning) that turns to fog.
## `-- --soak=1800` runs the release's 30-minute soak (M21).

var soak: float = 900.0

var attacks: Array[float] = []  ## fight times attacks started


func _init() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--soak="):
			soak = a.get_slice("=", 1).to_float()


func configure_arena(_a: Arena) -> void:
	WeatherManager.set_plan(&"storm", &"autumn", &"night", &"fog", 600.0)


func run() -> void:
	timeout_sec = soak + 300.0
	GameState.god_mode = true
	var m: MonsterDamageModel = arena.monster.model
	for id: StringName in m.ids:
		m.max_hp[id] = float(m.max_hp[id]) * soak / 150.0  # six times at 15 minutes
		m.hp[id] = m.max_hp[id]
	arena.mech.set_controller(BotPilot.new())
	Events.monster_attack_started.connect(func(_id: StringName) -> void: attacks.append(GameState.fight_time))
	await wait(300.0)
	var nodes_early: int = _transient_nodes()
	await wait(soak - 300.0)
	var nodes_late: int = _transient_nodes()
	GameState.god_mode = false
	var recent: int = attacks.filter(func(t: float) -> bool: return t > soak - 120.0).size()
	print("soak %.0f s: %d attacks (%d in the last 2 min), nodes %d -> %d, monster health %.2f" % [
		GameState.fight_time, attacks.size(), recent, nodes_early, nodes_late, arena.monster.overall_health()])
	check(GameState.flow == GameState.Flow.FIGHT and GameState.fight_time > soak - 5.0, "the fight ran the whole soak")
	check(recent >= 3, "the monster still attacks at the end")
	check(nodes_late < nodes_early * 1.2, "the scene does not pile up nodes")
	var city := GameState.city as City
	check(city == null or city.debris.active_count() <= city.debris.cap, "debris within its cap")


## Nodes that should come and go: all but the persistent rubble (spec v2.3
## 5.1: its per-cell renderers and the buildings' heaps stay for good,
## bounded by the area destroyed).
func _transient_nodes() -> int:
	var n: int = get_tree().get_node_count()
	var city := GameState.city as City
	if city:
		n -= _subtree(city.debris)
		for b: Building in city.buildings:
			var heap: Node = b.get_node_or_null("Rubble")
			if heap:
				n -= _subtree(heap)
	return n


static func _subtree(node: Node) -> int:
	var n: int = 1
	for c: Node in node.get_children():
		n += _subtree(c)
	return n
