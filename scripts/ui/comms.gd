class_name Comms
extends Node
## Sends comms lines (CommsScript) through Events.comms when things happen
## in the fight, with a cooldown per key, and the objective for each phase
## through Events.objective_changed.

const SCRIPT_PATH: String = "res://data/comms/comms_script.tres"

var lines: CommsScript = null
var _cool: Dictionary = {}  ## key -> seconds before it may speak again
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	lines = load(SCRIPT_PATH) as CommsScript
	_rng.randomize()
	Events.fight_started.connect(func() -> void:
		say(&"fight_start")
		if GameState.biome:
			say(StringName("biome_%s" % GameState.biome.def.id))
		_objective(1))
	Events.phase_changed.connect(func(_o: int, n: int) -> void:
		var m := GameState.monster as Monster
		if not (m and m.stats.apex != &""):  # an apex's director speaks its own
			say(StringName("phase_%d" % n))
		_objective(n))
	Events.mech_component_destroyed.connect(func(c: StringName) -> void: say(StringName("lost_%s" % c)))
	Events.mech_overheated.connect(func() -> void: say(&"overheat"))
	Events.emp_hit.connect(func(_d: float) -> void: say(&"emp"))
	Events.monster_part_broken.connect(func(_id: StringName) -> void: say(&"part_broken"))
	Events.monster_part_severed.connect(func(_id: StringName, _p: Vector3) -> void: say(&"part_severed"))
	Events.monster_staggered.connect(func(collapsed: bool) -> void: say(&"monster_down" if collapsed else &"monster_staggered"))
	Events.hazard_triggered.connect(func(_k: StringName, _p: Vector3) -> void: say(&"hazard"))
	Events.power_failure.connect(func(_p: Vector3, _r: float) -> void: say(&"blackout"))
	Events.building_collapse_started.connect(func(_b: Node, _p: Vector3, _m: float) -> void: say(&"collapse"))
	Events.grapple_started.connect(func(part: StringName) -> void: say(&"finisher" if part == &"core" else &"grapple"))
	Events.support_called.connect(func(_id: StringName, _p: Vector3) -> void: say(&"support_called"))
	Events.support_intercepted.connect(func(_id: StringName) -> void: say(&"support_lost"))
	Events.fight_won.connect(func() -> void: say(&"won"))
	Events.fight_lost.connect(func(_r: StringName) -> void: say(&"lost"))
	Events.weather_warning.connect(func(next: StringName, _s: float) -> void: say(StringName("weather_%s" % next)))


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"comms.process", probe_t0)


func _probed_process(delta: float) -> void:
	if _cool.is_empty():
		return
	for k: StringName in _cool.keys():
		_cool[k] = float(_cool[k]) - delta
		if float(_cool[k]) <= 0.0:
			_cool.erase(k)


## Speaks a line for `key` unless it spoke recently or has no lines.
func say(key: StringName) -> bool:
	var options: PackedStringArray = lines.lines.get(key, PackedStringArray())
	if options.is_empty() or _cool.has(key):
		return false
	_cool[key] = lines.cooldown
	var pick: int = _rng.randi() % options.size()
	var text: String = options[pick] % WeatherManager.forecast() if key == &"forecast" else options[pick]
	Events.comms.emit(text.replace("{monster}", GameInfo.monster_name().capitalize()), lines.line_time)
	var vo := StringName("vo_%s_%d" % [key, pick])  # recorded line slot: a SoundEvent with this id
	if AudioManager.has_event(vo):
		AudioManager.play(vo)
	return true


func _objective(phase: int) -> void:
	if phase >= 1 and phase <= lines.objectives.size():
		Events.objective_changed.emit(lines.objectives[phase - 1])
