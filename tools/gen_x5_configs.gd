extends SceneTree
## Generates data/mech/sync_config.tres.
## Run: godot --headless --path . --script res://tools/gen_x5_configs.gd


func _initialize() -> void:
	var sync_cfg := SyncConfig.new()
	var err1: Error = ResourceSaver.save(sync_cfg, SyncConfig.PATH)
	print("gen_x5_configs: sync=", err1)
	quit(0 if err1 == OK else 1)
