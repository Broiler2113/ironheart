class_name ModuleInstance
extends RefCounted
## One owned module (spec v2 9.1): its def, rarity, affixes and the seed of
## its numeric rolls, so a save holds only these four.

var def_id: StringName = &""
var rarity: int = ItemCatalog.Rarity.COMMON
var affix_ids: Array[StringName] = []
var roll_seed: int = 0


static func make(p_def: StringName, p_rarity: int = ItemCatalog.Rarity.COMMON, p_affixes: Array[StringName] = [], p_seed: int = 0) -> ModuleInstance:
	var m := ModuleInstance.new()
	m.def_id = p_def
	m.rarity = p_rarity
	m.affix_ids = p_affixes.duplicate()
	m.roll_seed = p_seed
	return m


## A module of `d` at `p_rarity` with affixes drawn from `p_seed`: as many
## as the rarity allows, each fitting the slot and not exclusive with one
## already taken (weighted by rarity_weight).
static func roll(d: ModuleDef, p_rarity: int, p_seed: int) -> ModuleInstance:
	var cat := ItemCatalog.get_catalog()
	var r := RandomNumberGenerator.new()
	r.seed = p_seed
	var picked: Array[StringName] = []
	for n: int in cat.affix_count[p_rarity]:
		var pool: Array[AffixDef] = []
		var total: float = 0.0
		for a: AffixDef in cat.affixes:
			if a.slots.has(d.slot) and not a.cursed and not picked.has(a.id) and not _clashes(a, picked):
				pool.append(a)
				total += a.rarity_weight
		if pool.is_empty():
			break
		var x: float = r.randf() * total
		for a: AffixDef in pool:
			x -= a.rarity_weight
			if x < 0.0:
				picked.append(a.id)
				break
	return make(d.id, p_rarity, picked, p_seed)


static func _clashes(a: AffixDef, picked: Array[StringName]) -> bool:
	for id: StringName in picked:
		if a.exclusive_with.has(id) or ItemCatalog.get_catalog().affix(id).exclusive_with.has(a.id):
			return true
	return false


func def() -> ModuleDef:
	return ItemCatalog.get_catalog().module(def_id)


func affixes() -> Array[AffixDef]:
	var out: Array[AffixDef] = []
	for id: StringName in affix_ids:
		out.append(ItemCatalog.get_catalog().affix(id))
	return out


## Weapon damage multiplier from rarity, with a seeded jitter.
func quality() -> float:
	var cat := ItemCatalog.get_catalog()
	var r := RandomNumberGenerator.new()
	r.seed = roll_seed
	return 1.0 + cat.quality_per_rarity * float(rarity) + cat.quality_jitter * (r.randf() * 2.0 - 1.0) * float(rarity > 0)


func label() -> String:
	var parts: PackedStringArray = []
	for a: AffixDef in affixes():
		parts.append(a.display_name)
	parts.append(def().display_name)
	return " ".join(parts)


func to_dict() -> Dictionary:
	return {"def": String(def_id), "rarity": rarity, "affixes": Array(affix_ids).map(func(a: StringName) -> String: return String(a)),
		"seed": str(roll_seed)}


static func from_dict(d: Dictionary) -> ModuleInstance:
	var ids: Array[StringName] = []
	for a: Variant in d["affixes"] as Array:
		ids.append(StringName(str(a)))
	return make(StringName(str(d["def"])), int(d["rarity"]), ids, str(d["seed"]).to_int())
