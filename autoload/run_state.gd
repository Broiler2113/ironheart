extends Node
## The current roguelike run (spec v2 section 5): depth and money, plus the
## random streams in RunRng. SaveManager writes it after each mission, shop
## and node choice. The mech's damage (MechIntegrity.to_dict) carries from
## a won mission to the next (spec v2 M5). The economy and node map come
## with M15 and M18; until then a fight is a run of one mission.

var active: bool = false
var depth: int = 0
var money: int = 0
## MechIntegrity.to_dict() after the last won mission; {} = undamaged.
var mech: Dictionary = {}
## Installed modules (spec v2 9.2), the modules owned but not installed,
## and the relics picked up.
var loadout: Loadout = Loadout.new()
var inventory: Array[ModuleInstance] = []
var relics: Array[StringName] = []


func new_run(p_seed: int) -> void:
	RunRng.start(p_seed)
	active = true
	depth = 0
	money = 0
	mech = {}
	loadout = Loadout.starter()
	relics = []
	# ponytail: one of every module until the shop (M15) sells them.
	inventory = []
	var r: RandomNumberGenerator = RunRng.stream(&"loot")
	for d: ModuleDef in ItemCatalog.get_catalog().modules:
		var rarity: int = r.randi_range(d.rarity_min, d.rarity_max)
		inventory.append(ModuleInstance.roll(d, rarity, r.randi()))


## Installs an owned module in `slot` (null empties the slot); whatever
## comes out goes back to the inventory.
func install(slot: StringName, m: ModuleInstance) -> void:
	if m:
		inventory.erase(m)
	inventory.append_array(loadout.equip(slot, m))


func to_dict() -> Dictionary:
	return {"rng": RunRng.save_state(), "depth": depth, "money": money, "mech": mech, "loadout": loadout.to_dict(),
		"inventory": inventory.map(func(m: ModuleInstance) -> Dictionary: return m.to_dict()),
		"relics": relics.map(func(r: StringName) -> String: return String(r))}


func from_dict(d: Dictionary) -> void:
	RunRng.load_state(d["rng"])
	depth = int(d["depth"])
	money = int(d["money"])
	mech = d["mech"] as Dictionary
	loadout = Loadout.from_dict(d["loadout"] as Dictionary)
	inventory = []
	for m: Variant in d["inventory"] as Array:
		inventory.append(ModuleInstance.from_dict(m as Dictionary))
	relics = []
	for r: Variant in d["relics"] as Array:
		relics.append(StringName(str(r)))
	active = true
