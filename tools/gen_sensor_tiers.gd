extends SceneTree
## Generates data/mech/sensor_tiers.tres for Basic, Advanced, and Elite vision assist.
## Run: godot --headless --path . --script res://tools/gen_sensor_tiers.gd

const OUT_PATH: String = "res://data/mech/sensor_tiers.tres"


func _initialize() -> void:
	var bank := SensorTierBank.new()
	bank.advanced_head_ids = [&"long_range_radar", &"weak_point_scanner", &"targeting_computer", &"thermal_vision"]
	bank.elite_head_ids = [&"oracle_eye", &"storm_visor", &"command_uplink"]

	var basic := SensorTierDef.new()
	basic.tier = SensorTierDef.Tier.BASIC
	basic.id = &"basic"
	basic.display_name = "Basic Optics"
	basic.scan_time = 2.0
	basic.scan_range = 450.0
	basic.ecm_resistance = 0.0
	bank.tiers.append(basic)

	var adv := SensorTierDef.new()
	adv.tier = SensorTierDef.Tier.ADVANCED
	adv.id = &"advanced"
	adv.display_name = "Advanced Tactical Optics"
	adv.scan_time = 1.4
	adv.scan_range = 750.0
	adv.part_frames = true
	adv.predicted_path = true
	adv.projectile_arcs = true
	adv.danger_zones = true
	adv.lock_warnings = true
	adv.pattern_readout = true
	adv.ecm_resistance = 0.25
	bank.tiers.append(adv)

	var elite := SensorTierDef.new()
	elite.tier = SensorTierDef.Tier.ELITE
	elite.id = &"elite"
	elite.display_name = "Elite Command Optics"
	elite.scan_time = 0.8
	elite.scan_range = 1150.0
	elite.part_frames = true
	elite.predicted_path = true
	elite.projectile_arcs = true
	elite.danger_zones = true
	elite.lock_warnings = true
	elite.pattern_readout = true
	elite.structural_analysis = true
	elite.wireframe_vision = true
	elite.multi_priority = true
	elite.ecm_resistance = 0.55
	bank.tiers.append(elite)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_PATH.get_base_dir()))
	var err: Error = ResourceSaver.save(bank, OUT_PATH)
	print("gen_sensor_tiers: saved ", bank.tiers.size(), " tiers -> ", OUT_PATH, " err=", err)
	quit(0 if err == OK else 1)
