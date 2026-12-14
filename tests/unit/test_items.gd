extends GutTest
## Modules, affixes, sets and relics (spec v2 9): the catalog is valid,
## each kind of effect reaches the resolved stats, rolls are seeded, and
## owned modules and loadouts survive a save.

const TSR := preload("res://tests/unit/test_stat_resolver.gd")

var base: MechStats
var cat: ItemCatalog


func before_each() -> void:
	base = load("res://data/mech/mech_stats.tres") as MechStats
	cat = ItemCatalog.get_catalog()


func _key_ok(k: StringName, obj: Object) -> bool:
	if String(k).begins_with("hp_"):
		return k == &"hp_all" or base.components.any(func(c: MechComponentStats) -> bool: return "hp_" + String(c.id) == k)
	return k in obj


func test_catalog_is_valid() -> void:
	var ids: Array[StringName] = []
	for d: ModuleDef in cat.modules:
		assert_false(ids.has(d.id), "%s listed once" % d.id)
		ids.append(d.id)
		assert_ne(d.display_name, "", d.id)
		assert_true(d.rarity_min <= d.rarity_max and d.rarity_max <= ItemCatalog.Rarity.LEGENDARY, d.id)
		assert_eq(d.slot == ModuleDef.Slot.ARM, d.weapon != null and d.weapon.behavior != WeaponStats.Behavior.NONE,
			"%s: arm modules and only they carry an arm weapon" % d.id)
		if d.weapon:
			assert_eq(d.weapon.id, d.id, "a weapon module shares its weapon's id")
			assert_gt(d.weight_total(), 0.0, d.id)
		if d.set_id != &"":
			assert_not_null(cat.set_def(d.set_id), d.id)
		for dict: Dictionary in [d.stat_add, d.stat_mult]:
			for k: StringName in dict:
				assert_true(_key_ok(k, base), "%s: %s" % [d.id, k])
	for a: AffixDef in cat.affixes:
		for dict: Dictionary in [a.stat_add, a.stat_mult]:
			for k: StringName in dict:
				assert_true(_key_ok(k, base), "%s: %s" % [a.id, k])
		for k: StringName in a.weapon_mult:
			assert_true(k in WeaponStats.new(), "%s: %s" % [a.id, k])
		for x: StringName in a.exclusive_with:
			assert_not_null(cat.affix(x), "%s excludes %s" % [a.id, x])
	for s: SetDef in cat.sets:
		var pieces: int = cat.modules.filter(func(d: ModuleDef) -> bool: return d.set_id == s.id).size()
		assert_gte(pieces, 4, "%s has four pieces" % s.id)
		for dict: Dictionary in [s.two, s.three, s.four]:
			for k: StringName in dict:
				assert_true(_key_ok(k, base), "%s: %s" % [s.id, k])
	for r: RelicDef in cat.relics:
		for dict: Dictionary in [r.stat_add, r.stat_mult]:
			for k: StringName in dict:
				assert_true(_key_ok(k, base), "%s: %s" % [r.id, k])
	assert_eq(cat.affix_count.size(), ItemCatalog.Rarity.size())


func test_every_arm_weapon_fires() -> void:
	for d: ModuleDef in cat.modules:
		if d.slot != ModuleDef.Slot.ARM:
			continue
		var w := ArmWeapon.new(d.weapon)
		var n: int = 0
		for i: int in 300:
			n += w.update(1.0 / 60.0, i < 240, false, false, true, 1.0)
		assert_gt(n, 0, "%s fires" % d.id)


func test_module_effects_reach_the_stats() -> void:
	var s: MechStats = StatResolver.resolve(base, TSR.loadout({&"head": &"thermal_vision", &"legs": &"tracked_legs",
		&"back": &"heat_sink_fins"}))
	assert_eq(s.thermal, 1.0)
	assert_eq(s.weight_capacity, base.weight_capacity + 25.0)
	assert_almost_eq(s.cruise_speed, base.cruise_speed * 0.85, 0.001)
	assert_eq(s.heat_dissipation, base.heat_dissipation + 5.0)
	var legs: MechComponentStats = s.components.filter(func(c: MechComponentStats) -> bool: return c.id == &"legs")[0]
	var base_legs: MechComponentStats = base.components.filter(func(c: MechComponentStats) -> bool: return c.id == &"legs")[0]
	assert_almost_eq(legs.max_hp, base_legs.max_hp * 1.3, 0.01, "hp_legs scales the legs only")
	assert_eq(StatResolver.resolve(base, TSR.loadout({&"torso": &"overclocked_reactor"})).passive_heat, 3.0, "heat cost")


