class_name Loadout
extends RefCounted
## The installed modules by slot (spec v2 9.2) and the ammo type for the
## mission (7.7). A two-handed weapon sits in right_arm and keeps left_arm
## empty. RunState saves it; StatResolver turns it into MechStats.

enum Ammo { STANDARD, ARMOR_PIERCING, HIGH_EXPLOSIVE, INCENDIARY }
const AMMO_NAMES: PackedStringArray = ["Standard", "Armor-piercing", "High-explosive", "Incendiary"]
const SLOTS: Dictionary = {
	&"head": ModuleDef.Slot.HEAD, &"torso": ModuleDef.Slot.TORSO, &"left_arm": ModuleDef.Slot.ARM,
	&"right_arm": ModuleDef.Slot.ARM, &"shoulder_l": ModuleDef.Slot.SHOULDER, &"shoulder_r": ModuleDef.Slot.SHOULDER,
	&"back": ModuleDef.Slot.BACK, &"legs": ModuleDef.Slot.LEGS, &"utility": ModuleDef.Slot.UTILITY}
const STARTER_PATH: String = "res://data/mech/loadout_default.tres"

var slots: Dictionary[StringName, ModuleInstance] = {}
var ammo: int = Ammo.STANDARD


## The starting loadout (data/mech/loadout_default.tres), Common, no affixes.
static func starter() -> Loadout:
	var l := Loadout.new()
	var s: MechLoadout = load(STARTER_PATH) as MechLoadout
	for slot: StringName in s.slots:
		l.slots[slot] = ModuleInstance.make(s.slots[slot])
	return l


func get_module(slot: StringName) -> ModuleInstance:
	return slots.get(slot, null) as ModuleInstance


func modules() -> Array[ModuleInstance]:
	var out: Array[ModuleInstance] = []
	for slot: StringName in SLOTS:
		if slots.has(slot):
			out.append(slots[slot])
	return out


func fits(slot: StringName, m: ModuleInstance) -> bool:
	var d: ModuleDef = m.def()
	return d != null and SLOTS.get(slot, -1) == d.slot and (not d.two_handed or slot == &"right_arm")


## Puts `m` in `slot` (or empties it with null) and returns what came out:
## the module there, and a two-handed one in the way of either arm.
func equip(slot: StringName, m: ModuleInstance) -> Array[ModuleInstance]:
	assert(m == null or fits(slot, m), "%s does not fit %s" % [m.def_id if m else &"", slot])
	var out: Array[ModuleInstance] = []
	var targets: Array[StringName] = [slot]
	if m and m.def().two_handed:
		targets.append(&"left_arm")
	elif slot == &"left_arm" and two_handed():
		targets.append(&"right_arm")
	for t: StringName in targets:
		if slots.has(t):
			out.append(slots[t])
			slots.erase(t)
	if m:
		slots[slot] = m
	return out


func two_handed() -> bool:
	var r: ModuleInstance = get_module(&"right_arm")
	return r != null and r.def().two_handed


func to_dict() -> Dictionary:
	var d: Dictionary = {}
	for slot: StringName in slots:
		d[String(slot)] = slots[slot].to_dict()
	return {"slots": d, "ammo": ammo}


static func from_dict(d: Dictionary) -> Loadout:
	var l := Loadout.new()
	var s: Dictionary = d["slots"]
	for k: String in s:
		l.slots[StringName(k)] = ModuleInstance.from_dict(s[k] as Dictionary)
	l.ammo = int(d["ammo"])
	return l
