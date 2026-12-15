extends SceneTree
## Generates data/impact/impact_bank.tres with tuned ImpactProfile entries for
## every weapon, monster attack, explosion, hit type, footstep and player hit
## (spec v2.1 4.2, 4.9). Run:
##   godot --headless --path . --script res://tools/gen_impact_bank.gd

const OUT_PATH: String = "res://data/impact/impact_bank.tres"

## Weapon id -> [weapon_class, tier, energy, trauma, kick(Vector3), fov_punch, flash_col, flash_e, flash_dur, rattle, dust, haptics_w, haptics_s, haptics_dur]
const WEAPON_SIGNATURES: Dictionary = {
	&"rotary": [&"rotary", 0, 120.0, 0.06, Vector3(0.45, 0.05, 0.15), 0.15, Color(1.0, 0.75, 0.35), 1.4, 0.05, 0.5, 0.2, 0.35, 0.15, 0.06],
	&"minigun": [&"rotary", 0, 110.0, 0.055, Vector3(0.4, 0.04, 0.12), 0.12, Color(1.0, 0.75, 0.35), 1.3, 0.05, 0.55, 0.2, 0.38, 0.18, 0.06],
	&"autocannon": [&"cannon", 2, 480.0, 0.24, Vector3(2.1, 0.1, 0.6), 1.1, Color(1.0, 0.65, 0.25), 3.6, 0.12, 1.4, 0.9, 0.4, 0.65, 0.14],
	&"heavy_autocannon": [&"cannon", 2, 680.0, 0.32, Vector3(2.8, 0.12, 0.8), 1.5, Color(1.0, 0.62, 0.22), 4.2, 0.14, 1.8, 1.1, 0.45, 0.8, 0.18],
	&"hand_cannon": [&"cannon", 2, 560.0, 0.28, Vector3(2.5, 0.15, 0.7), 1.3, Color(1.0, 0.7, 0.28), 3.8, 0.12, 1.6, 0.85, 0.4, 0.75, 0.16],
	&"siege_cannon": [&"cannon", 3, 1200.0, 0.48, Vector3(4.2, 0.2, 1.1), 2.4, Color(1.0, 0.58, 0.2), 5.5, 0.2, 2.6, 1.6, 0.6, 0.95, 0.28],
	&"thunder_cannon": [&"cannon", 3, 1350.0, 0.52, Vector3(4.6, 0.2, 1.2), 2.6, Color(0.9, 0.85, 1.0), 6.0, 0.22, 2.8, 1.8, 0.65, 1.0, 0.3],
	&"shotgun": [&"shotgun", 2, 520.0, 0.28, Vector3(2.9, 0.15, 0.9), 1.2, Color(1.0, 0.72, 0.32), 3.4, 0.1, 1.7, 1.1, 0.5, 0.75, 0.15],
	&"scattergun": [&"shotgun", 2, 460.0, 0.24, Vector3(2.4, 0.15, 0.75), 1.0, Color(1.0, 0.72, 0.32), 3.0, 0.1, 1.5, 0.95, 0.45, 0.65, 0.14],
	&"equalizer": [&"shotgun", 2, 620.0, 0.34, Vector3(3.3, 0.18, 1.0), 1.5, Color(1.0, 0.68, 0.25), 4.0, 0.12, 2.0, 1.3, 0.55, 0.85, 0.18],
	&"burst_rifle": [&"rifle", 1, 200.0, 0.09, Vector3(0.85, 0.05, 0.2), 0.3, Color(1.0, 0.82, 0.45), 1.8, 0.07, 0.65, 0.25, 0.3, 0.28, 0.08],
	&"repeater": [&"rifle", 1, 175.0, 0.08, Vector3(0.75, 0.05, 0.18), 0.25, Color(1.0, 0.82, 0.45), 1.6, 0.07, 0.55, 0.2, 0.28, 0.24, 0.07],
	&"caustic_rifle": [&"rifle", 1, 210.0, 0.095, Vector3(0.85, 0.05, 0.2), 0.3, Color(0.55, 1.0, 0.25), 1.9, 0.08, 0.65, 0.2, 0.3, 0.28, 0.08],
	&"marksman": [&"sniper", 2, 650.0, 0.34, Vector3(3.4, 0.1, 0.6), 2.6, Color(1.0, 0.9, 0.65), 4.5, 0.14, 1.9, 1.0, 0.4, 0.85, 0.2],
	&"longbow": [&"sniper", 2, 720.0, 0.36, Vector3(3.6, 0.1, 0.65), 2.8, Color(1.0, 0.92, 0.7), 4.8, 0.15, 2.0, 1.1, 0.45, 0.88, 0.22],
	&"gauss": [&"sniper", 3, 1100.0, 0.46, Vector3(4.0, 0.12, 0.75), 3.4, Color(0.55, 0.85, 1.0), 5.8, 0.18, 2.5, 1.4, 0.55, 0.95, 0.26],
	&"rail_driver": [&"sniper", 3, 1250.0, 0.5, Vector3(4.4, 0.14, 0.85), 3.8, Color(0.5, 0.82, 1.0), 6.2, 0.2, 2.8, 1.5, 0.6, 1.0, 0.28],
	&"plasma": [&"plasma", 2, 750.0, 0.3, Vector3(2.2, 0.08, 0.5), 1.8, Color(0.4, 0.78, 1.0), 5.0, 0.18, 1.8, 0.7, 0.55, 0.7, 0.2],
	&"ion_lance": [&"plasma", 3, 950.0, 0.38, Vector3(2.8, 0.1, 0.65), 2.3, Color(0.35, 0.75, 1.0), 5.6, 0.2, 2.2, 0.9, 0.6, 0.82, 0.24],
	&"missiles": [&"missile", 1, 350.0, 0.14, Vector3(0.6, 0.05, 0.25), 0.5, Color(1.0, 0.6, 0.2), 2.2, 0.12, 1.2, 0.5, 0.45, 0.4, 0.14],
	&"heavy_missiles": [&"missile", 2, 550.0, 0.22, Vector3(1.1, 0.08, 0.4), 0.9, Color(1.0, 0.55, 0.18), 3.0, 0.16, 1.6, 0.75, 0.5, 0.6, 0.2],
	&"micro_swarm": [&"missile", 1, 220.0, 0.1, Vector3(0.45, 0.04, 0.2), 0.35, Color(1.0, 0.65, 0.22), 1.8, 0.1, 0.9, 0.4, 0.35, 0.3, 0.1],
	&"swarm_rack": [&"missile", 1, 260.0, 0.12, Vector3(0.55, 0.04, 0.22), 0.4, Color(1.0, 0.65, 0.22), 2.0, 0.11, 1.0, 0.45, 0.38, 0.34, 0.11],
	&"cluster_rack": [&"missile", 2, 480.0, 0.2, Vector3(1.0, 0.08, 0.35), 0.8, Color(1.0, 0.58, 0.18), 2.8, 0.15, 1.4, 0.65, 0.48, 0.55, 0.18],
	&"mortar_rack": [&"missile", 2, 520.0, 0.24, Vector3(1.4, 0.08, 0.4), 1.0, Color(1.0, 0.55, 0.15), 3.2, 0.16, 1.7, 0.85, 0.5, 0.65, 0.2],
	&"grenade_launcher": [&"missile", 2, 420.0, 0.22, Vector3(1.9, 0.1, 0.5), 0.9, Color(1.0, 0.62, 0.2), 2.8, 0.13, 1.4, 0.7, 0.42, 0.6, 0.16],
	&"napalm_lobber": [&"flame", 2, 450.0, 0.2, Vector3(1.6, 0.08, 0.45), 0.8, Color(1.0, 0.48, 0.1), 3.4, 0.18, 1.3, 0.6, 0.45, 0.55, 0.18],
	&"flamethrower": [&"flame", 1, 160.0, 0.07, Vector3(0.35, 0.04, 0.15), 0.2, Color(1.0, 0.45, 0.08), 2.8, 0.12, 0.7, 0.3, 0.35, 0.2, 0.1],
	&"chain_flamer": [&"flame", 1, 185.0, 0.08, Vector3(0.4, 0.05, 0.18), 0.25, Color(1.0, 0.42, 0.08), 3.0, 0.12, 0.8, 0.35, 0.38, 0.25, 0.1],
	&"acid_sprayer": [&"flame", 1, 150.0, 0.06, Vector3(0.3, 0.04, 0.12), 0.15, Color(0.5, 1.0, 0.2), 2.0, 0.1, 0.6, 0.2, 0.3, 0.18, 0.09],
	&"punch": [&"melee", 2, 500.0, 0.26, Vector3(-1.5, 0.1, 1.0), 1.4, Color(1.0, 0.8, 0.45), 1.6, 0.1, 1.8, 0.8, 0.5, 0.75, 0.18],
	&"melee": [&"melee", 3, 1100.0, 0.48, Vector3(-3.2, 0.15, 2.2), 2.8, Color(1.0, 0.72, 0.3), 3.8, 0.16, 2.8, 1.4, 0.7, 1.0, 0.28],
}

