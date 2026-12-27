extends Node
## Run and meta saves (spec v2 section 5.8): versioned JSON, one active run
## at `run_path`, the meta save at `meta_path`. migrate() brings a save
## written by an older version up to VERSION before it is read.

const VERSION: int = 11

var run_path: String = "user://runs/current.json"
var meta_path: String = "user://meta.json"


func save_run() -> Error:
	return _write(run_path, RunState.to_dict())


## False when there is no run to continue (or the file is unreadable).
func load_run() -> bool:
	var d: Dictionary = _read(run_path)
	if d.is_empty():
		return false
	RunState.from_dict(d)
	return true


func has_run() -> bool:
	return FileAccess.file_exists(run_path)


func clear_run() -> void:
	if has_run():
		DirAccess.remove_absolute(run_path)


func save_meta() -> Error:
	return _write(meta_path, MetaState.to_dict())


func load_meta() -> bool:
	var d: Dictionary = _read(meta_path)
	if d.is_empty():
		return false
	MetaState.from_dict(d)
	return true


## Upgrades an older save one version at a time. 2: the run carries the
## mech's damage. 3: loadout, inventory and relics. 4: missions,
## consumables and the shop. 5: supports. 6: Scout Intel. 7: the node map
## (the path taken; an older run starts the map from its first row). 8: the
## run's chassis, perks, Heat and paint; the meta save's Heat won and
## run counts. 9: installed cockpit and owned cockpits (spec v2.1 2.1).
## 10: persistent RivalState in run saves (spec v2.1 3.6, 5).
func migrate(save: Dictionary) -> Dictionary:
	var v: int = int(save.get("version", 1))
	if v < 2:
		(save["data"] as Dictionary)["mech"] = {}
		v = 2
	if v < 3:
		var d: Dictionary = save["data"]
		d["loadout"] = Loadout.starter().to_dict()
		d["inventory"] = []
		d["relics"] = []
		v = 3
	if v < 4:
		var d: Dictionary = save["data"]
		d["missions"] = int(d["depth"])
		d["consumables"] = []
		d["shop"] = Shop.new().to_dict()
		v = 4
	if v < 5:
		var d: Dictionary = save["data"]
		d["supports"] = Array(ItemCatalog.get_catalog().starter_deck).map(func(x: StringName) -> String: return String(x))
		d["used_once"] = []
		v = 5
	if v < 6:
		(save["data"] as Dictionary)["scouted"] = false
		v = 6
	if v < 7:
		var d: Dictionary = save["data"]
		d["path"] = []
		d["pending"] = false
		d["market"] = {}
		d["complete"] = false
		v = 7
	if v < 8:
		var d: Dictionary = save["data"]
		if d.has("pilot_xp"):
			d.merge({"heat_won": -1, "runs": 0, "wins": 0})
		else:
			d.merge({"chassis": String(RunState.DEFAULT_CHASSIS), "perks": [], "heat": 0, "paint": String(RunState.DEFAULT_PAINT)})
		v = 8
	if v < 9:
		var d: Dictionary = save["data"]
		if not d.has("pilot_xp"):
			d.merge({"cockpit_id": String(CockpitBank.DEFAULT_ID), "owned_cockpits": [String(CockpitBank.DEFAULT_ID)]})
		v = 9
	if v < 10:
		var d: Dictionary = save["data"]
		if not d.has("pilot_xp"):
			d.merge({"rival": {}})
		v = 10
	if v < 11:  # the cockpits whose window was divided are gone (user request)
		var d: Dictionary = save["data"]
		if not d.has("pilot_xp"):
			var gone: Array = ["split_dual_pane", "quad_pane"]
			if d.get("cockpit_id") in gone:
				d["cockpit_id"] = String(CockpitBank.DEFAULT_ID)
			d["owned_cockpits"] = (d.get("owned_cockpits", []) as Array).filter(func(id: Variant) -> bool: return not id in gone)
			for shop: String in ["shop", "market"]:
				var stock: Array = (d.get(shop, {}) as Dictionary).get("stock", []) as Array
				for i: int in stock.size():
					if (stock[i] as Dictionary).get("id") in gone:
						stock[i] = {}
		v = 11
	save["version"] = v
	return save


func _write(path: String, data: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify({"version": VERSION, "data": data}, "\t"))
	return OK


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var save: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not save is Dictionary or not (save as Dictionary).has("data"):
		return {}
	return migrate(save as Dictionary)["data"] as Dictionary