func test_affixes_change_the_weapon() -> void:
	var rotary: WeaponStats = load("res://data/mech/weapon_stats_rotary.tres") as WeaponStats
	var m := ModuleInstance.make(&"rotary", ItemCatalog.Rarity.RARE, [&"incendiary", &"armor_piercing", &"overclocked"] as Array[StringName], 7)
	var w: WeaponStats = StatResolver.weapon(m)
	assert_eq(w.damage_type, DamageInfo.Type.FIRE)
	assert_eq(w.pierce, 0.25)
	assert_almost_eq(w.fire_rate, rotary.fire_rate * 1.2, 0.001)
	assert_almost_eq(w.damage, rotary.damage * m.quality(), 0.001)
	assert_gt(m.quality(), 1.0, "a rare rolls better than a common")
	assert_eq(m.quality(), ModuleInstance.make(&"rotary", ItemCatalog.Rarity.RARE, [], 7).quality(), "the seed fixes the roll")
	assert_eq(rotary.fire_rate, 18.0, "the catalog's weapon is untouched")
	var light: MechStats = StatResolver.resolve(base, TSR.loadout({}))
	var lo := TSR.loadout({})
	lo.slots[&"right_arm"] = ModuleInstance.make(&"rotary", 1, [&"lightweight"] as Array[StringName])
	assert_almost_eq(StatResolver.resolve(base, lo).loadout_weight - light.loadout_weight, rotary.weight * 0.7, 0.001)


func test_rolls_follow_rarity_and_exclusivity() -> void:
	var elements: Array[StringName] = [&"incendiary", &"corrosive", &"shocking", &"explosive"]
	var rotary: ModuleDef = cat.module(&"rotary")
	for seed_i: int in 200:
		var m := ModuleInstance.roll(rotary, ItemCatalog.Rarity.EPIC, seed_i)
		assert_eq(m.affix_ids.size(), cat.affix_count[ItemCatalog.Rarity.EPIC])
		assert_lte(m.affix_ids.filter(func(a: StringName) -> bool: return elements.has(a)).size(), 1, "one element at most")
		for a: AffixDef in m.affixes():
			assert_true(a.slots.has(ModuleDef.Slot.ARM), "%s fits an arm" % a.id)
	assert_eq(ModuleInstance.roll(rotary, 2, 99).affix_ids, ModuleInstance.roll(rotary, 2, 99).affix_ids, "seeded")
	assert_eq(ModuleInstance.roll(rotary, 0, 99).affix_ids.size(), 0, "commons roll no affixes")


func test_sets_bonus_by_pieces() -> void:
	var two: MechStats = StatResolver.resolve(base, TSR.loadout({&"right_arm": &"flamethrower", &"utility": &"extinguisher"}))
	assert_almost_eq(two.fire_damage_bonus, 0.2, 0.001)
	assert_eq(two.ignite_chance, 0.0)
	var three: MechStats = StatResolver.resolve(base, TSR.loadout({&"right_arm": &"flamethrower", &"utility": &"extinguisher",
		&"back": &"heat_sink_fins"}))
	assert_almost_eq(three.ignite_chance, 0.25, 0.001, "three pieces: ignite")
	assert_almost_eq(three.fire_damage_bonus, 0.2, 0.001)


func test_relics_and_ammo() -> void:
	var s: MechStats = StatResolver.resolve(base, Loadout.starter(), [&"overcharger"] as Array[StringName])
	assert_almost_eq(s.reactor_output, base.reactor_output * 1.2, 0.001)
	var rotary := ModuleInstance.make(&"rotary")
	var plasma := ModuleInstance.make(&"plasma")
	assert_eq(StatResolver.weapon(rotary, Loadout.Ammo.ARMOR_PIERCING).pierce, StatResolver.AP_PIERCE)
	assert_eq(StatResolver.weapon(plasma, Loadout.Ammo.ARMOR_PIERCING).pierce, 0.0, "ammo is for ballistic arms")
	var he: WeaponStats = StatResolver.weapon(rotary, Loadout.Ammo.HIGH_EXPLOSIVE)
	assert_eq(he.damage_type, DamageInfo.Type.EXPLOSIVE)
	assert_eq(he.projectile_kind, ProjectileManager.Kind.SHELL)
	assert_eq(StatResolver.weapon(ModuleInstance.make(&"missiles"), Loadout.Ammo.INCENDIARY).damage_type, DamageInfo.Type.EXPLOSIVE)


