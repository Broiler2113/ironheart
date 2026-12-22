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
## Defeated enemy mechs during this fight (spec v2.1 3.7; monsters never drop).
var defeated_mechs: Array[Mech] = []
## Post-fight rare module salvage candidates from defeated enemy mechs.
var salvage: SalvageOffer = null
var rival_defeated: bool = false
var rival_escaped: bool = false

var _end_left: float = -1.0
var _cues: Dictionary = {}
var _defeat_depth: int = 0


func setup(a: Arena, intro: bool) -> void:
	arena = a
	stats = load(STATS_PATH) as FlowStats
	run = RunState.active
	process_mode = Node.PROCESS_MODE_ALWAYS
	menu = FightMenu.new()
	menu.name = "FightMenu"
	menu.flow = self
	add_child(menu)
	Events.enemy_mech_defeated.connect(_on_enemy_mech_defeated)
	Events.fight_won.connect(_on_fight_over.bind(stats.victory_delay))
	Events.fight_lost.connect(func(reason: StringName) -> void:
		loss_reason = reason
		_on_fight_over(stats.defeat_delay))
	if intro:
		_start_intro()
	else:
		GameState.set_flow(GameState.Flow.FIGHT)


func _on_enemy_mech_defeated(m: Node, _ejected: bool) -> void:
	if m is Mech and (m as Mech).is_enemy and not defeated_mechs.has(m as Mech):
		defeated_mechs.append(m as Mech)


func _start_intro() -> void:
	GameState.set_flow(GameState.Flow.INTRO)
	intro_time = 0.0
	_cues = stats.intro_cues.duplicate()
	arena.mech.controls_enabled = false
	# It walks in to its start from farther out, away from the mech.
	var back: float = (stats.intro_monster_from - Arena.MONSTER_START).length()
	var away: Vector3 = ((arena.monster_start - arena.mech.global_position) * Vector3(1.0, 0.0, 1.0)).normalized()
	arena.monster.global_position = arena.monster_start + away * back
	arena.monster.ai.walk_target = arena.monster_start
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
		arena.monster.global_position = arena.monster_start
		arena.monster.rotation.y = Arena.facing(arena.monster_start, arena.mech.global_position)
	arena.hud.set_boot(1.0)
	arena.mech.controls_enabled = true
	GameState.set_flow(GameState.Flow.FIGHT)


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"fight_flow.process", probe_t0)


func _probed_process(delta: float) -> void:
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
			if won:
				_resolve_mech_outcomes()
			if run and won:
				_defeat_depth = RunState.depth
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


func _resolve_mech_outcomes() -> void:
	var drop_rng: RandomNumberGenerator = RunRng.stream(&"loot")
	var depth_now: int = RunState.depth if run else 0
	salvage = DropResolver.resolve_fight(defeated_mechs, depth_now, drop_rng)
	if run and RunState.rival != null:
		var saw_rival: bool = false
		var killed_rival: bool = false
		for em: Node3D in GameState.enemy_mechs:
			if is_instance_valid(em) and em.get_meta(&"is_rival", false):
				saw_rival = true
				if (em as Mech).destroyed:
					killed_rival = true
		if killed_rival:
			rival_defeated = true
			RunState.rival.record_defeat()
		elif saw_rival:
			rival_escaped = true
			RunState.rival.record_escape()


## Claims candidate `index` from the post-fight salvage selection (spec v2.1 3.7).
func claim_salvage(index: int) -> Dictionary:
	if salvage == null or salvage.resolved:
		return {}
	var res: Dictionary = salvage.claim(index, _defeat_depth, run)
	if run and RunState.active and not RunState.complete:
		SaveManager.save_run()
	return res


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		if not get_tree().paused and arena and arena.mech and arena.mech.integrity and arena.mech.integrity.menu_open:
			arena.mech.integrity.menu_open = false
			get_viewport().set_input_as_handled()
			return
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
