extends Scenario
## M2: every weapon against the target dummy (rotary, missiles, plasma, the
## arms' punch combo and pile bunker), overheat lockout, shield block and
## perfect-block reflection. M10: the rotary and lock-on loops play. V2 M2:
## each starter arm weapon's primary and alt-fire hit, overdrive then
## meltdown.

var blocks: Array[bool] = []


func configure_arena(a: Arena) -> void:
	a.use_target_dummy = true


func run() -> void:
	var mech: Mech = arena.mech
	var dummy: TargetDummy = GameState.monster as TargetDummy
	var w: MechWeapons = mech.weapons
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	Events.mech_shield_blocked.connect(func(perfect: bool) -> void: blocks.append(perfect))
	pilot.aim_node = dummy.part_node(&"core")
	await wait(1.5)

	var hits: int = dummy.hits
	mech.input.fire_right = true
	await wait(2.5)
	check(AudioManager.is_looping(&"rotary_fire") and AudioManager.is_looping(&"rotary_spin"), "the rotary's spin and fire loops play")
	mech.input.fire_right = false
	check(mech.heat.heat > 10.0, "sustained rotary fire builds heat (%.0f)" % mech.heat.heat)
	check(w.right.spread_deg > w.right.stats.spread_min_deg, "spread grows under sustained fire")
	await wait(0.5)
	check(dummy.hits - hits >= 10, "rotary rounds hit the swaying dummy (%d hits)" % (dummy.hits - hits))
	check(int(GameState.stats["shots_hit"]) > 0, "hits are counted in fight stats")

	pilot.aim_node = dummy.part_node(&"head")
	await wait(0.8)
	await wait(2.2)
	check(mech.target_id == &"head", "the part under the crosshair becomes the target")
	check(w.lock.is_locked(), "the shoulder pods lock on by themselves")
	check(AudioManager.is_looping(&"lock_solid"), "the locked tone plays")
	var salvo: int = w.salvo
	check(salvo > w.missiles.salvo_min, "salvo grows while held locked (%d)" % salvo)
	hits = dummy.hits
	var ammo: float = w.ammo
	pilot.press(&"shoulder_pressed")
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(ammo - w.ammo > salvo - 0.1, "salvo spends one missile each")
	await wait(5.0)
	check(float(dummy.hits - hits) >= salvo * 0.5, "homing missiles hit (%d of %d)" % [dummy.hits - hits, salvo])

	dummy.sway = 0.0
	pilot.aim_node = dummy.part_node(&"core")
	await wait(1.5)
	var dmg: float = dummy.damage_taken
	mech.input.fire_left = true
	await wait(2.2)
	check(w.left.charge >= 0.99, "plasma charges fully")
	mech.input.fire_left = false
	await wait(1.5)
	check(dummy.damage_taken - dmg >= 500.0, "charged plasma bolt hits hard (%.0f)" % (dummy.damage_taken - dmg))
	check(w.left.cooldown > 0.0, "plasma cools down after firing")

	mech.heat.add(mech.heat.max_heat)
	var fired: int = int(GameState.stats["shots_fired"])
	mech.input.fire_right = true
	await wait(1.0)
	mech.input.fire_right = false
	check(int(GameState.stats["shots_fired"]) == fired, "overheat locks the weapons")
	await wait(mech.heat.overheat_duration)
	check(not mech.heat.is_overheated(), "overheat ends after its duration")

	mech.global_position = dummy.global_position + Vector3(0.0, 0.0, 24.0)
	await wait(1.0)
	var sides: Array[int] = []
	var on_fired := func(id: StringName) -> void:
		if id == &"punch":
			sides.append(w.arms.side)
	Events.weapon_fired.connect(on_fired)
	dmg = dummy.damage_taken
	for i: int in 3:
		pilot.press(&"melee_pressed")
		await wait(0.2)
	await wait(0.8)
	Events.weapon_fired.disconnect(on_fired)
	check(sides == ([MechMelee.LEFT, MechMelee.RIGHT, MechMelee.LEFT] as Array[int]), "three taps throw a left-right-left punch combo %s" % [sides])
	check(dummy.damage_taken - dmg >= w.punch.damage * 3.0, "the punches connect (%.0f)" % (dummy.damage_taken - dmg))
	await wait(1.0)
	dmg = dummy.damage_taken
	pilot.press(&"alt_left_pressed")
	await wait(1.0)
	check(dummy.damage_taken - dmg >= 400.0, "the bunker button drives the pile bunker (%.0f)" % (dummy.damage_taken - dmg))

	mech.global_position = dummy.global_position + Vector3(0.0, 0.0, 60.0)
	mech.input.shield = true
	await wait(0.8)
	var cap: float = mech.shield.capacity
	_spit(dummy, mech)
	await wait(1.0)
	check(blocks.size() == 1 and not blocks[0], "raised shield blocks an acid shot")
	check(mech.shield.capacity < cap, "blocking drains the shield")
	mech.input.shield = false
	await wait(0.3)
	hits = dummy.hits
	mech.input.shield = true
	_spit(dummy, mech)
	await wait(2.0)
	check(blocks.size() == 2 and blocks[1], "a raise just before impact is a perfect block")
	check(dummy.hits > hits, "perfect block reflects the acid back into the dummy")
	mech.input.shield = false

	await _arm_weapons(mech, dummy, pilot)
	await _overdrive(mech, pilot)


