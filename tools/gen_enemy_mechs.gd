extends SceneTree
## Generates data/enemy_mech/enemy_mech_bank.tres with all 5 PilotProfile tiers,
## all 7 EnemyMechDef archetypes, and all 9 chassis silhouette scale profiles.
## Run: godot --headless --path . --script res://tools/gen_enemy_mechs.gd

const OUT_PATH: String = "res://data/enemy_mech/enemy_mech_bank.tres"


func _initialize() -> void:
	var bank := EnemyMechBank.new()
	# 9 chassis silhouettes: 3 Light, 3 Medium, 3 Heavy (spec v2.1 3.3).
	bank.silhouettes = {
		&"strider": Vector3(0.84, 0.92, 0.86),
		&"mantis": Vector3(0.78, 0.98, 0.82),
		&"jackal": Vector3(0.88, 0.88, 0.90),
		&"vanguard": Vector3(1.0, 1.0, 1.0),
		&"centurion": Vector3(1.06, 1.0, 1.04),
		&"ronin": Vector3(0.94, 1.04, 0.96),
		&"bastion": Vector3(1.16, 1.06, 1.14),
		&"goliath": Vector3(1.22, 1.12, 1.18),
		&"colossus": Vector3(1.28, 1.15, 1.22),
	}

	bank.profiles = [
		_profile(PilotProfile.Tier.ROOKIE, &"rookie", "Rookie", 0.58, 5.2, 2.4, 0.30, 0.42, 0.40, 0.22, 0.20, 0.25, 0.20, false, false, 1.45, 0.08),
		_profile(PilotProfile.Tier.REGULAR, &"regular", "Regular", 0.44, 3.8, 1.8, 0.52, 0.55, 0.55, 0.40, 0.45, 0.45, 0.40, false, false, 1.25, 0.12),
		_profile(PilotProfile.Tier.VETERAN, &"veteran", "Veteran", 0.34, 2.6, 1.25, 0.72, 0.68, 0.68, 0.62, 0.70, 0.65, 0.62, true, true, 1.10, 0.20),
		_profile(PilotProfile.Tier.ACE, &"ace", "Ace", 0.28, 1.8, 0.95, 0.86, 0.78, 0.82, 0.80, 0.85, 0.78, 0.80, true, true, 0.95, 0.35),
		_profile(PilotProfile.Tier.RIVAL, &"rival", "Rival", 0.26, 1.6, 0.85, 0.90, 0.84, 0.95, 0.84, 0.90, 0.82, 0.86, false, true, 0.95, 1.00),
	]

	bank.archetypes = [
		_arch(&"skirmisher", "Skirmisher", &"skirmisher", &"strider", 0, 2, 55.0, 130.0,
			Color(0.62, 0.24, 0.16), Color(1.0, 0.72, 0.2),
			[&"burst_rifle", &"rotary"], [&"swarm_rack"], [&"thermal_vision", &"targeting_computer"],
			[&"battery_core"], [&"jump_pack", &"afterburner"], [&"sprinter_legs"], [&"coolant_reservoir"],
			false, false, false, false, false, "RAPID"),
		_arch(&"assault", "Assault", &"assault", &"vanguard", 1, 3, 45.0, 120.0,
			Color(0.46, 0.18, 0.18), Color(0.95, 0.42, 0.12),
			[&"shotgun", &"autocannon", &"hand_cannon"], [&"missiles"], [&"armored_cockpit", &"targeting_computer"],
			[&"ablative_plating", &"battery_core"], [&"heat_sink_fins"], [&"seismic_stompers"], [&"repair_kit"],
			false, false, false, false, true, "HEAVY"),
		_arch(&"sniper", "Sniper", &"sniper", &"mantis", 0, 4, 160.0, 320.0,
			Color(0.24, 0.32, 0.36), Color(1.0, 0.25, 0.2),
			[&"marksman", &"gauss"], [&"missiles"], [&"long_range_radar", &"weak_point_scanner"],
			[&"battery_core"], [&"heat_sink_fins", &"jump_pack"], [&"sprinter_legs"], [&"coolant_reservoir"],
			true, false, false, false, false, "PRECISION"),
		_arch(&"jammer", "Jammer", &"jammer", &"jackal", 0, 3, 90.0, 190.0,
			Color(0.28, 0.22, 0.42), Color(0.45, 0.85, 1.0),
			[&"burst_rifle", &"acid_sprayer"], [&"swarm_rack"], [&"thermal_vision", &"storm_visor"],
			[&"battery_core"], [&"jump_pack"], [&"sprinter_legs"], [&"coolant_reservoir"],
			false, true, false, false, false, "ECM"),
		_arch(&"flamer", "Flamer", &"flamer", &"centurion", 1, 3, 30.0, 85.0,
			Color(0.58, 0.26, 0.10), Color(1.0, 0.55, 0.1),
			[&"flamethrower", &"plasma"], [&"swarm_rack"], [&"thermal_vision"],
			[&"ablative_plating"], [&"heat_sink_fins"], [&"seismic_stompers"], [&"extinguisher", &"coolant_reservoir"],
			false, false, false, false, true, "THERMAL"),
		_arch(&"siege", "Siege", &"siege", &"goliath", 2, 4, 150.0, 290.0,
			Color(0.36, 0.32, 0.24), Color(1.0, 0.65, 0.12),
			[&"grenade_launcher", &"autocannon", &"siege_cannon"], [&"cluster_rack", &"missiles"], [&"long_range_radar"],
			[&"overclocked_reactor", &"ablative_plating"], [&"heat_sink_fins"], [&"tracked_legs"], [&"coolant_reservoir"],
			false, false, false, true, false, "ORDNANCE"),
		_arch(&"repair_support", "Repair Support", &"repair_support", &"bastion", 1, 4, 80.0, 165.0,
			Color(0.22, 0.42, 0.34), Color(0.35, 1.0, 0.72),
			[&"burst_rifle", &"plasma"], [&"missiles"], [&"targeting_computer"],
			[&"battery_core"], [&"nanite_cloud"], [&"tracked_legs"], [&"repair_kit"],
			false, false, true, false, true, "SUPPORT"),
	]

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_PATH.get_base_dir()))
	var err: Error = ResourceSaver.save(bank, OUT_PATH)
	print("gen_enemy_mechs: saved ", bank.profiles.size(), " profiles, ", bank.archetypes.size(), " archetypes -> ", OUT_PATH, " err=", err)
	quit(0 if err == OK else 1)