## Monster attack id -> [tier, energy, trauma, directional, rattle, sparks, glitch, duck_db, conc_r, shock_r]
const ATTACK_SIGNATURES: Dictionary = {
	&"acid_spit": [1, 320.0, 0.22, 0.6, 1.2, 2, 0.25, -3.0, 0.0, 18.0],
	&"brood_swarm": [1, 240.0, 0.18, 0.5, 1.0, 2, 0.2, -2.5, 0.0, 12.0],
	&"charge": [3, 1200.0, 0.65, 0.9, 3.2, 10, 0.6, -6.0, 55.0, 70.0],
	&"claw_swipe": [2, 580.0, 0.38, 0.85, 2.2, 6, 0.35, -4.5, 0.0, 30.0],
	&"core_beam": [3, 1500.0, 0.75, 0.8, 3.8, 14, 0.85, -7.0, 80.0, 95.0],
	&"fire_breath": [2, 640.0, 0.36, 0.7, 2.0, 6, 0.4, -4.5, 0.0, 35.0],
	&"grab": [2, 700.0, 0.44, 0.9, 2.6, 8, 0.45, -5.0, 0.0, 25.0],
	&"roar": [3, 950.0, 0.55, 0.4, 3.4, 8, 0.9, -6.5, 90.0, 110.0],
	&"shock_aura": [2, 520.0, 0.34, 0.5, 2.0, 12, 0.8, -4.0, 0.0, 45.0],
	&"stomp": [3, 1150.0, 0.62, 0.6, 3.2, 8, 0.5, -6.0, 65.0, 90.0],
	&"tail_sweep": [2, 680.0, 0.45, 0.9, 2.5, 8, 0.4, -5.0, 0.0, 42.0],
	&"thrash": [2, 620.0, 0.42, 0.8, 2.4, 6, 0.38, -4.5, 0.0, 38.0],
	&"wounded_rage": [3, 1050.0, 0.58, 0.5, 3.0, 10, 0.75, -6.0, 75.0, 95.0],
}


