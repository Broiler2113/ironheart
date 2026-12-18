extends SceneTree
## Generates data/mech/sync_config.tres and data/mech/emergency_power_config.tres.
## Run: godot --headless --path . --script res://tools/gen_x5_configs.gd


func _initialize() -> void:
	var sync_cfg := SyncConfig.new()
	var err1: Error = ResourceSaver.save(sync_cfg, SyncConfig.PATH)
	var ep_cfg := EmergencyPowerConfig.new()
	var err2: Error = ResourceSaver.save(ep_cfg, EmergencyPowerConfig.PATH)
	print("gen_x5_configs: sync=", err1, " emergency=", err2)
	quit(0 if (err1 == OK and err2 == OK) else 1)
