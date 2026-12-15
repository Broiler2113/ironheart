class_name FightFlow
extends Node
## The fight around the combat (spec 5): the skippable intro (HUD boot-up,
## systems check, comms chatter, the monster walking in up the avenue),
## the pause menu, and the victory and defeat screens with the fight
## stats. The arena creates it last.

const STATS_PATH: String = "res://data/game/flow_stats.tres"
const MAIN_MENU: String = "res://scenes/main_menu/main_menu.tscn"

var arena: Arena = null
var stats: FlowStats = null
var menu: FightMenu = null
## Seconds into the intro; -1 outside it.
var intro_time: float = -1.0
var loss_reason: StringName = &""
## The fight is a mission of a run (spec v2 5): no restart; a win pays out
## and returns to the hangar, a loss ends the run.
var run: bool = false
var payout: int = 0
## Credits for the mission's bonus objective (0: not met).
var bonus: int = 0
## The run just ended: MetaState.finish_run's summary ({} otherwise).
var meta: Dictionary = {}

var _end_left: float = -1.0
var _cues: Dictionary = {}


func setup(a: Arena, intro: bool) -> void:
	arena = a
	stats = load(STATS_PATH) as FlowStats
	run = RunState.active
	process_mode = Node.PROCESS_MODE_ALWAYS
	menu = FightMenu.new()
	menu.name = "FightMenu"
	menu.flow = self
	add_child(menu)
	Events.fight_won.connect(_on_fight_over.bind(stats.victory_delay))
	Events.fight_lost.connect(func(reason: StringName) -> void:
		loss_reason = reason
		_on_fight_over(stats.defeat_delay))
	if intro:
		_start_intro()
	else:
		GameState.set_flow(GameState.Flow.FIGHT)


func _start_intro() -> void:
	GameState.set_flow(GameState.Flow.INTRO)
	intro_time = 0.0
	_cues = stats.intro_cues.duplicate()
	arena.mech.controls_enabled = false
	arena.monster.global_position = stats.intro_monster_from
	arena.monster.ai.walk_target = Arena.MONSTER_START
	arena.hud.set_boot(0.0)
	AudioManager.play(&"boot_up")
	AudioManager.set_music(0)


## The intro ends on time or skipped (the monster jumps to its start).
func end_intro(skipped: bool) -> void:
	if intro_time < 0.0:
		return
	intro_time = -1.0
	arena.monster.ai.walk_target = Vector3.INF
	if skipped:
		arena.monster.global_position = Arena.MONSTER_START
		arena.monster.rotation.y = PI
	arena.hud.set_boot(1.0)
	arena.mech.controls_enabled = true
	GameState.set_flow(GameState.Flow.FIGHT)


func _process(delta: float) -> void:
	if intro_time >= 0.0 and not get_tree().paused:
		intro_time += delta
		for key: StringName in _cues.keys():
			if intro_time >= float(_cues[key]):
				arena.hud.comms.say(key)
				_cues.erase(key)
		arena.hud.set_boot(intro_time / stats.boot_time)
		if intro_time >= stats.intro_time:
			end_intro(false)
	if _end_left > 0.0:
		_end_left -= delta
		if _end_left <= 0.0:
			var won: bool = GameState.flow == GameState.Flow.WON
			if run and won:
				bonus = RunState.bonus_pay() if arena.mission and arena.mission.bonus_met() else 0
				payout = RunState.win_mission(arena.mech.stats, int(GameState.stats["buildings_destroyed"]), bonus)
				if RunState.complete:
					meta = RunState.record()
					RunState.end_run()
				else:
					SaveManager.save_run()
			elif run:
				meta = RunState.record()
				RunState.end_run()
			menu.show_end(won)
			_show_mouse(true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		if not menu.back() and _end_left < 0.0 and not menu.showing_end:
			set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"skip_intro") and intro_time >= 0.0 and not get_tree().paused:
		end_intro(true)
		get_viewport().set_input_as_handled()


func _on_fight_over(delay: float) -> void:
	arena.mech.controls_enabled = false
	_end_left = delay


func set_paused(on: bool) -> void:
	get_tree().paused = on
	menu.show_pause(on)
	_show_mouse(on)


func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func quit_to_menu() -> void:
	get_tree().paused = false
	if run and RunState.active:
		SaveManager.load_run()  # leaving mid-mission must not keep its random draws
	get_tree().change_scene_to_file(MAIN_MENU)


func _show_mouse(on: bool) -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED
