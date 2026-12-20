class_name MonsterGenerator
extends RefCounted
## Builds a monster's MonsterStats from a seed (spec v2 11.1): size class,
## body plan, part types, abilities, traits and a behaviour profile from
## MonsterGenConfig, scaled to the size, on the 3-phase template. Every
## attack then goes through AttackValidator at the hardest telegraph: an
## unfair one gets longer windup and recovery until it passes, or is
## dropped. Same seed, same monster.

const RULES_PATH: String = "res://data/monster/attack_rules.tres"
## No monster is shorter than the player's mech (spec v2.3 3.1), m.
const MIN_HEIGHT: float = 30.0
const HARD_PATH: String = "res://data/difficulty/difficulty_hard.tres"
const ELEMENTS: PackedStringArray = ["kinetic", "acid", "explosive", "shock", "plasma", "fire"]
const BAND_NAMES: Dictionary = {AttackStats.Band.CLOSE: "close", AttackStats.Band.MID: "mid", AttackStats.Band.FAR: "long"}
## Part variant slot -> the part ids it covers.
const SLOTS: Dictionary = {
	&"head": [&"head"], &"jaw": [&"jaw"], &"arm": [&"left_arm", &"right_arm"], &"tail": [&"tail"],
	&"plate": [&"plate_1", &"plate_2", &"plate_3", &"plate_4"], &"leg": [&"left_leg", &"right_leg"],
}


## The run's monster for the pending node (without one, by mission count).
static func for_mission() -> MonsterStats:
	var n: RunMap.MapNode = RunState.current()
	if n and n.combat():
		return for_node(n)
	return generate(hash([RunRng.run_seed, &"monster", RunState.missions]), -1, RunState.region())


## A map node's monster (spec v2 11.1): its size class and region; Elite
## and Apex tougher; a Survive contract's relentless.
static func for_node(n: RunMap.MapNode) -> MonsterStats:
	var cfg := RunMapConfig.get_config()
	var s: MonsterStats = apex(ApexDef.pick(n.node_seed), n.node_seed) if n.type == RunMap.Type.APEX \
		else generate(n.node_seed, n.size, n.region, n.biome)
	if n.type == RunMap.Type.ELITE:
		toughen(s, cfg.elite_hp_mult, cfg.elite_damage_mult)
	var m: MissionDef = cfg.mission(n.mission)
	if m.aggression > 0.0:
		_mul(s, &"attack_interval", 1.0 / m.aggression)
	heat(s)
	return s


## The run's Heat levels (spec v2 5.7): tougher, faster, harder-hitting
## monsters that adapt faster.
static func heat(s: MonsterStats) -> void:
	toughen(s, RunState.effect(&"monster_hp_mult"), RunState.effect(&"monster_damage_mult"))
	s.walk_speed *= RunState.effect(&"monster_speed_mult")
	s.adapt_build *= RunState.effect(&"adapt_build_mult")


## Part HP and attack damage times `hp` and `damage` (attacks and parts
## are the generated monster's own copies).
static func toughen(s: MonsterStats, hp: float, damage: float) -> void:
	for p: MonsterPartStats in s.parts:
		p.max_hp *= hp
	for a: AttackStats in s.attacks:
		a.damage *= damage


## A hand-authored apex monster (spec v2 11.5): the def's fixed choices
## on its four phases, toughened by its multipliers.
static func apex(def: ApexDef, p_seed: int) -> MonsterStats:
	var s: MonsterStats = generate(p_seed, def.size, 2, &"city", def)
	toughen(s, def.hp_mult, def.damage_mult)
	return s


## `size` indexes MonsterGenConfig.sizes; -1 rolls it from the region's
## weights. A biome weighs the traits (BiomeDef.trait_weights). An ApexDef
## fixes the plan, parts, abilities, traits, look and phases.
static func generate(p_seed: int, size: int = -1, region: int = 0, biome: StringName = &"city", ap: ApexDef = null) -> MonsterStats:
	var cfg: MonsterGenConfig = MonsterGenConfig.get_config()
	var r := RandomNumberGenerator.new()
	r.seed = p_seed
	if size < 0:
		var w: Array[float] = []
		for c: SizeClass in cfg.sizes:
			w.append(c.region_weights[mini(region, c.region_weights.size() - 1)])
		size = pick(r, w)
	var sc: SizeClass = cfg.sizes[size]
	var plan: BodyPlan = cfg.plans[pick(r, weights(cfg.plans))]
	if ap:
		plan = _find(cfg.plans, ap.plan) as BodyPlan
	var s := cfg.base.duplicate() as MonsterStats
	s.display_name = cfg.name_first[r.randi() % cfg.name_first.size()] + cfg.name_last[r.randi() % cfg.name_last.size()]
	s.plan = plan.style
	s.size_class = sc.id
	s.part_names = plan.part_names
	s.skin_hue = r.randf_range(0.01, 1.0)
	s.height = lerpf(sc.height_min, sc.height_max, r.randf())
	if ap:
		s.apex = ap.id
		s.display_name = ap.display_name
		s.skin_hue = ap.skin_hue
		s.height = ap.height if ap.height > 0.0 else s.height
	s.height = maxf(s.height, MIN_HEIGHT)  # spec v2.3 3.1: never under mech size
	s.body_scale = s.height / plan.height
	s.body_radius = cfg.base.body_radius * s.body_scale
	_parts(s, cfg, sc, plan, r, ap.parts if ap else {})
	_scale(s, sc)
	s.walk_speed *= plan.walk_speed_mult
	s.fly_height = plan.fly_height * s.body_scale
	s.phase_thresholds = ap.phase_thresholds if ap else cfg.phase_thresholds
	var final: int = s.final_phase()
	var pool: Array[AttackStats] = cfg.moveset.duplicate()
	# Each phase unlocks an ability (spec v2 11.5): the first from phase 1.
	# Ones that wait for the core to open come last.
	var unlock: Dictionary = {}
	var chosen: Array = ap.abilities.map(func(id: StringName) -> Resource: return _find(cfg.abilities, id)) if ap \
		else _choose(r, cfg.abilities, r.randi_range(cfg.ability_count.x, cfg.ability_count.y))
	chosen.sort_custom(func(x: AbilityDef, y: AbilityDef) -> bool: return _core_locked(x) < _core_locked(y))
	for ab: AbilityDef in chosen:
		for a: AttackStats in ab.attacks:
			unlock[a.id] = s.abilities.size() + 1
		s.abilities.append(ab.id)
		pool.append_array(ab.attacks)
	var traits: Array = ap.traits.map(func(id: StringName) -> Resource: return _find(cfg.traits, id)) if ap \
		else _choose(r, cfg.traits, r.randi_range(cfg.trait_count.x, cfg.trait_count.y), BiomeDef.get_def(biome).trait_weights)
	for t: TraitDef in traits:
		s.traits.append(t.id)
		pool.append_array(t.attacks)
	var attacks: Array[AttackStats] = []
	var seen: Dictionary = {}
	for a0: AttackStats in pool:
		if seen.has(a0.id) or plan.banned.has(a0.id) or sc.banned.has(a0.id):
			continue
		seen[a0.id] = true
		var a: AttackStats = _attack(a0, s, sc, cfg, final)
		a.min_phase = mini(a.min_phase, int(unlock.get(a.id, a.min_phase)))
		attacks.append(a)
	s.attacks = attacks
	for t: TraitDef in traits:
		_apply_trait(s, t)
	_profile(s, cfg, r)
	_repair(s, cfg)
	return s


static func _core_locked(ab: AbilityDef) -> int:
	for a: AttackStats in ab.attacks:
		if a.requires == &"core_open":
			return 1
	return 0


