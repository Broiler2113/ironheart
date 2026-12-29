class_name RepairBay
extends RefCounted
## The Repair Bay (spec v2 5.6), apart from the shop: restores the damage a
## run carries (RunState.mech, MechIntegrity.to_dict; {} is undamaged) for
## credits per HP, the price growing with depth; a full repair costs
## full_repair_discount of the parts. A repaired component gets its armor
## plate back and loses its damage marks. `stats` is the resolved MechStats
## (modules change max HP).

const STRUCTURE: StringName = &"structure"
const GLASS: StringName = &"glass"  ## cracks, etching, scratches and the wipers (GlassState.to_dict)
const GLASS_HP: float = 300.0  ## what all of that is worth


## The repairable parts: every component, then the structure and the windshield.
static func parts(stats: MechStats) -> Array[StringName]:
	var out: Array[StringName] = []
	for c: MechComponentStats in stats.components:
		out.append(c.id)
	out.append(STRUCTURE)
	out.append(GLASS)
	return out


static func max_hp(stats: MechStats, part: StringName) -> float:
	if part == STRUCTURE:
		return stats.structure_max
	if part == GLASS:
		return GLASS_HP
	for c: MechComponentStats in stats.components:
		if c.id == part:
			return c.max_hp
	return 0.0


static func hp(stats: MechStats, mech: Dictionary, part: StringName) -> float:
	if part == STRUCTURE:
		return minf(float(mech.get("structure", stats.structure_max)), stats.structure_max)
	if part == GLASS:
		return GLASS_HP * (1.0 - GlassState.wear(mech.get("glass", {})))
	var d: Dictionary = mech.get("hp", {})
	var k: Variant = _key(d, part)
	return minf(float(d[k]), max_hp(stats, part)) if d.has(k) else max_hp(stats, part)


static func missing(stats: MechStats, mech: Dictionary, part: StringName) -> float:
	return maxf(max_hp(stats, part) - hp(stats, mech, part), 0.0)


static func cost(stats: MechStats, mech: Dictionary, part: StringName, depth: int) -> int:
	var c := EconomyConfig.get_config()
	return ceili(missing(stats, mech, part) * c.repair_hp_price * (1.0 + c.repair_depth * depth) * RunState.effect(&"repair_mult"))


static func full_cost(stats: MechStats, mech: Dictionary, depth: int) -> int:
	var sum: int = 0
	for part: StringName in parts(stats):
		sum += cost(stats, mech, part, depth)
	return roundi(sum * EconomyConfig.get_config().full_repair_discount)


## Restores `part` to full (a component also gets its armor back and loses
## its marks).
static func repair(stats: MechStats, mech: Dictionary, part: StringName) -> void:
	if mech.is_empty():
		return
	if part == STRUCTURE:
		mech["structure"] = stats.structure_max
		return
	if part == GLASS:
		mech.erase("glass")
		return
	for field: String in ["hp", "armor", "marks"]:
		if not mech.has(field):
			mech[field] = {}
	var hp_d: Dictionary = mech["hp"]
	hp_d[_key(hp_d, part)] = max_hp(stats, part)
	var armor: Dictionary = mech["armor"]
	armor[_key(armor, part)] = 1.0
	var marks: Dictionary = mech["marks"]
	marks.erase(_key(marks, part))


static func repair_all(stats: MechStats, mech: Dictionary) -> void:
	for part: StringName in parts(stats):
		repair(stats, mech, part)


## Second Wind: every part regains `share` of its max HP.
static func heal(stats: MechStats, mech: Dictionary, share: float) -> void:
	if mech.is_empty():
		return
	var hp_d: Dictionary = mech.get("hp", {})
	for c: MechComponentStats in stats.components:
		var k: Variant = _key(hp_d, c.id)
		if hp_d.has(k):
			hp_d[k] = minf(float(hp_d[k]) + share * c.max_hp, c.max_hp)
	mech["structure"] = minf(hp(stats, mech, STRUCTURE) + share * stats.structure_max, stats.structure_max)


## The dictionary's own key for `part`: StringName before a JSON round trip,
## String after.
static func _key(d: Dictionary, part: StringName) -> Variant:
	for k: Variant in d:
		if str(k) == String(part):
			return k
	return String(part)
