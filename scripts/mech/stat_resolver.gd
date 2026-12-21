class_name StatResolver
extends RefCounted
## The mech's effective stats from the chassis, its modules, their affixes,
## sets, the run's relics and the consumables for this mission (spec v2
## 9.1), a pure function; and each weapon module's effective WeaponStats.
## Weight class (7.1) from installed weight against the chassis capacity:
## Light and Heavy change acceleration, turn rate, dash charges and
## stagger; past the capacity an escalating strain also cuts top speed.
## Power (7.5): a total draw above the reactor output scales every system
## down in proportion (PowerSystem.supply).

enum WeightClass { LIGHT, MEDIUM, HEAVY }

## Strain never takes more than this share of speed.
const MAX_STRAIN: float = 0.75
## Ammo types (7.7) change ballistic arm weapons (bullets and shells).
const AP_PIERCE: float = 0.5
const HE_BLAST: float = 2.5
const HE_DAMAGE: float = 0.85
const INCENDIARY_DAMAGE: float = 0.9


static func resolve(base: MechStats, loadout: Loadout, relics: Array[StringName] = [], consumables: Array[StringName] = [],
		extras: Array[RelicDef] = []) -> MechStats:
	var s: MechStats = base.duplicate() as MechStats
	var adds: Array[Dictionary] = []
	var mults: Array[Dictionary] = []
	var pieces: Dictionary[StringName, int] = {}
	for m: ModuleInstance in loadout.modules():
		var d: ModuleDef = m.def()
		var wm: float = 1.0
		for a: AffixDef in m.affixes():
			wm *= a.weight_mult if a.weight_mult > 0.0 else 1.0
			adds.append(a.stat_add)
			mults.append(a.stat_mult)
		s.loadout_weight += d.weight_total() * wm
		s.power_draw += d.power_total()
		s.passive_heat += d.heat_cost
		adds.append(d.stat_add)
		mults.append(d.stat_mult)
		if d.set_id != &"":
			pieces[d.set_id] = pieces.get(d.set_id, 0) + 1
	var cat := ItemCatalog.get_catalog()
	for id: StringName in pieces:
		var sd: SetDef = cat.set_def(id)
		for n: int in [2, 3, 4]:
			if pieces[id] >= n:
				adds.append([sd.two, sd.three, sd.four][n - 2] as Dictionary)
	for id: StringName in relics:
		adds.append(cat.relic(id).stat_add)
		mults.append(cat.relic(id).stat_mult)
	for id: StringName in consumables:
		adds.append(cat.consumable(id).stat_add)
	for x: RelicDef in extras:
		adds.append(x.stat_add)
		mults.append(x.stat_mult)
	for d: Dictionary in adds:
		for k: StringName in d:
			_apply(s, k, d[k], false)
	for d: Dictionary in mults:
		for k: StringName in d:
			_apply(s, k, d[k], true)
	var ratio: float = s.loadout_weight / s.weight_capacity if s.weight_capacity > 0.0 else 0.0
	s.weight_class = weight_class(ratio, base)
	if s.weight_class != WeightClass.MEDIUM:
		var light: bool = s.weight_class == WeightClass.LIGHT
		var accel: float = base.light_accel_mult if light else base.heavy_accel_mult
		s.accel_time *= accel
		s.sprint_accel_time *= accel
		s.leg_turn_rate_deg *= base.light_turn_mult if light else base.heavy_turn_mult
		s.boost_charges = maxi(s.boost_charges + (base.class_boost_charges if light else -base.class_boost_charges), 1)
		s.stagger_mult = base.light_stagger_mult if light else base.heavy_stagger_mult
		if not light:
			s.torso_response *= base.heavy_torso_mult
	var strain: float = overweight_strain(ratio, base.overweight_penalty)
	if strain > 0.0:
		var keep: float = 1.0 - strain
		s.cruise_speed *= keep
		s.sprint_speed *= keep
		s.jet_climb_speed *= keep
		s.leg_turn_rate_deg *= keep
		s.accel_time /= keep
		s.sprint_accel_time /= keep
		s.boost_recharge /= keep
	s.power_supply = minf(s.reactor_output / s.power_draw, 1.0) if s.power_draw > 0.0 else 1.0
	var sbank: SensorTierBank = SensorTierBank.get_bank()
	s.sensor_tier = sbank.tier_for_head(loadout.get_module(&"head")) if sbank else SensorTierDef.Tier.BASIC
	return s