func _initialize() -> void:
	var bank := ImpactBank.new()
	for id: StringName in WEAPON_SIGNATURES:
		var s: Array = WEAPON_SIGNATURES[id]
		var p := ImpactProfile.new()
		p.id = id
		p.category = &"weapon"
		p.weapon_class = s[0] as StringName
		p.tier = int(s[1])
		p.base_energy = float(s[2])
		p.camera_trauma = float(s[3])
		p.camera_kick = s[4] as Vector3
		p.camera_fov_punch = float(s[5])
		p.camera_duration = 0.16
		p.camera_directional = 0.15
		p.camera_falloff_range = 320.0
		p.cockpit_flash_color = s[6] as Color
		p.cockpit_flash_energy = float(s[7])
		p.cockpit_flash_duration = float(s[8])
		p.cockpit_rattle = float(s[9])
		p.cockpit_sparks = 0
		p.cockpit_hud_glitch = 0.06 if p.tier >= 3 else 0.0
		p.audio_layers = []
		p.audio_rumble = &"impact_rumble" if p.tier >= 3 else &""
		p.audio_duck_db = -3.0 if p.tier >= 3 else 0.0
		p.audio_duck_duration = 0.25 if p.tier >= 3 else 0.0
		p.vfx_scale = clampf(0.5 + float(p.tier) * 0.3, 0.5, 1.5)
		p.vfx_dust_blast = float(s[10])
		p.physics_impulse = p.base_energy * 0.15
		p.physics_joint_kick = clampf(p.base_energy / 600.0, 0.15, 1.5)
		p.shockwave_radius = 24.0 if p.tier >= 3 else 0.0
		p.shockwave_speed = 120.0 if p.tier >= 3 else 0.0
		p.haptics_weak = float(s[11])
		p.haptics_strong = float(s[12])
		p.haptics_duration = float(s[13])
		bank.profiles.append(p)

	for id: StringName in ATTACK_SIGNATURES:
		var a: Array = ATTACK_SIGNATURES[id]
		var p := ImpactProfile.new()
		p.id = id
		p.category = &"attack"
		p.tier = int(a[0])
		p.base_energy = float(a[1])
		p.camera_trauma = float(a[2])
		p.camera_kick = Vector3(2.4, 0.5, 1.8) * (0.6 + 0.3 * float(p.tier))
		p.camera_fov_punch = -1.5 if p.tier >= 2 else -0.6
		p.camera_duration = 0.25
		p.camera_directional = float(a[3])
		p.camera_falloff_range = 450.0
		p.cockpit_flash_color = Color(1.0, 0.4, 0.15) if id != &"shock_aura" else Color(0.5, 0.8, 1.0)
		p.cockpit_flash_energy = 2.5 + float(p.tier) * 1.1
		p.cockpit_flash_duration = 0.16
		p.cockpit_rattle = float(a[4])
		p.cockpit_sparks = int(a[5])
		p.cockpit_hud_glitch = float(a[6])
		p.audio_rumble = &"impact_rumble"
		p.audio_duck_db = float(a[7])
		p.audio_duck_duration = 0.4
		p.audio_concussion_radius = float(a[8])
		p.audio_concussion_duration = 1.4 if float(a[8]) > 0.0 else 0.0
		p.vfx_scale = 1.0 + float(p.tier) * 0.35
		p.physics_impulse = p.base_energy * 0.3
		p.physics_knockback = 12.0 * float(p.tier)
		p.shockwave_radius = float(a[9])
		p.shockwave_speed = 110.0
		p.haptics_weak = 0.5
		p.haptics_strong = clampf(0.35 + float(p.tier) * 0.22, 0.3, 1.0)
		p.haptics_duration = 0.28
		bank.profiles.append(p)

	# Explosions, collapses, footsteps, hit types, player hits.
	bank.profiles.append(_make_env(&"explosion_small", &"explosion", 1, 300.0, 0.22, 2.2, 0.12, 1.2, 0, 0.05, -2.0, 0.25, 0.0, 28.0, 0, 0.35, 0.4, 0.15))
	bank.profiles.append(_make_env(&"explosion_medium", &"explosion", 2, 650.0, 0.38, 3.4, 0.16, 2.0, 4, 0.15, -4.5, 0.35, 0.0, 52.0, 0, 0.45, 0.65, 0.22))
	bank.profiles.append(_make_env(&"explosion_heavy", &"explosion", 2, 1200.0, 0.55, 4.8, 0.2, 2.8, 8, 0.3, -6.0, 0.4, 35.0, 85.0, 1, 0.6, 0.85, 0.3))
	bank.profiles.append(_make_env(&"explosion_massive", &"explosion", 3, 2500.0, 0.78, 6.5, 0.25, 3.8, 12, 0.55, -7.5, 0.5, 70.0, 140.0, 2, 0.75, 1.0, 0.42))
	bank.profiles.append(_make_env(&"gas_blast", &"explosion", 3, 1600.0, 0.62, 5.5, 0.22, 3.2, 10, 0.4, -6.0, 0.45, 50.0, 105.0, 1, 0.65, 0.9, 0.35))
	bank.profiles.append(_make_env(&"collapse_small", &"explosion", 2, 900.0, 0.34, 0.0, 0.0, 2.2, 0, 0.1, -4.0, 0.35, 0.0, 65.0, 1, 0.4, 0.55, 0.3))
	bank.profiles.append(_make_env(&"collapse_large", &"explosion", 3, 2200.0, 0.58, 0.0, 0.0, 3.6, 4, 0.25, -6.0, 0.45, 45.0, 125.0, 2, 0.65, 0.85, 0.45))
	bank.profiles.append(_make_env(&"air_slam", &"movement", 2, 850.0, 0.52, 2.8, 0.14, 3.0, 4, 0.2, -5.0, 0.35, 0.0, 60.0, 0, 0.6, 0.85, 0.28))
	bank.profiles.append(_make_env(&"footstep_mech", &"movement", 0, 120.0, 0.04, 0.0, 0.0, 0.45, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0, 0.15, 0.08, 0.06))
	bank.profiles.append(_make_env(&"footstep_monster", &"movement", 1, 480.0, 0.18, 0.0, 0.0, 1.3, 0, 0.0, 0.0, 0.0, 0.0, 28.0, 0, 0.3, 0.25, 0.12))

	# Hit-type feedback profiles (armor, flesh, weakpoint, building, ground, glass, shield).
	bank.profiles.append(_make_hit(&"hit_armor", 0.04, 0.25, 0.2))
	bank.profiles.append(_make_hit(&"hit_flesh", 0.05, 0.55, 0.3))
	bank.profiles.append(_make_hit(&"hit_weakpoint", 0.14, 1.35, 0.55))
	bank.profiles.append(_make_hit(&"hit_building", 0.03, 0.0, 0.15))
	bank.profiles.append(_make_hit(&"hit_ground", 0.02, 0.0, 0.1))
	bank.profiles.append(_make_hit(&"hit_glass", 0.06, 0.0, 0.2))
	bank.profiles.append(_make_hit(&"hit_shield", 0.1, 0.2, 0.4))

	# Player hit tiers.
	bank.profiles.append(_make_player_hit(&"player_hit_light", 0, 60.0, 0.2, 1.5, 2, 0.18, 0.0, 0.0, 0.35, 0.4, 0.14))
	bank.profiles.append(_make_player_hit(&"player_hit_medium", 1, 140.0, 0.36, 2.4, 6, 0.35, -3.5, 0.0, 0.55, 0.65, 0.22))
	bank.profiles.append(_make_player_hit(&"player_hit_heavy", 2, 260.0, 0.58, 3.6, 12, 0.6, -6.0, 0.0, 0.75, 0.9, 0.32))
	bank.profiles.append(_make_player_hit(&"player_hit_massive", 3, 450.0, 0.85, 5.0, 18, 0.9, -7.5, 1.5, 0.95, 1.0, 0.45))

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_PATH.get_base_dir()))
	var err: Error = ResourceSaver.save(bank, OUT_PATH)
	print("gen_impact_bank: saved ", bank.profiles.size(), " profiles -> ", OUT_PATH, " err=", err)
	quit(0 if err == OK else 1)


