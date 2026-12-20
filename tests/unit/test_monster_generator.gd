extends GutTest
## Spec v2 M17: MonsterGenerator builds valid, deterministic monsters whose
## size classes play differently; plans ban their attacks; generated bodies
## build and take hits.

const SEEDS: int = 1000

var rules: AttackRules
var mech: MechStats
var hard: float
var cfg: MonsterGenConfig


func before_all() -> void:
	rules = load(MonsterGenerator.RULES_PATH) as AttackRules
	mech = load(Mech.STATS_PATH) as MechStats
	hard = (load(MonsterGenerator.HARD_PATH) as DifficultyPreset).telegraph_mult
	cfg = MonsterGenConfig.get_config()


func _ids(s: MonsterStats) -> Array[StringName]:
	var out: Array[StringName] = []
	for a: AttackStats in s.attacks:
		out.append(a.id)
	return out


func _total_hp(s: MonsterStats) -> float:
	var t: float = 0.0
	for ps: MonsterPartStats in s.parts:
		t += ps.max_hp
	return t


func _signature(s: MonsterStats) -> String:
	var attacks: Array = []
	for a: AttackStats in s.attacks:
		attacks.append([a.id, a.windup, a.recovery, a.reach, a.damage, a.weight])
	var parts: Array = []
	for ps: MonsterPartStats in s.parts:
		parts.append([ps.id, ps.max_hp, ps.armor_pct, ps.mult_fire, ps.mult_shock])
	return var_to_str([s.display_name, s.plan, s.size_class, s.body_scale, s.skin_hue, s.abilities, s.traits,
		s.walk_speed, s.attack_interval, s.band_close, s.profile, attacks, parts])


func test_a_thousand_seeds_generate_valid_monsters() -> void:
	var failures: PackedStringArray = []
	var plans: Dictionary = {}
	var sizes: Dictionary = {}
	for i: int in SEEDS:
		var s: MonsterStats = MonsterGenerator.generate(i, -1, i % 3)
		plans[s.plan] = true
		sizes[s.size_class] = true
		# Every validator, bot dodge simulation included, at the hardest telegraph.
		var errors: PackedStringArray = AttackValidator.validate(s, rules, mech, hard)
		if not errors.is_empty():
			failures.append("seed %d: %s" % [i, errors[0]])
		var contact: bool = false
		for a: AttackStats in s.attacks:
			contact = contact or a.shape in [AttackStats.Shape.ARC, AttackStats.Shape.SWEEP]
			if a.max_phase > s.final_phase() or a.min_phase > a.max_phase:
				failures.append("seed %d: %s phases %d-%d" % [i, a.id, a.min_phase, a.max_phase])
		if not contact or s.parts.size() != 12 or s.final_phase() != 3 \
				or s.abilities.size() < cfg.ability_count.x or s.abilities.size() > cfg.ability_count.y \
				or s.traits.size() < cfg.trait_count.x or s.traits.size() > cfg.trait_count.y:
			failures.append("seed %d: malformed (%d parts, %d abilities, %d traits)" % [i, s.parts.size(), s.abilities.size(), s.traits.size()])
	assert_eq(failures, PackedStringArray(), "\n".join(failures.slice(0, 10)))
	assert_eq(plans.size(), cfg.plans.size(), "every body plan comes up")
	assert_eq(sizes.size(), cfg.sizes.size(), "every size class comes up")


func test_same_seed_same_monster() -> void:
	var base: String = var_to_str([cfg.base.attack_interval, cfg.base.crush_heights])
	var first: String = _signature(MonsterGenerator.generate(4242, 0))
	assert_eq(_signature(MonsterGenerator.generate(4242, 0)), first)
	assert_eq(var_to_str([cfg.base.attack_interval, cfg.base.crush_heights]), base, "the library's base is left as it was")
	var differ: int = 0
	for i: int in 10:
		differ += int(_signature(MonsterGenerator.generate(i)) != _signature(MonsterGenerator.generate(i + 100)))
	assert_eq(differ, 10, "different seeds, different monsters")


