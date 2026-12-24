extends Node
## Central content slot registry (Asset Spec 7.1 + Spec v2.1 Section 6).
## Maps every dotted slot id (e.g. "material.master.concrete", "sfx.rotary_fire",
## "cockpit.wide_visor.interior") to a real asset path or v2 placeholder fallback.
## Falls back cleanly to `fallback_path` with a warning if a real asset is missing.

const REGISTRY_PATH: String = "res://data/content_slots.json"
const MANIFEST_PATH: String = "res://assets/ASSET_MANIFEST.json"

## Release builds (spec v2.4 7.2 rule 6): a placeholder or missing slot is an
## error and resolves to nothing, never to its v2 fallback.
var strict: bool = not OS.is_debug_build()
var _slots: Dictionary = {}  ## slot_id (String) -> Dictionary
var _cache: Dictionary = {}  ## slot_id -> Resource
var _pieces: Dictionary = {}  ## slot_id -> Node3D template (outside the tree; freed on exit)
var _missing_warnings: PackedStringArray = PackedStringArray()


func _ready() -> void:
	reload()


func reload() -> void:
	_slots.clear()
	_cache.clear()
	_missing_warnings = PackedStringArray()
	if not FileAccess.file_exists(REGISTRY_PATH):
		push_warning("ContentRegistry: missing registry %s" % REGISTRY_PATH)
		return
	var txt: String = FileAccess.get_file_as_string(REGISTRY_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		push_warning("ContentRegistry: malformed JSON in %s" % REGISTRY_PATH)
		return
	var list: Array = (parsed as Dictionary).get("slots", []) as Array
	for item: Variant in list:
		if item is Dictionary:
			var d: Dictionary = item as Dictionary
			var sid: String = str(d.get("slot_id", ""))
			if sid != "":
				_slots[sid] = d


func has_slot(slot_id: String) -> bool:
	return _slots.has(slot_id)


func get_slot(slot_id: String) -> Dictionary:
	return (_slots.get(slot_id, {}) as Dictionary)


func all_slots() -> Dictionary:
	return _slots


func is_real(slot_id: String) -> bool:
	var s: Dictionary = get_slot(slot_id)
	return not s.is_empty() and str(s.get("status", "placeholder")) == "real"


## True when the slot is bound to an asset file: "real" (sourced or derived)
## or "generated" (script-made, spec v2.4: not shippable without approval).
func has_asset(slot_id: String) -> bool:
	var s: Dictionary = get_slot(slot_id)
	return not s.is_empty() and str(s.get("status", "placeholder")) != "placeholder"


## True when a release build must refuse slot `s`: a placeholder, or a file
## that is not there.
static func refuses(s: Dictionary) -> bool:
	return not s.is_empty() and (str(s.get("status", "placeholder")) == "placeholder"
			or not ResourceLoader.exists(str(s.get("path", ""))))


## Resolves the active resource path for `slot_id`. If marked real but missing on
## disk, logs a warning and returns `fallback_path`.
func resolve_path(slot_id: String) -> String:
	var s: Dictionary = get_slot(slot_id)
	if strict and refuses(s):
		push_error("ContentRegistry: '%s' has no real asset; release builds never fall back to a placeholder" % slot_id)
		return ""
	if s.is_empty():
		var msg: String = "ContentRegistry: unknown slot '%s'" % slot_id
		if not _missing_warnings.has(msg):
			_missing_warnings.append(msg)
			push_warning(msg)
		return ""
	var p: String = str(s.get("path", ""))
	var fb: String = str(s.get("fallback_path", ""))
	if str(s.get("status", "placeholder")) != "placeholder":
		if p != "" and ResourceLoader.exists(p):
			return p
		var msg: String = "ContentRegistry: real asset missing for '%s' (%s), falling back to %s" % [slot_id, p, fb]
		if not _missing_warnings.has(msg):
			_missing_warnings.append(msg)
			push_warning(msg)
	return fb if fb != "" else p


## The node of the slot's scene that is its asset (a kit GLB holding many
## slots' pieces), "" for the whole scene.
func slot_node(slot_id: String) -> String:
	return str(get_slot(slot_id).get("node", ""))


## An instance of the slot's piece: its kit scene's `slot_node` (freed of
## the rest, its children's "<node>__" name prefix dropped) or the whole
## scene; null if the slot is unknown or has no asset. The first call per
## slot keeps the piece as a template; every call returns a duplicate (its
## meshes and materials shared).
func instantiate_piece(slot_id: String) -> Node3D:
	if not _pieces.has(slot_id):
		_pieces[slot_id] = _extract_piece(slot_id)
	var t: Node3D = _pieces[slot_id] as Node3D
	return t.duplicate() as Node3D if t != null else null


func _extract_piece(slot_id: String) -> Node3D:
	var path: String = resolve_path(slot_id) if has_slot(slot_id) else ""
	if path == "":
		return null
	var kit := (load(path) as PackedScene).instantiate() as Node3D
	var node: String = slot_node(slot_id)
	if node == "":
		return kit
	var piece := kit.get_node(node) as Node3D
	kit.remove_child(piece)
	kit.free()
	for c: Node in piece.find_children("*__*", "", true, false):
		c.name = c.name.get_slice("__", 1)
	return piece


func _exit_tree() -> void:
	for t: Variant in _pieces.values():
		if t != null:
			(t as Node).free()
	_pieces.clear()


## Loads and caches the Resource bound to `slot_id` (real or placeholder fallback).
func fetch(slot_id: String) -> Resource:
	if _cache.has(slot_id):
		return _cache[slot_id] as Resource
	var p: String = resolve_path(slot_id)
	if p == "" or not ResourceLoader.exists(p):
		return null
	var res: Resource = ResourceLoader.load(p)
	if res != null:
		_cache[slot_id] = res
	return res


func missing_warnings() -> PackedStringArray:
	return _missing_warnings


## Per-category coverage counts: {category: {total, real, generated,
## placeholder, bound}}; bound = real + generated (an asset file is used).
func coverage_summary() -> Dictionary:
	var summary: Dictionary = {}
	for sid: Variant in _slots.keys():
		var s: Dictionary = _slots[sid] as Dictionary
		var cat: String = str(s.get("category", "uncategorized"))
		if not summary.has(cat):
			summary[cat] = {"total": 0, "real": 0, "generated": 0, "placeholder": 0, "bound": 0}
		var row: Dictionary = summary[cat] as Dictionary
		row["total"] = int(row["total"]) + 1
		var status: String = str(s.get("status", "placeholder"))
		row[status] = int(row[status]) + 1
		if status != "placeholder":
			row["bound"] = int(row["bound"]) + 1
	return summary


## Placeholder slots ordered by priority ascending, then slot_id.
func placeholder_slots_by_priority() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sid: Variant in _slots.keys():
		var s: Dictionary = _slots[sid] as Dictionary
		if str(s.get("status", "placeholder")) == "placeholder":
			out.append(s)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = int(a.get("priority", 99))
		var pb: int = int(b.get("priority", 99))
		if pa != pb:
			return pa < pb
		return str(a.get("slot_id", "")) < str(b.get("slot_id", "")))
	return out
