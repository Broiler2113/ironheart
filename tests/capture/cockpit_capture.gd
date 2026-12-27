extends Arena
## Every cockpit from the pilot's seat, and a sheet of its seven console
## screens at their own resolution: the HUD's review shots. By hand, on the
## real renderer; the city is built for the map screen and drawn only with
## --city:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --audio-driver Dummy --resolution 1920x1080 \
##     res://tests/capture/cockpit_capture.tscn -- --capture-out=user://cockpits [--state=battle,alerts] [--cockpits=<id>,<id>] [--city] [--time=night]
## States (one or more, comma separated): calm; battle (hurt mech and monster, an attack winding up, a
## mission, an aircraft on call); repair (the menu); alerts (every warning at
## once, the mech overheated); stunned; phase (the phase card, a shield hit and all that
## the best sensors draw on the world).

var out: String = "user://cockpits"
var states: PackedStringArray = ["battle"]
var ids: PackedStringArray = []
var show_city: bool = false
var time: StringName = &"day"


func _init() -> void:
	play_intro = false
	city_seed = 1337
	for a: String in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--capture-out":
				out = v
			"--state":
				states = v.split(",", false)
			"--cockpits":
				ids = v.split(",", false)
			"--city":
				show_city = true
			"--time":
				time = StringName(v)


func _ready() -> void:
	RunRng.start(1)
	WeatherManager.set_plan(&"clear", &"summer", time)
	super()
	_shoot.call_deferred()


## The fight core alone: no streamed map around it.
func _build_streamer() -> void:
	pass


func _shoot() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	GameState.god_mode = true
	city.visible = show_city
	monster.ai.frozen = true
	while is_loading():
		await get_tree().process_frame
	mech.controller.queue_free()
	mech.controller = null
	monster.global_position = mech.global_position + Vector3(22.0, 0.0, -135.0)
	monster.rotation.y = PI + 0.6
	stage()
	var bank: CockpitBank = CockpitBank.get_bank()
	if ids.is_empty():
		for d: CockpitDef in bank.cockpits:
			ids.append(String(d.id))
	for i: int in ids.size():
		mech.cockpit.swap_cockpit(bank.get_def(StringName(ids[i])))
		if states[0] != "calm":
			Events.comms.emit("CONTROL: Hostile is wounded. Keep the pressure on its left side, the site cannot take much more.", 600.0)
			Events.objective_changed.emit("PROTECT THE POWER STATION")
		await _frames(26)  # the upscaler settles
		for s: String in states:
			say(s)
			await _frames(3)
			if s == "phase":
				Events.mech_shield_blocked.emit(true)  # its ripple is short
			await _frames(1)
			await _save(get_viewport().get_texture(), "%s_%s" % [s, ids[i]])
	var sheet := Image.create_empty(CockpitScreen.SIZE.x * 8, CockpitScreen.SIZE.y * 4, false, Image.FORMAT_RGBA8)
	for i: int in 7:
		var img: Image = (mech.cockpit.screens[i].get_parent() as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		@warning_ignore("integer_division")
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(i % 4, i / 4) * img.get_size())
	sheet.save_png("%s/%s_screens.png" % [out, states[-1]])
	print("cockpit_capture: ", ProjectSettings.globalize_path(out))
	get_tree().quit(0)


func stage() -> void:
	mech.input.aim_target = monster.global_position + Vector3.UP * 30.0
	if states[0] == "calm":
		return
	var it: MechIntegrity = mech.integrity
	for c: StringName in [&"left_arm", &"torso", &"sensors", &"legs", &"cockpit"]:
		it.hp[c] = it.max_hp(c) * float({&"left_arm": 0.28, &"torso": 0.55, &"sensors": 0.9, &"legs": 0.72, &"cockpit": 0.85}[c])
		it.armor[c] = float(it.hp[c]) / it.max_hp(c) - 0.1
	for i: int in 3:
		(it.marks[&"torso"] as DamageMarks).add(Vector3(float(i) * 2.0, 0.0, 0.0), 0.5, 0.1, DamageMarks.Type.DENT)
	it.charges = 2
	it.structure = mech.stats.structure_max * 0.63
	mech.weapons.ammo = 5.0
	for id: StringName in [&"right_arm", &"plate_1"]:
		monster.kill_part(id)
	monster.model.hp[&"head"] = float(monster.model.max_hp[&"head"]) * 0.4
	monster.model.adaptation.resist[MonsterAdaptation.Category.PLASMA] = monster.model.adaptation.cap
	monster.model.adaptation.resist[MonsterAdaptation.Category.KINETIC] = monster.model.adaptation.cap * 0.55
	mech.scan.scanned[&"monster"] = true
	mech.support.call_in(0)
	for a: AttackStats in monster.stats.attacks:
		if a.id == &"claw_swipe":
			monster.ai.brain.force_attack(a)
	var def: MissionDef = RunMapConfig.get_config().missions.filter(func(m: MissionDef) -> bool: return m.kind == MissionDef.Kind.DEFEND)[0]
	var tracker := MissionTracker.new()
	add_child(tracker)
	tracker.setup(self, def, &"fast")
	tracker.objective.site_hp = def.site_hp * 0.7


## Turns the cockpit to `s`: what the last state said goes first.
func say(s: String) -> void:
	if s == "calm":
		return
	var glass: HudCanvas = mech.cockpit.glass_hud
	glass.active_banners.clear()
	glass.active_phase_card = {}
	glass.threats.clear()
	Events.enemy_lock_warning.emit(false, Vector3.ZERO)
	var it: MechIntegrity = mech.integrity
	it.menu_open = s == "repair"
	it.menu_index = it.ids.find(&"torso")
	it.hp[&"reactor"] = it.max_hp(&"reactor") * (0.2 if s == "alerts" else 1.0)
	mech.heat.heat = mech.heat.max_heat * 0.82
	mech.heat.overheat_left = 60.0 if s == "alerts" else 0.0
	mech.heat.overheat_duration = 60.0
	mech.stun_left = 60.0 if s == "stunned" else 0.0
	mech.stats.sensor_tier = SensorTierDef.Tier.ELITE if s == "phase" else SensorTierDef.Tier.BASIC
	if s == "phase":
		Events.phase_changed.emit(1, 2)
	elif s == "alerts":
		Events.condition_event.emit(&"WEAPON_DISABLED", "LEFT ARM")
		Events.condition_event.emit(&"ARMOR_BREACH", "TORSO")
		Events.enemy_lock_warning.emit(true, monster.global_position)
		Events.monster_telegraph.emit(&"claw_swipe", monster.global_position)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _save(tex: Texture2D, label: String) -> void:
	await RenderingServer.frame_post_draw
	tex.get_image().save_png("%s/%s.png" % [out, label])
	print("cockpit_capture: ", label)