func test_two_handed_takes_both_arms() -> void:
	var lo: Loadout = Loadout.starter()
	var siege := ModuleInstance.make(&"siege_cannon")
	assert_false(lo.fits(&"left_arm", siege), "two-handed goes in the right arm")
	var out: Array[ModuleInstance] = lo.equip(&"right_arm", siege)
	assert_eq(out.size(), 2, "both arm modules come out")
	assert_true(lo.two_handed())
	assert_null(lo.get_module(&"left_arm"))
	assert_eq(StatResolver.arm(lo, &"left_arm").id, &"none")
	out = lo.equip(&"left_arm", ModuleInstance.make(&"shotgun"))
	assert_eq(out, [siege] as Array[ModuleInstance], "an arm weapon in the left arm takes the cannon out")
	assert_false(lo.fits(&"head", ModuleInstance.make(&"shotgun")))


func test_instances_and_loadouts_survive_json() -> void:
	var lo: Loadout = Loadout.starter()
	lo.equip(&"head", ModuleInstance.roll(cat.module(&"thermal_vision"), 3, 0x7FFF_FFFF_FFFF_0001))
	lo.ammo = Loadout.Ammo.INCENDIARY
	var back: Loadout = Loadout.from_dict(JSON.parse_string(JSON.stringify(lo.to_dict())) as Dictionary)
	assert_eq(back.to_dict(), lo.to_dict())
	assert_eq(back.get_module(&"head").roll_seed, 0x7FFF_FFFF_FFFF_0001, "64-bit seeds survive")
	assert_eq(back.get_module(&"head").quality(), lo.get_module(&"head").quality())
	assert_eq(back.ammo, Loadout.Ammo.INCENDIARY)


func test_hangar_swaps_modules_and_warns() -> void:
	var path: String = SaveManager.run_path
	var rng: Dictionary = RunRng.save_state()
	SaveManager.run_path = "user://test_saves/hangar.json"
	RunState.new_run(5)
	assert_eq(RunState.inventory.size(), 0, "a run starts with the starter loadout only")
	RunState.inventory.append(ModuleInstance.make(&"siege_cannon"))
	var h := Hangar.new()
	add_child_autofree(h)
	h.open()
	var n: int = RunState.inventory.size()
	var siege: ModuleInstance = RunState.inventory.filter(func(m: ModuleInstance) -> bool: return m.def_id == &"siege_cannon")[0]
	h.slot = &"right_arm"
	h._install(siege)
	assert_eq(RunState.loadout.get_module(&"right_arm"), siege)
	assert_eq(RunState.inventory.size(), n + 1, "both arm weapons back, the cannon out")
	assert_true(SaveManager.has_run(), "a change saves the run")
	var ok: String = Hangar.stats_text(StatResolver.resolve(base, Loadout.starter()))
	assert_false(ok.contains("OVERWEIGHT") or ok.contains("OVER-DRAW"), ok)
	var heavy: String = Hangar.stats_text(StatResolver.resolve(base, TSR.loadout({&"right_arm": &"siege_cannon",
		&"shoulder_l": &"cluster_rack", &"shoulder_r": &"tesla_coil", &"torso": &"ablative_plating", &"back": &"nanite_cloud"})))
	assert_true(heavy.contains("OVERWEIGHT") and heavy.contains("OVER-DRAW"), heavy)
	SaveManager.clear_run()
	SaveManager.run_path = path
	RunRng.load_state(rng)
	RunState.active = false


const SLOT_FOR: Dictionary = {ModuleDef.Slot.HEAD: &"head", ModuleDef.Slot.TORSO: &"torso", ModuleDef.Slot.ARM: &"right_arm",
	ModuleDef.Slot.SHOULDER: &"shoulder_l", ModuleDef.Slot.BACK: &"back", ModuleDef.Slot.LEGS: &"legs",
	ModuleDef.Slot.UTILITY: &"utility"}


func _hp(s: MechStats) -> Dictionary:
	var out: Dictionary = {}
	for c: MechComponentStats in s.components:
		out[c.id] = c.max_hp
	return out


