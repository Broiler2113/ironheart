extends Node
## Fight-wide state: flow, phase, outcome and end-of-fight stats. Time always
## runs at normal speed (spec v2: no slow motion or hit-stop of any kind).
## Live references to the mech, monster and city are registered by the arena
## and are null outside a fight.

enum Flow { MENU, INTRO, FIGHT, FINISHER, WON, LOST }

const DIFFICULTY_PATHS: Array[String] = [
	"res://data/difficulty/difficulty_easy.tres",
	"res://data/difficulty/difficulty_normal.tres",
	"res://data/difficulty/difficulty_hard.tres",
]

var flow: int = Flow.MENU
var phase: int = 1
var god_mode: bool = false
var fight_time: float = 0.0
var difficulty: DifficultyPreset = null
var stats: Dictionary = {}

var mech: Node3D = null
var monster: Node3D = null
var enemy_mechs: Array[Node3D] = []
var city: Node3D = null
var projectiles: ProjectileManager = null
## A run mission's objective (null outside a run).
var mission: MissionTracker = null
## The arena's biome features and mechanics (null without a city).
var biome: BiomeWorld = null
## Half the side of the map being fought on (m; the arena's map_half).
var map_half: float = 1500.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_difficulty(1)
	reset_fight()
	Events.building_destroyed.connect(_on_building_destroyed)
	Events.monster_part_severed.connect(_on_part_severed)
	Events.mech_damaged.connect(_on_mech_damaged)
	Events.phase_changed.connect(_on_phase_changed)
	Events.hit_confirmed.connect(_on_hit_confirmed)
	Events.fight_lost.connect(_on_fight_lost)
	Events.monster_died.connect(win)


func set_difficulty(index: int) -> void:
	difficulty = load(DIFFICULTY_PATHS[clampi(index, 0, DIFFICULTY_PATHS.size() - 1)]) as DifficultyPreset


func reset_fight() -> void:
	flow = Flow.MENU
	phase = 1
	fight_time = 0.0
	enemy_mechs.clear()
	stats = {
		"damage_taken": 0.0,
		"buildings_destroyed": 0,
		"parts_severed": 0,
		"shots_fired": 0,
		"shots_hit": 0,
	}


func set_flow(new_flow: int) -> void:
	var started: bool = new_flow == Flow.FIGHT and flow != Flow.FIGHT and flow != Flow.FINISHER
	flow = new_flow
	if started:
		Events.fight_started.emit()


func in_fight() -> bool:
	return flow == Flow.FIGHT or flow == Flow.FINISHER


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"game_state.process", probe_t0)


func _probed_process(delta: float) -> void:
	if flow == Flow.FIGHT and not get_tree().paused:
		fight_time += delta


func _on_hit_confirmed(kind: StringName, _pos: Vector3, _dmg: float) -> void:
	if kind == &"armor" or kind == &"flesh" or kind == &"weak":
		stats["shots_hit"] = int(stats["shots_hit"]) + 1


func _on_building_destroyed(_b: Node) -> void:
	stats["buildings_destroyed"] = int(stats["buildings_destroyed"]) + 1


func _on_part_severed(_part: StringName, _pos: Vector3) -> void:
	stats["parts_severed"] = int(stats["parts_severed"]) + 1


func _on_fight_lost(_reason: StringName) -> void:
	if in_fight():
		set_flow(Flow.LOST)


## The monster dying (the finisher, or a debug kill) wins the fight, and so
## does a contract's objective met.
func win() -> void:
	if in_fight():
		set_flow(Flow.WON)
		Events.fight_won.emit()


func _on_mech_damaged(_c: StringName, amount: float, _t: int, _p: Vector3) -> void:
	stats["damage_taken"] = float(stats["damage_taken"]) + amount


func _on_phase_changed(_old: int, new_phase: int) -> void:
	phase = new_phase