func test_size_classes_play_differently() -> void:
	var avg: Array[Dictionary] = []
	for size: int in cfg.sizes.size():
		var d: Dictionary = {"speed": 0.0, "hp": 0.0, "scale": 0.0, "reach": 0.0, "grab": 0}
		for i: int in 20:
			var s: MonsterStats = MonsterGenerator.generate(i, size)
			d["speed"] = float(d["speed"]) + s.walk_speed / 20.0
			d["hp"] = float(d["hp"]) + _total_hp(s) / 20.0
			d["scale"] = float(d["scale"]) + s.body_scale / 20.0
			d["reach"] = float(d["reach"]) + s.band_close / 20.0
			d["grab"] = int(d["grab"]) + int(_ids(s).has(&"grab"))
			# Standing height inside the spec v2.3 band for the class.
			var band: Vector2 = [Vector2(30.0, 45.0), Vector2(50.0, 90.0)][size]
			assert_between(s.height, band.x, band.y, "%s height" % s.size_class)
		avg.append(d)
	var standard: Dictionary = avg[0]
	var large: Dictionary = avg[1]
	assert_eq(cfg.sizes.map(func(c: SizeClass) -> StringName: return c.id), [&"standard", &"large"], "spec v2.3: no Small class")
	assert_gt(float(standard["speed"]), float(large["speed"]), "standard is faster")
	assert_lt(float(standard["hp"]), float(large["hp"]), "standard is frailer")
	assert_lt(float(standard["reach"]), float(large["reach"]), "large reaches furthest")
	assert_lt(float(standard["scale"]), float(large["scale"]))
	assert_gt(int(standard["grab"]), 0, "a mech-sized monster can grab")


## Spec v2.3 3.1: no monster is shorter than the mech, hunted, apex or any
## region, over a thousand seeds.
func test_every_monster_is_at_least_mech_height() -> void:
	var short: PackedStringArray = []
	for i: int in SEEDS:
		var s: MonsterStats = MonsterGenerator.generate(i, -1, i % 3)
		var plan: BodyPlan = cfg.plans.filter(func(b: BodyPlan) -> bool: return b.style == s.plan)[0]
		if s.height < MonsterGenerator.MIN_HEIGHT or absf(s.body_scale * plan.height - s.height) > 0.01:
			short.append("seed %d: %.1f m" % [i, s.height])
	for def: ApexDef in ApexDef.all():
		var s: MonsterStats = MonsterGenerator.apex(def, 1)
		assert_between(s.height, 50.0, 90.0, "%s is Large" % def.id)
	assert_eq(short, PackedStringArray(), "\n".join(short.slice(0, 10)))


func test_plans_ban_attacks_and_name_parts() -> void:
	for i: int in 200:
		var s: MonsterStats = MonsterGenerator.generate(i)
		if s.plan == BodyPlan.Style.QUADRUPED:
			assert_false(_ids(s).has(&"grab"), "quadrupeds do not grab")
			assert_eq(s.part_name(&"left_arm"), "L FORELEG")
		elif s.plan == BodyPlan.Style.FLYER:
			assert_false(_ids(s).has(&"stomp"), "flyers do not stomp")
			assert_eq(s.part_name(&"left_arm"), "L WING CLAW")
		elif s.plan == BodyPlan.Style.SERPENTINE:
			assert_false(_ids(s).has(&"stomp"), "serpents do not stomp")
			assert_eq(s.part_name(&"left_leg"), "FORE COIL")
		else:
			assert_eq(s.part_name(&"left_arm"), "LEFT ARM")


func test_deeper_regions_bring_bigger_monsters() -> void:
	var large: Array[int] = [0, 0]
	for i: int in 300:
		large[0] += int(MonsterGenerator.generate(i, -1, 0).size_class == &"large")
		large[1] += int(MonsterGenerator.generate(i, -1, 2).size_class == &"large")
	assert_gt(large[1], large[0] * 2)


