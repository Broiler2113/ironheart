extends SceneTree
## Prints the content slot coverage report table per category and lists
## highest-priority placeholder slots (Asset Spec 7.2 + v2.1 Section 6).
## Run: godot --headless --path . --script res://tools/asset_coverage.gd

const REGISTRY_PATH: String = "res://data/content_slots.json"


func _initialize() -> void:
	if not FileAccess.file_exists(REGISTRY_PATH):
		printerr("asset_coverage: missing ", REGISTRY_PATH)
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY_PATH))
	if not (parsed is Dictionary):
		printerr("asset_coverage: malformed JSON in ", REGISTRY_PATH)
		quit(1)
		return
	var slots: Array = (parsed as Dictionary).get("slots", []) as Array
	var cats: Dictionary = {}
	var placeholders: Array[Dictionary] = []
	var total: int = 0
	var real_total: int = 0

	for item: Variant in slots:
		if not (item is Dictionary):
			continue
		var s: Dictionary = item as Dictionary
		var cat: String = str(s.get("category", "other"))
		if not cats.has(cat):
			cats[cat] = {"total": 0, "real": 0, "placeholder": 0}
		var row: Dictionary = cats[cat] as Dictionary
		row["total"] = int(row["total"]) + 1
		total += 1
		if str(s.get("status", "placeholder")) == "real":
			row["real"] = int(row["real"]) + 1
			real_total += 1
		else:
			row["placeholder"] = int(row["placeholder"]) + 1
			placeholders.append(s)

	var keys: Array = cats.keys()
	keys.sort()
	print("=== IRONHEART Asset Coverage Report ===")
	print("%-18s | %6s | %6s | %11s | %6s" % ["Category", "Total", "Real", "Placeholder", "Real %"])
	print("-------------------+--------+--------+-------------+-------")
	for k: Variant in keys:
		var r: Dictionary = cats[k] as Dictionary
		var t: int = int(r["total"])
		var rl: int = int(r["real"])
		var pl: int = int(r["placeholder"])
		var pct: float = (float(rl) / float(maxi(t, 1))) * 100.0
		print("%-18s | %6d | %6d | %11d | %5.1f%%" % [str(k), t, rl, pl, pct])
	print("-------------------+--------+--------+-------------+-------")
	var tot_pct: float = (float(real_total) / float(maxi(total, 1))) * 100.0
	print("%-18s | %6d | %6d | %11d | %5.1f%%" % ["TOTAL", total, real_total, total - real_total, tot_pct])

	placeholders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = int(a.get("priority", 99))
		var pb: int = int(b.get("priority", 99))
		if pa != pb:
			return pa < pb
		return str(a.get("slot_id", "")) < str(b.get("slot_id", "")))
	print("\nTop priority placeholder slots (%d total placeholders):" % placeholders.size())
	for i: int in mini(placeholders.size(), 25):
		var s: Dictionary = placeholders[i]
		print("  [P%d] %-38s (%s)" % [int(s.get("priority", 9)), str(s.get("slot_id", "")), str(s.get("category", ""))])
	quit(0)
