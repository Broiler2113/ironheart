extends Node
## Fight-wide state: flow, phase, outcome, time scale (slow-mo and hit-stop)
## and end-of-fight stats. Live references to the mech, monster and city are
## registered by the arena and are null outside a fight.

enum Flow { MENU, INTRO, FIGHT, FINISHER, WON, LOST }

const HIT_STOP_SCALE: float = 0.05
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
var city: Node3D = null
var projectiles: ProjectileManager = null

var _slowmo_scale: float = 1.0
var _slowmo_target: float = 1.0
var _slowmo_remaining: float = 0.0
var _debug_slowmo: bool = false
var _hit_stop_remaining: float = 0.0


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
	Events.monster_died.connect(_on_monster_died)


func set_difficulty(index: int) -> void:
	difficulty = load(DIFFICULTY_PATHS[clampi(index, 0, DIFFICULTY_PATHS.size() - 1)]) as DifficultyPreset


func reset_fight() -> void:
	flow = Flow.MENU
	phase = 1
	fight_time = 0.0
	stats = {
		"damage_taken": 0.0,
		"buildings_destroyed": 0,
		"parts_severed": 0,
		"shots_fired": 0,
		"shots_hit": 0,
	}
	_slowmo_scale = 1.0
	_slowmo_target = 1.0
	_slowmo_remaining = 0.0
	_hit_stop_remaining = 0.0
	_debug_slowmo = false
	Engine.time_scale = 1.0


func set_flow(new_flow: int) -> void:
	var started: bool = new_flow == Flow.FIGHT and flow != Flow.FIGHT and flow != Flow.FINISHER
	flow = new_flow
	if started:
		Events.fight_started.emit()


func in_fight() -> bool:
	return flow == Flow.FIGHT or flow == Flow.FINISHER


## Briefly freezes the world (40-80 ms) on heavy impacts. Durations are in
## unscaled time so they are unaffected by the slow-down they cause.
func hit_stop(duration_sec: float) -> void:
	_hit_stop_remaining = maxf(_hit_stop_remaining, duration_sec)


## Eases the world into slow motion for an unscaled duration, then back out.
func slow_motion(scale: float, duration_sec: float) -> void:
	_slowmo_target = minf(scale, _slowmo_target) if _slowmo_remaining > 0.0 else scale
	_slowmo_remaining = maxf(_slowmo_remaining, duration_sec)


func toggle_debug_slowmo() -> void:
	_debug_slowmo = not _debug_slowmo


## 0 = normal speed, 1 = deepest slow motion; used for audio pitch.
func slowness() -> float:
	return clampf(1.0 - _slowmo_scale, 0.0, 1.0)


func _process(delta: float) -> void:
	# Unscaled frame time: deterministic under --fixed-fps, real time otherwise.
	var real_dt: float = minf(delta / maxf(Engine.time_scale, 0.001), 0.1)
	_hit_stop_remaining = maxf(_hit_stop_remaining - real_dt, 0.0)
	_slowmo_remaining = maxf(_slowmo_remaining - real_dt, 0.0)
	var target: float = _slowmo_target if _slowmo_remaining > 0.0 else 1.0
	if _slowmo_remaining <= 0.0:
		_slowmo_target = 1.0
	if _debug_slowmo:
		target = minf(target, 0.25)
	_slowmo_scale = move_toward(_slowmo_scale, target, real_dt * 2.5)
	var scale: float = _slowmo_scale
	if _hit_stop_remaining > 0.0:
		scale = minf(scale, HIT_STOP_SCALE)
	Engine.time_scale = scale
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


## Win stub until the finisher sequence (M11): the monster dying wins.
func _on_monster_died() -> void:
	if in_fight():
		set_flow(Flow.WON)
		Events.fight_won.emit()


func _on_mech_damaged(_c: StringName, amount: float, _t: int, _p: Vector3) -> void:
	stats["damage_taken"] = float(stats["damage_taken"]) + amount


func _on_phase_changed(_old: int, new_phase: int) -> void:
	phase = new_phase