## One variant per slot: HP, armor, a weakness and the model's size.
static func _parts(s: MonsterStats, cfg: MonsterGenConfig, sc: SizeClass, plan: BodyPlan, r: RandomNumberGenerator,
		forced: Dictionary = {}) -> void:
	var by_part: Dictionary = {}
	for slot: StringName in SLOTS:
		var opts: Array[PartVariant] = []
		for v: PartVariant in cfg.parts:
			if v.slot == slot:
				opts.append(v)
		if opts.is_empty():
			continue
		var v: PartVariant = opts[pick(r, weights(opts))]
		if forced.has(slot):
			v = _find(opts, forced[slot]) as PartVariant
		s.part_scale[slot] = v.look_scale
		s.part_types.append(v.display_name)
		for id: StringName in SLOTS[slot]:
			by_part[id] = v
		if v.weak_type >= 0:
			s.weak_points.append("%s (%s)" % [v.display_name, ELEMENTS[v.weak_type]])
	var parts: Array[MonsterPartStats] = []
	for ps0: MonsterPartStats in cfg.base.parts:
		var ps := ps0.duplicate() as MonsterPartStats
		ps.max_hp *= sc.hp_mult * plan.hp_mult
		var v: PartVariant = by_part.get(ps.id)
		if v:
			ps.max_hp *= v.hp_mult
			ps.armor_pct = clampf(ps.armor_pct + v.armor_add, 0.0, 0.75)
			if v.weak_type >= 0:
				var f: String = "mult_" + ELEMENTS[v.weak_type]
				ps.set(f, float(ps.get(f)) * v.weak_mult)
		parts.append(ps)
	s.parts = parts


## Pace and distances by size class.
static func _scale(s: MonsterStats, sc: SizeClass) -> void:
	var k: float = sc.reach_scale
	var b: float = s.body_scale
	s.walk_speed = sc.walk_speed
	s.turn_rate_deg = sc.turn_rate_deg
	s.band_close *= k
	s.band_mid *= k
	s.reach_height *= k
	s.avoid_distance *= k
	s.crush_radius *= b
	s.crush_ahead *= b
	_mul(s, &"crush_heights", b)
	s.walk_crush_damage *= sc.building_damage_mult
	s.charge_crush_damage *= sc.building_damage_mult
	s.transition_smash_damage *= sc.building_damage_mult
	for f: StringName in [&"pool_size", &"sever_pool_size", &"death_pool_size", &"death_crush_radius"]:
		s.set(f, float(s.get(f)) * b)
	_mul(s, &"attack_interval", sc.attack_interval_mult)


static func _attack(a0: AttackStats, s: MonsterStats, sc: SizeClass, cfg: MonsterGenConfig, final: int) -> AttackStats:
	var a := a0.duplicate() as AttackStats
	a.damage *= sc.damage_mult
	a.building_damage *= sc.building_damage_mult
	if a.shape in [AttackStats.Shape.ARC, AttackStats.Shape.SWEEP, AttackStats.Shape.GRAB, AttackStats.Shape.RING, AttackStats.Shape.CHARGE]:
		a.reach = maxf(a.reach * sc.reach_scale, s.body_radius + MonsterAI.MECH_RADIUS + cfg.min_reach_margin)
	a.min_phase = mini(a.min_phase, final)
	a.max_phase = mini(a.max_phase, final)
	a.combo_min_phase = mini(a.combo_min_phase, final)
	return a


static func _apply_trait(s: MonsterStats, t: TraitDef) -> void:
	for f: StringName in t.stat_mult:
		_mul(s, f, float(t.stat_mult[f]))
	for a: AttackStats in s.attacks:
		a.weight *= float(t.attack_weight.get(a.id, 1.0))
	for ps: MonsterPartStats in s.parts:
		ps.max_hp *= t.part_hp_mult
		ps.armor_pct = clampf(ps.armor_pct + t.part_armor_add, 0.0, 0.75)


## Behaviour profile (spec v2 11.1 step 6): aggression, patience, range.
static func _profile(s: MonsterStats, cfg: MonsterGenConfig, r: RandomNumberGenerator) -> void:
	var agg: float = r.randf_range(cfg.aggression.x, cfg.aggression.y)
	var pat: float = r.randf_range(cfg.patience.x, cfg.patience.y)
	var band: int = [AttackStats.Band.CLOSE, AttackStats.Band.MID, AttackStats.Band.FAR][r.randi() % 3]
	_mul(s, &"attack_interval", 1.0 / agg)
	s.pressure_rise *= agg
	s.replan_time *= pat
	for a: AttackStats in s.attacks:
		if a.bands & band:
			a.weight *= cfg.preferred_band_weight
	var words: PackedStringArray = ["aggressive" if agg > 1.08 else ("cautious" if agg < 0.92 else "steady")]
	if absf(pat - 1.0) > 0.15:
		words.append("patient" if pat > 1.0 else "restless")
	words.append("favours %s range" % BAND_NAMES[band])
	s.profile = ", ".join(words)


