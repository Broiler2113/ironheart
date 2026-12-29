class_name Scenario
extends Node
## Base for headless scripted scenarios: loads the arena (or scene_path), runs the `run()`
## coroutine, prints PASS/FAIL per check and quits with exit code 0 when
## every check passed (1 otherwise, or on timeout). Every scenario starts its
## run from the same seed (`run_seed`) in the same city (Arena.city_seed); the fight is a run's mission only
## when `in_run` (set in _init), and saves go to a test file. An empty
## scene_path loads nothing: run() builds its own scenes.

var timeout_sec: float = 180.0
var run_seed: int = 1
var in_run: bool = false
var arena: Arena = null
## The scene a scenario runs in (set in _init to use another than the arena).
var scene_path: String = "res://scenes/arena/arena.tscn"
var scene: Node = null
var failures: PackedStringArray = []
var _elapsed: float = 0.0
var _done: bool = false


func _ready() -> void:
	SaveManager.run_path = "user://test_saves/scenario_run.json"
	SaveManager.meta_path = "user://test_saves/scenario_meta.json"
	RunState.new_run(run_seed)
	RunState.active = in_run
	WeatherManager.set_plan(&"clear", &"summer", &"day")  # configure_arena may set another
	if scene_path != "":
		scene = (load(scene_path) as PackedScene).instantiate()
		arena = scene as Arena
		if arena:
			arena.play_intro = false
			arena.city_seed = (load(City.LAYOUT_PATH) as CityLayout).layout_seed
			for arg: String in OS.get_cmdline_user_args():
				if arg.begins_with("--city="):  # the same scenario in another city
					arena.city_seed = arg.get_slice("=", 1).to_int()
			configure_arena(arena)
		add_child(scene)
	await get_tree().physics_frame
	await run()
	_finish()


## Override to set arena options before it builds.
func configure_arena(_a: Arena) -> void:
	pass


## Override with the scripted steps.
func run() -> void:
	await get_tree().physics_frame


## Whether one of the lines of this radio event is among `heard` (texts of Events.comms).
func was_said(event: StringName, heard: Array[String]) -> bool:
	return Comms._events[event].lines.any(func(l: CommsLine) -> bool:
		return heard.any(func(t: String) -> bool: return t.ends_with(l.text) or l.short != "" and t.ends_with(l.short)))


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures.append(what)


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > timeout_sec and not _done:
		check(false, "timed out after %.0f s" % timeout_sec)
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	print("SCENARIO %s: %s" % [name, "OK" if failures.is_empty() else "FAILED (%d)" % failures.size()])
	get_tree().quit(0 if failures.is_empty() else 1)
