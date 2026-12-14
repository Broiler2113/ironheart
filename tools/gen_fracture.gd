extends SceneTree
## Bakes data/city/fracture_patterns.tres (FracturePatterns.generate):
## godot --headless --path . --script res://tools/gen_fracture.gd

const PATH: String = "res://data/city/fracture_patterns.tres"
const COUNT: int = 8
const SHARDS: int = 9
const SEED: int = 1


func _init() -> void:
	var err: Error = ResourceSaver.save(FracturePatterns.generate(COUNT, SHARDS, SEED), PATH)
	print("fracture patterns: %s (%s)" % [PATH, error_string(err)])
	quit(0 if err == OK else 1)