## Adds to or multiplies a MechStats field; `hp_<component>` (or `hp_all`)
## scales component HP.
static func _apply(s: MechStats, key: StringName, v: float, mult: bool) -> void:
	var k: String = key
	if k.begins_with("hp_"):
		var comps: Array[MechComponentStats] = []
		for c: MechComponentStats in s.components:
			var cc: MechComponentStats = c
			if k == "hp_all" or k == "hp_" + String(c.id):
				cc = c.duplicate() as MechComponentStats
				cc.max_hp = cc.max_hp * v if mult else cc.max_hp + v
			comps.append(cc)
		s.components = comps
		return
	assert(key in s, "unknown MechStats field %s" % key)
	var cur: float = float(s.get(key))
	var nv: float = cur * v if mult else cur + v
	s.set(key, _typed(nv, s.get(key)))


## `v` rounded when the field it goes into (`cur`) is an int.
static func _typed(v: float, cur: Variant) -> Variant:
	if typeof(cur) == TYPE_INT:
		return roundi(v)
	return v


static func weight_class(ratio: float, base: MechStats) -> int:
	if ratio < base.light_below:
		return WeightClass.LIGHT
	return WeightClass.HEAVY if ratio > base.heavy_above else WeightClass.MEDIUM


## Share of speed lost at `ratio` of capacity: none up to 1.0, then growing
## faster the further over (each 10% over costs more than the last).
static func overweight_strain(ratio: float, penalty: float) -> float:
	var over: float = maxf(ratio - 1.0, 0.0)
	return minf(penalty * over * (1.0 + over * 10.0), MAX_STRAIN)


## A weapon module's effective WeaponStats: rarity quality on damage, its
## affixes, and (arm weapons firing bullets or shells) the ammo type. Null
## for a module without a weapon.
static func weapon(m: ModuleInstance, ammo: int = Loadout.Ammo.STANDARD) -> WeaponStats:
	var d: ModuleDef = m.def() if m else null
	if d == null or d.weapon == null:
		return null
	var w: WeaponStats = d.weapon.duplicate() as WeaponStats
	w.damage *= m.quality()
	for a: AffixDef in m.affixes():
		for k: StringName in a.weapon_mult:
			assert(k in w, "unknown WeaponStats field %s" % k)
			var nv: float = float(w.get(k)) * a.weapon_mult[k]
			w.set(k, _typed(nv, w.get(k)))
		if a.sets_type:
			w.damage_type = a.damage_type
		w.pierce += a.pierce
		w.blast_radius += a.blast_add
	var ballistic: bool = w.projectile_kind == ProjectileManager.Kind.BULLET or w.projectile_kind == ProjectileManager.Kind.SHELL
	if d.slot == ModuleDef.Slot.ARM and ballistic:
		match ammo:
			Loadout.Ammo.ARMOR_PIERCING:
				w.pierce += AP_PIERCE
			Loadout.Ammo.HIGH_EXPLOSIVE:
				w.damage_type = DamageInfo.Type.EXPLOSIVE
				w.projectile_kind = ProjectileManager.Kind.SHELL
				w.blast_radius += HE_BLAST
				w.damage *= HE_DAMAGE
			Loadout.Ammo.INCENDIARY:
				w.damage_type = DamageInfo.Type.FIRE
				w.damage *= INCENDIARY_DAMAGE
	return w


## The arm weapon in `slot` (left_arm / right_arm), or an empty arm.
static func arm(l: Loadout, slot: StringName) -> WeaponStats:
	var w: WeaponStats = weapon(l.get_module(slot), l.ammo)
	return w if w else empty_arm()


## The shoulder racks as one: the first rack's missiles with the second's
## ammo and salvo added; an empty rack (no missiles) when there is none.
static func shoulders(l: Loadout) -> WeaponStats:
	var racks: Array[WeaponStats] = []
	for slot: StringName in [&"shoulder_l", &"shoulder_r"]:
		var w: WeaponStats = weapon(l.get_module(slot), l.ammo)
		if w and w.ammo_max > 0:
			racks.append(w)
	if racks.is_empty():
		var e := WeaponStats.new()
		e.id = &"none"
		e.ammo_regen_time = 1.0
		e.lock_time = 1.0
		e.lock_cone_deg = 14.0
		e.salvo_grow_time = 1.0
		e.projectile_speed = 1.0
		return e
	var r: WeaponStats = racks[0]
	for x: WeaponStats in racks.slice(1):
		r.ammo_max += x.ammo_max
		r.salvo_min += x.salvo_min
		r.salvo_max += x.salvo_max
	return r


static func empty_arm() -> WeaponStats:
	var e := WeaponStats.new()
	e.id = &"none"
	return e
