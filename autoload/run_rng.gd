extends Node
## The run's random numbers (spec v2 section 2): one run seed split into named,
## independent streams, so drawing from one never shifts another. Gameplay
## draws from a stream, or seeds a generator it keeps from one with derive(),
## and never uses the global random functions (tests/unit/test_rules.gd
## checks). The stream states are saved with the run, so reloading cannot
## reroll an outcome. `combat` (spread, missile offsets, damage rolls) is an
## addition to the spec's list.

const STREAMS: Array[StringName] = [&"map", &"monster", &"shop", &"loot", &"weather", &"fx", &"combat", &"horizon"]

var run_seed: int = 0
var _streams: Dictionary = {}  ## StringName -> RandomNumberGenerator


func _ready() -> void:
	var r := RandomNumberGenerator.new()
	r.randomize()
	start(r.randi())


## Restarts every stream from `p_seed`: identical seeds give identical streams.
func start(p_seed: int) -> void:
	run_seed = p_seed
	for id: StringName in STREAMS:
		var r := RandomNumberGenerator.new()
		r.seed = hash([p_seed, id])
		_streams[id] = r


func stream(id: StringName) -> RandomNumberGenerator:
	assert(_streams.has(id), "unknown random stream %s" % id)
	return _streams[id]


## A seed for a generator a system keeps for itself, drawn from stream `id`.
func derive(id: StringName) -> int:
	return stream(id).randi()


## States as strings: JSON numbers would round the 64-bit values.
func save_state() -> Dictionary:
	var states: Dictionary = {}
	for id: StringName in STREAMS:
		states[String(id)] = str(stream(id).state)
	return {"seed": run_seed, "states": states}


func load_state(d: Dictionary) -> void:
	start(int(d["seed"]))
	var states: Dictionary = d["states"]
	for id: StringName in STREAMS:
		# Saves made before a stream was introduced simply start that stream.
		if states.has(String(id)):
			stream(id).state = String(states[String(id)]).to_int()