## Each starter weapon on the right arm: its primary, then its alt-fire
## (a zoom is held with the trigger; the plasma's alt is the bunker, tested
## above).
func _arm_weapons(mech: Mech, dummy: TargetDummy, pilot: ScriptedPilot) -> void:
	var w: MechWeapons = mech.weapons
	mech.global_position = dummy.global_position + Vector3(0.0, 0.0, 90.0)
	pilot.aim_node = dummy.part_node(&"core")
	# A broken core comes back after RESPAWN; then it must outlast every weapon.
	await wait(TargetDummy.RESPAWN)
	dummy.hp[&"core"] = 1.0e9
	for path: String in MechWeapons.ARM_WEAPONS:
		var s := load(path) as WeaponStats
		mech.equip(MechWeapons.RIGHT, s)
		mech.heat.heat = 0.0
		await wait(0.3)
		var hits: int = dummy.hits
		mech.input.fire_right = true
		await wait(1.6)
		mech.input.fire_right = false
		await wait(0.8)
		check(dummy.hits > hits, "%s: the primary hits (%d)" % [s.id, dummy.hits - hits])
		if s.alt == WeaponStats.Alt.BUNKER:
			continue
		await wait(1.0)
		mech.heat.heat = 0.0
		hits = dummy.hits
		var alt_shots: int = 0
		if s.alt == WeaponStats.Alt.ZOOM:
			mech.input.alt_right = true
			await wait(0.4)
			check(w.zoom() < 1.0 and w.right.zoomed, "%s: holding the alt zooms in" % s.id)
			mech.input.fire_right = true
			for i: int in 60:
				await get_tree().physics_frame
				alt_shots += int(w.right.shot_alt)
			mech.input.fire_right = false
			mech.input.alt_right = false
		else:
			pilot.press(&"alt_right_pressed")
			for i: int in 90:
				await get_tree().physics_frame
				alt_shots += int(w.right.shot_alt)
		await wait(0.8)
		check(alt_shots > 0, "%s: the alt-fire fires" % s.id)
		check(dummy.hits > hits, "%s: and hits (%d)" % [s.id, dummy.hits - hits])
	mech.equip(MechWeapons.RIGHT, load(MechWeapons.ARM_WEAPONS[0]) as WeaponStats)


## Overdrive boosts speed and fire rate for its duration, then dumps heat.
func _overdrive(mech: Mech, pilot: ScriptedPilot) -> void:
	mech.heat.heat = 0.0
	var mob: float = mech.mobility_mult()
	pilot.press(&"overdrive_pressed")
	await wait(0.3)
	check(mech.overdrive.active(), "overdrive engages")
	check(mech.mobility_mult() > mob, "and boosts speed")
	await wait(mech.stats.overdrive_duration)
	check(mech.overdrive.state == Overdrive.State.MELTDOWN, "then melts down")
	check(mech.heat.heat > mech.heat.max_heat * mech.stats.meltdown_heat * 0.7, "dumping heat (%.0f)" % mech.heat.heat)


func _spit(dummy: TargetDummy, mech: Mech) -> void:
	# Spawned 30 m out so the shot reaches the shield inside the perfect window.
	var c: Vector3 = mech.shield_center()
	var from: Vector3 = c + (dummy.global_position + Vector3(0.0, 30.0, 0.0) - c).normalized() * 30.0
	var dir: Vector3 = (c - from).normalized()
	var info := DamageInfo.make(80.0, DamageInfo.Type.ACID, from, dir, dummy)
	info.radius = 3.0
	GameState.projectiles.fire(ProjectileManager.Kind.ACID, from, dir * 140.0, info, Layers.MONSTER_SHOTS, 3.0)