func test_an_unfair_attack_is_slowed_down_or_dropped() -> void:
	var s: MonsterStats = MonsterGenerator.generate(7, 1)
	var a := (s.attacks[0] as AttackStats).duplicate() as AttackStats
	a.id = &"too_fast"
	a.telegraph_sfx = &"too_fast_cue"
	a.windup = 0.1
	s.attacks.append(a)
	MonsterGenerator._repair(s, cfg)
	assert_eq(AttackValidator.validate(s, rules, mech, hard), PackedStringArray())
	assert_true(not _ids(s).has(&"too_fast") or a.windup > 0.1, "repaired or dropped")


func test_intel_reveals_more_when_scouted() -> void:
	var s: MonsterStats = MonsterGenerator.generate(11)
	var partial: PackedStringArray = MonsterGenerator.intel(s, false)
	var full: PackedStringArray = MonsterGenerator.intel(s, true)
	assert_eq(partial.size(), 3, "size, element hint, one trait")
	assert_string_contains(partial[0], s.display_name.to_upper())
	assert_gt(full.size(), partial.size())
	assert_string_contains("\n".join(full), "Abilities:")
	assert_string_contains("\n".join(full), "Weak points:")


func test_generated_bodies_build_and_take_hits() -> void:
	var seen: Dictionary = {}
	var i: int = 0
	while seen.size() < cfg.plans.size():
		var s: MonsterStats = MonsterGenerator.generate(i)
		i += 1
		if seen.has(s.plan):
			continue
		seen[s.plan] = true
		var mon := Monster.new()
		mon.stats = s
		add_child_autofree(mon)
		await wait_physics_frames(1)
		assert_almost_eq(mon.body.scale.x, s.body_scale, 0.001)
		# BodyPlan.height matches what MonsterBody actually lays out.
		var top: float = 0.0
		for mi: Node in mon.body.find_children("*", "MeshInstance3D", true, false):
			if (mi as MeshInstance3D).is_visible_in_tree():
				top = maxf(top, ((mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()).end.y)
		assert_between(top - mon.global_position.y, s.height * 0.98, s.height * 1.1, "plan %d stands %.1f m tall" % [s.plan, s.height])
		for ps: MonsterPartStats in s.parts:
			assert_true(mon.body.hitboxes.has(ps.id), "%s has %s hitboxes" % [s.plan, ps.id])
		var hb: Area3D = (mon.body.hitboxes[&"left_leg"] as Array)[0]
		var info := DamageInfo.make(100.0, DamageInfo.Type.KINETIC, hb.global_position, Vector3.FORWARD, null)
		mon.take_hit(info, hb)
		assert_lt(mon.model.fraction(&"left_leg"), 1.0, "plan %d leg takes damage" % s.plan)


func test_scout_intel_is_bought_per_mission_and_saved() -> void:
	RunState.new_run(3)
	RunState.money = 1000
	var price: int = RunState.scout_price()
	assert_gt(price, 0)
	assert_true(RunState.buy_intel())
	assert_eq(RunState.money, 1000 - price)
	assert_false(RunState.buy_intel(), "once per mission")
	var d: Dictionary = RunState.to_dict()
	RunState.from_dict(d)
	assert_true(RunState.scouted, "saved")
	assert_eq(_signature(MonsterGenerator.for_mission()), _signature(MonsterGenerator.for_mission()), "the briefing shows the monster that comes")
	RunState.win_mission(load(Mech.STATS_PATH) as MechStats, 0)
	assert_false(RunState.scouted, "the next monster is unknown")
	var old: Dictionary = {"version": 5, "data": d.duplicate()}
	(old["data"] as Dictionary).erase("scouted")
	assert_false(bool((SaveManager.migrate(old)["data"] as Dictionary)["scouted"]), "v5 saves migrate")
	RunState.active = false
