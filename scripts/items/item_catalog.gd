class_name ItemCatalog
extends Resource
## Every module, affix, set, relic, consumable and support (data/items/item_catalog.tres), and
## the rarity rules: affix count by rarity and the quality roll.

enum Rarity { COMMON, UNCOMMON, RARE, EPIC, LEGENDARY }
const PATH: String = "res://data/items/item_catalog.tres"
const RARITY_NAMES: PackedStringArray = ["Common", "Uncommon", "Rare", "Epic", "Legendary"]
const RARITY_COLORS: Array[Color] = [Color(0.8, 0.8, 0.8), Color(0.35, 0.85, 0.35), Color(0.3, 0.55, 1.0),
	Color(0.7, 0.35, 0.95), Color(1.0, 0.62, 0.1)]

@export var modules: Array[ModuleDef]
@export var affixes: Array[AffixDef]
@export var sets: Array[SetDef]
@export var relics: Array[RelicDef]
@export var consumables: Array[ConsumableDef]
@export var supports: Array[SupportDef]
## A new run's supports, and the deck outside a run (Quick fight).
@export var starter_deck: Array[StringName]
## Affix slots by rarity (Common .. Legendary; a legendary's own effect is
## its module).
@export var affix_count: PackedInt32Array
## Weapon damage per rarity step above Common, and the seeded jitter on it.
@export var quality_per_rarity: float
@export var quality_jitter: float

static var _cat: ItemCatalog = null


static func get_catalog() -> ItemCatalog:
	if _cat == null:
		_cat = load(PATH) as ItemCatalog
	return _cat


func module(id: StringName) -> ModuleDef:
	for m: ModuleDef in modules:
		if m.id == id:
			return m
	return null


func affix(id: StringName) -> AffixDef:
	for a: AffixDef in affixes:
		if a.id == id:
			return a
	return null


func set_def(id: StringName) -> SetDef:
	for s: SetDef in sets:
		if s.id == id:
			return s
	return null


func consumable(id: StringName) -> ConsumableDef:
	for c: ConsumableDef in consumables:
		if c.id == id:
			return c
	return null


func support(id: StringName) -> SupportDef:
	for d: SupportDef in supports:
		if d.id == id:
			return d
	return null


func relic(id: StringName) -> RelicDef:
	for r: RelicDef in relics:
		if r.id == id:
			return r
	return null