func _profile(tier: int, id: StringName, dname: String, react: float, aim_err: float, min_err: float,
		lead: float, agg: float, cour: float, evade: float, coord: float, cov: float, abil: float,
		eject: bool, sup: bool, tele: float, drop: float) -> PilotProfile:
	var p := PilotProfile.new()
	p.tier = tier
	p.id = id
	p.display_name = dname
	p.reaction_time = react
	p.aim_error_deg = aim_err
	p.min_aim_error_deg = min_err
	p.lead_skill = lead
	p.aggression = agg
	p.courage = cour
	p.evade_skill = evade
	p.coordination = coord
	p.cover_use = cov
	p.ability_use = abil
	p.can_eject = eject
	p.can_use_support = sup
	p.telegraph_duration = tele
	p.drop_chance = drop
	return p


func _arch(id: StringName, dname: String, arch: StringName, chassis: StringName, wclass: int, threat: int,
		rmin: float, rmax: float, col: Color, acc: Color, arms: Array[StringName], shoulders: Array[StringName],
		heads: Array[StringName], torsos: Array[StringName], backs: Array[StringName], legs: Array[StringName],
		utils: Array[StringName], sniper: bool, jammer: bool, rep: bool, siege: bool, shield: bool, wtag: String) -> EnemyMechDef:
	var d := EnemyMechDef.new()
	d.id = id
	d.display_name = dname
	d.archetype = arch
	d.chassis_id = chassis
	d.weight_class = wclass
	d.threat_rating = threat
	d.preferred_range_min = rmin
	d.preferred_range_max = rmax
	d.faction_color = col
	d.accent_color = acc
	d.arm_pool = arms
	d.shoulder_pool = shoulders
	d.head_pool = heads
	d.torso_pool = torsos
	d.back_pool = backs
	d.legs_pool = legs
	d.utility_pool = utils
	d.is_sniper = sniper
	d.is_jammer = jammer
	d.is_repair_support = rep
	d.is_siege = siege
	d.uses_shield = shield
	d.weapon_class_tag = wtag
	return d