## AttackValidator on each attack alone: unfair timing grows by repair_step
## up to repair_tries times, then the attack is dropped.
static func _repair(s: MonsterStats, cfg: MonsterGenConfig) -> void:
	var rules := load(RULES_PATH) as AttackRules
	var mech := load(Mech.STATS_PATH) as MechStats
	var hard: float = (load(HARD_PATH) as DifficultyPreset).telegraph_mult
	var all: Array[AttackStats] = s.attacks
	var kept: Array[AttackStats] = []
	for a: AttackStats in all:
		s.attacks = [a]
		for i: int in cfg.repair_tries + 1:
			if AttackValidator.validate(s, rules, mech, hard).is_empty():
				kept.append(a)
				break
			a.windup *= cfg.repair_step
			a.recovery *= cfg.repair_step
	s.attacks = kept


## Briefing intel (spec v2 5.5): size, element hint and one trait; `full`
## (Scout Intel) adds the body plan, abilities, traits, part types, weak
## points and behaviour.
static func intel(s: MonsterStats, full: bool) -> PackedStringArray:
	var cfg: MonsterGenConfig = MonsterGenConfig.get_config()
	var size: SizeClass = _find(cfg.sizes, s.size_class) as SizeClass
	var out: PackedStringArray = ["%s, %s class" % [s.display_name.to_upper(), size.display_name if size else "unknown"]]
	if s.apex != &"":
		out[0] = "APEX: %s, %s" % [s.display_name.to_upper(), ApexDef.get_def(s.apex).title]
	var abilities: PackedStringArray = []
	var element: String = ""
	for id: StringName in s.abilities:
		var ab := _find(cfg.abilities, id) as AbilityDef
		abilities.append(ab.display_name)
		if element == "" and ab.element != DamageInfo.Type.KINETIC:
			element = ELEMENTS[ab.element]
	var traits: PackedStringArray = []
	for id: StringName in s.traits:
		traits.append((_find(cfg.traits, id) as TraitDef).display_name)
	out.append("Element: " + (element if element != "" else "none detected"))
	if not full:
		out.append("Trait: " + (traits[0] if not traits.is_empty() else "none"))
		return out
	for p: BodyPlan in cfg.plans:
		if p.style == s.plan:
			out.append("Body: " + p.display_name)
	out.append("Abilities: " + ", ".join(abilities))
	out.append("Traits: " + ", ".join(traits))
	out.append("Parts: " + ", ".join(s.part_types))
	out.append("Weak points: " + (", ".join(s.weak_points) if not s.weak_points.is_empty() else "none"))
	out.append("Behaviour: " + s.profile)
	return out


static func _find(list: Array, id: StringName) -> Resource:
	for x: Resource in list:
		if x.get(&"id") == id:
			return x
	return null


## Multiplies a float or every entry of a float array field.
## Scales a float field, or every entry of a float array field. The array
## is built anew: one read out of a duplicate() still shares its data with
## the original resource, and writing into it changed the library's base.
static func _mul(s: Resource, field: StringName, m: float) -> void:
	var v: Variant = s.get(field)
	if v is PackedFloat32Array:
		var arr := PackedFloat32Array()
		for x: float in v as PackedFloat32Array:
			arr.append(x * m)
		s.set(field, arr)
	else:
		s.set(field, float(v) * m)


static func weights(list: Array) -> Array[float]:
	var w: Array[float] = []
	for x: Resource in list:
		w.append(float(x.get(&"weight")))
	return w


static func pick(r: RandomNumberGenerator, w: Array) -> int:
	var total: float = 0.0
	for x: float in w:
		total += x
	var roll: float = r.randf() * total
	for i: int in w.size():
		roll -= w[i]
		if roll < 0.0:
			return i
	return w.size() - 1


## `n` distinct entries by weight, times `bias` by id.
static func _choose(r: RandomNumberGenerator, list: Array, n: int, bias: Dictionary = {}) -> Array:
	var left: Array = list.duplicate()
	var out: Array = []
	while out.size() < n and not left.is_empty():
		var w: Array[float] = weights(left)
		for i: int in left.size():
			w[i] *= float(bias.get(left[i].get(&"id"), 1.0))
		out.append(left.pop_at(pick(r, w)))
	return out
