extends SceneTree
## Content slot coverage report (asset spec 7.2, v2.1 6, v2.4 7.1): slots per
## category by status (real = sourced/derived, generated, placeholder),
## manifest entries and files by provenance, compromise count, and the
## highest-priority slots still not real.
## Run: godot --headless --path . --script res://tools/asset_coverage.gd

const REGISTRY_PATH: String = "res://data/content_slots.json"
const MANIFEST_PATH: String = "res://assets/ASSET_MANIFEST.json"
const STATUSES: Array[String] = ["real", "generated", "placeholder"]


func _initialize() -> void:
	var reg: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY_PATH))
	var man: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if not (reg is Dictionary) or not (man is Dictionary):
		printerr("asset_coverage: cannot read ", REGISTRY_PATH, " or ", MANIFEST_PATH)
		quit(1)
		return
	var cats: Dictionary = {}
	var todo: Array[Dictionary] = []
	var totals: Dictionary = {"total": 0, "real": 0, "generated": 0, "placeholder": 0}
	for item: Variant in (reg as Dictionary).get("slots", []) as Array:
		var s: Dictionary = item as Dictionary
		var cat: String = str(s.get("category", "other"))
		if not cats.has(cat):
			cats[cat] = {"total": 0, "real": 0, "generated": 0, "placeholder": 0}
		var status: String = str(s.get("status", "placeholder"))
		for row: Dictionary in [cats[cat] as Dictionary, totals]:
			row["total"] = int(row["total"]) + 1
			row[status] = int(row[status]) + 1
		if status != "real":
			todo.append(s)

	print("=== IRONHEART Asset Coverage Report ===")
	print("%-18s | %6s | %6s | %9s | %11s | %6s" % ["Category", "Total", "Real", "Generated", "Placeholder", "Real %"])
	var keys: Array = cats.keys()
	keys.sort()
	keys.append("TOTAL")
	cats["TOTAL"] = totals
	for k: Variant in keys:
		var r: Dictionary = cats[k] as Dictionary
		print("%-18s | %6d | %6d | %9d | %11d | %5.1f%%" % [str(k), int(r["total"]), int(r["real"]),
			int(r["generated"]), int(r["placeholder"]), 100.0 * float(r["real"]) / float(maxi(int(r["total"]), 1))])

	var prov: Dictionary = {}
	var compromises: int = 0
	for item: Variant in (man as Dictionary).get("entries", []) as Array:
		var e: Dictionary = item as Dictionary
		var p: String = str(e.get("provenance", "?"))
		var row: Vector2i = prov.get(p, Vector2i.ZERO) as Vector2i
		prov[p] = row + Vector2i(1, (e.get("local_paths", []) as Array).size())
		if str(e.get("compromise", "")) != "":
			compromises += 1
	print("\nManifest by provenance (entries / files):")
	for p: Variant in prov.keys():
		print("  %-12s %4d / %d" % [str(p), (prov[p] as Vector2i).x, (prov[p] as Vector2i).y])
	print("Compromises logged: %d" % compromises)

	todo.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("priority", 99)) != int(b.get("priority", 99)):
			return int(a.get("priority", 99)) < int(b.get("priority", 99))
		return str(a.get("slot_id", "")) < str(b.get("slot_id", "")))
	print("\nTop priority slots not yet real (%d):" % todo.size())
	for i: int in mini(todo.size(), 25):
		var s: Dictionary = todo[i]
		print("  [P%d] %-38s %-10s (%s)" % [int(s.get("priority", 9)), str(s.get("slot_id", "")), str(s.get("status", "")), str(s.get("category", ""))])
	quit(0)