func _make_env(p_id: StringName, cat: StringName, tier: int, energy: float, trauma: float, flash_e: float, flash_dur: float,
		rattle: float, sparks: int, glitch: float, duck_db: float, duck_dur: float, conc_r: float, shock_r: float,
		after: int, hw: float, hs: float, hdur: float) -> ImpactProfile:
	var p := ImpactProfile.new()
	p.id = p_id
	p.category = cat
	p.tier = tier
	p.base_energy = energy
	p.camera_trauma = trauma
	p.camera_kick = Vector3(1.5, 0.2, 0.8) * float(tier + 1) * 0.45
	p.camera_fov_punch = 0.8 * float(tier)
	p.camera_duration = 0.24
	p.camera_directional = 0.55
	p.camera_falloff_range = 480.0
	p.cockpit_flash_color = Color(1.0, 0.58, 0.22)
	p.cockpit_flash_energy = flash_e
	p.cockpit_flash_duration = flash_dur
	p.cockpit_rattle = rattle
	p.cockpit_sparks = sparks
	p.cockpit_hud_glitch = glitch
	p.audio_rumble = &"impact_rumble" if tier >= 2 else &""
	p.audio_duck_db = duck_db
	p.audio_duck_duration = duck_dur
	p.audio_concussion_radius = conc_r
	p.audio_concussion_duration = 1.5 if conc_r > 0.0 else 0.0
	p.vfx_scale = 1.0
	p.shockwave_radius = shock_r
	p.shockwave_speed = 115.0 if shock_r > 0.0 else 0.0
	p.aftershocks = after
	p.haptics_weak = hw
	p.haptics_strong = hs
	p.haptics_duration = hdur
	return p