## Spec v2 M14 accept: every affix changes what it says, on a module of a
## slot it rolls on (with it against the same module without it).
func test_every_affix_applies() -> void:
	for a: AffixDef in cat.affixes:
		var d: ModuleDef = null
		for x: ModuleDef in cat.modules:
			if a.slots.has(x.slot) and not x.two_handed and (x.weapon != null or a.slots.has(ModuleDef.Slot.HEAD)):
				d = x
				break
		var slot: StringName = SLOT_FOR[d.slot]
		var without := Loadout.new()
		without.slots[slot] = ModuleInstance.make(d.id, 1, [], 3)
		var with := Loadout.new()
		with.slots[slot] = ModuleInstance.make(d.id, 1, [a.id] as Array[StringName], 3)
		var s0: MechStats = StatResolver.resolve(base, without)
		var s1: MechStats = StatResolver.resolve(base, with)
		for k: StringName in a.stat_add:
			assert_almost_eq(float(s1.get(k)), float(s0.get(k)) + a.stat_add[k], 0.001, "%s: %s" % [a.id, k])
		for k: StringName in a.stat_mult:
			if String(k).begins_with("hp_"):
				for c: StringName in _hp(s0):
					assert_almost_eq(_hp(s1)[c], _hp(s0)[c] * a.stat_mult[k], 0.01, "%s: %s %s" % [a.id, k, c])
			else:
				assert_almost_eq(float(s1.get(k)), float(s0.get(k)) * a.stat_mult[k], 0.001, "%s: %s" % [a.id, k])
		if a.weight_mult > 0.0:
			assert_almost_eq(s1.loadout_weight, s0.loadout_weight * a.weight_mult, 0.001, "%s: weight" % a.id)
		var w0: WeaponStats = StatResolver.weapon(without.slots[slot])
		var w1: WeaponStats = StatResolver.weapon(with.slots[slot])
		if w0 == null:
			continue
		for k: StringName in a.weapon_mult:
			assert_almost_eq(float(w1.get(k)), float(w0.get(k)) * a.weapon_mult[k], 0.5, "%s: %s" % [a.id, k])
		if a.sets_type:
			assert_eq(w1.damage_type, a.damage_type, "%s: damage type" % a.id)
		assert_almost_eq(w1.pierce, w0.pierce + a.pierce, 0.001, "%s: pierce" % a.id)
		assert_almost_eq(w1.blast_radius, w0.blast_radius + a.blast_add, 0.001, "%s: blast" % a.id)


## Spec v2 M14 accept: every set gives its 2, 3 and 4 piece bonuses, each
## on top of the last, and nothing at 1 piece. Expected values: the
## chassis plus every add (pieces and set), then every mult.
func test_every_set_applies_by_pieces() -> void:
	for sd: SetDef in cat.sets:
		var pieces: Array[ModuleDef] = []
		for d: ModuleDef in cat.modules:
			if d.set_id == sd.id:
				pieces.append(d)
		for n: int in range(1, 5):
			var lo := Loadout.new()
			var adds: Array[Dictionary] = []
			var mults: Array[Dictionary] = []
			for d: ModuleDef in pieces.slice(0, n):
				assert_false(lo.slots.has(SLOT_FOR[d.slot]), "%s pieces fit together" % sd.id)
				lo.slots[SLOT_FOR[d.slot]] = ModuleInstance.make(d.id)
				adds.append(d.stat_add)
				mults.append(d.stat_mult)
			for b: Dictionary in [sd.two, sd.three, sd.four].slice(0, maxi(n - 1, 0)):
				adds.append(b)
			var s: MechStats = StatResolver.resolve(base, lo)
			for b: Dictionary in [sd.two, sd.three, sd.four]:
				for k: StringName in b:
					if String(k).begins_with("hp_"):
						continue
					var want: float = float(base.get(k))
					for d: Dictionary in adds:
						want += d.get(k, 0.0)
					for d: Dictionary in mults:
						want *= d.get(k, 1.0)
					assert_almost_eq(float(s.get(k)), want, 0.001, "%s at %d: %s" % [sd.id, n, k])
			if sd.three.has(&"hp_all") and n >= 3:
				var bare: MechStats = StatResolver.resolve(base, Loadout.new())
				for c: MechComponentStats in s.components:
					var want_hp: float = _hp(bare)[c.id] + sd.three[&"hp_all"]
					for d: Dictionary in mults:
						want_hp *= d.get(StringName("hp_" + String(c.id)), 1.0)
					assert_almost_eq(c.max_hp, want_hp, 0.01, "%s at %d: %s HP" % [sd.id, n, c.id])