func _make_hit(p_id: StringName, trauma: float, joint_kick: float, hw: float) -> ImpactProfile:
	var p := ImpactProfile.new()
	p.id = p_id
	p.category = &"hit"
	p.tier = 1 if p_id == &"hit_weakpoint" else 0
	p.base_energy = 250.0
	p.camera_trauma = trauma
	p.camera_falloff_range = 350.0
	p.cockpit_flash_color = Color(1.0, 0.9, 0.45) if p_id == &"hit_weakpoint" else Color.BLACK
	p.cockpit_flash_energy = 1.6 if p_id == &"hit_weakpoint" else 0.0
	p.cockpit_flash_duration = 0.08 if p_id == &"hit_weakpoint" else 0.0
	p.physics_joint_kick = joint_kick
	p.haptics_weak = hw
	p.haptics_strong = hw * 0.5
	p.haptics_duration = 0.08
	return p


func _make_player_hit(p_id: StringName, tier: int, energy: float, trauma: float, rattle: float, sparks: int,
		glitch: float, duck_db: float, conc_dur: float, hw: float, hs: float, hdur: float) -> ImpactProfile:
	var p := ImpactProfile.new()
	p.id = p_id
	p.category = &"hit"
	p.tier = tier
	p.base_energy = energy
	p.camera_trauma = trauma
	p.camera_kick = Vector3(2.2, 0.8, 2.0) * (0.5 + 0.35 * float(tier))
	p.camera_fov_punch = -1.2 * float(tier + 1)
	p.camera_duration = 0.25
	p.camera_directional = 0.95
	p.camera_falloff_range = 200.0
	p.cockpit_flash_color = Color(1.0, 0.28, 0.12)
	p.cockpit_flash_energy = 2.0 + float(tier) * 1.4
	p.cockpit_flash_duration = 0.14 + float(tier) * 0.03
	p.cockpit_rattle = rattle
	p.cockpit_sparks = sparks
	p.cockpit_hud_glitch = glitch
	p.audio_rumble = &"impact_rumble" if tier >= 2 else &""
	p.audio_duck_db = duck_db
	p.audio_duck_duration = 0.4 if duck_db < 0.0 else 0.0
	p.audio_concussion_radius = 120.0 if conc_dur > 0.0 else 0.0
	p.audio_concussion_duration = conc_dur
	p.physics_knockback = 4.0 * float(tier + 1)
	p.haptics_weak = hw
	p.haptics_strong = hs
	p.haptics_duration = hdur
	return p
