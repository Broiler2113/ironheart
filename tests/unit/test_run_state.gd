extends GutTest
## RunRng: identical seeds give identical streams, streams are independent,
## and saved states replay the same numbers. SaveManager: a run and the meta
## save round-trip through their versioned JSON files.

var _rng_state: Dictionary
var _run_path: String
var _meta_path: String


func before_each() -> void:
	_rng_state = RunRng.save_state()
	_run_path = SaveManager.run_path
	_meta_path = SaveManager.meta_path
	SaveManager.run_path = "user://test_saves/current.json"
	SaveManager.meta_path = "user://test_saves/meta.json"


func after_each() -> void:
	SaveManager.clear_run()
	DirAccess.remove_absolute(SaveManager.meta_path)
	SaveManager.run_path = _run_path
	SaveManager.meta_path = _meta_path
	RunRng.load_state(_rng_state)
	RunState.active = false
	RunState.mech = {}


func _draw(id: StringName, n: int) -> Array[int]:
	var out: Array[int] = []
	for i: int in n:
		out.append(RunRng.stream(id).randi())
	return out


func test_same_seed_same_numbers() -> void:
	RunRng.start(42)
	var a: Array[int] = _draw(&"monster", 8)
	RunRng.start(42)
	assert_eq(_draw(&"monster", 8), a)
	RunRng.start(43)
	assert_ne(_draw(&"monster", 8), a)


func test_streams_are_independent() -> void:
	RunRng.start(7)
	var a: Array[int] = _draw(&"monster", 8)
	RunRng.start(7)
	_draw(&"fx", 500)
	_draw(&"shop", 3)
	assert_eq(_draw(&"monster", 8), a, "drawing from other streams leaves this one alone")
	RunRng.start(7)
	assert_ne(_draw(&"map", 8), _draw(&"shop", 8), "streams differ from each other")


func test_state_survives_json() -> void:
	RunRng.start(99)
	_draw(&"loot", 3)
	var saved: String = JSON.stringify(RunRng.save_state())
	var a: Array[int] = _draw(&"loot", 8)
	RunRng.start(1)
	RunRng.load_state(JSON.parse_string(saved) as Dictionary)
	assert_eq(_draw(&"loot", 8), a)


func test_run_save_round_trip() -> void:
	RunState.new_run(1234)
	RunState.depth = 3
	RunState.money = 870
	RunState.relics.assign([&"haggler"])
	RunState.inventory.append(ModuleInstance.roll(ItemCatalog.get_catalog().module(&"jump_pack"), 2, 99))
	RunState.install(&"back", RunState.inventory[0])
	RunState.inventory.append(ModuleInstance.make(&"gauss"))
	var loadout: Dictionary = RunState.loadout.to_dict()
	var inventory: Array = RunState.inventory.map(func(m: ModuleInstance) -> Dictionary: return m.to_dict())
	_draw(&"shop", 5)
	assert_eq(SaveManager.save_run(), OK)
	assert_true(SaveManager.has_run())
	var next: Array[int] = _draw(&"shop", 4)
	RunState.new_run(1)
	assert_true(SaveManager.load_run())
	assert_eq([RunState.depth, RunState.money, RunRng.run_seed], [3, 870, 1234])
	assert_eq(RunState.loadout.to_dict(), loadout, "the installed modules come back")
	assert_eq(RunState.inventory.map(func(m: ModuleInstance) -> Dictionary: return m.to_dict()), inventory)
	assert_eq(RunState.relics, [&"haggler"] as Array[StringName])
	assert_eq(_draw(&"shop", 4), next, "a reload cannot reroll")
	var save: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SaveManager.run_path)) as Dictionary
	assert_eq(int(save["version"]), SaveManager.VERSION, "the save is versioned")
	SaveManager.clear_run()
	assert_false(SaveManager.load_run(), "no run once cleared")


## Spec v2 M5: the mech's damage persists between missions through the run
## save (JSON turns keys into strings and numbers into floats).
func test_mech_damage_round_trip() -> void:
	var stats: MechStats = load("res://data/mech/mech_stats.tres") as MechStats
	var m := MechIntegrity.new(stats, 3)
	m.apply(&"left_arm", 1.0e6, DamageInfo.Type.KINETIC)
	m.apply(&"legs", 300.0, DamageInfo.Type.ACID)
	m.start_repair(&"legs")
	RunState.new_run(5)
	RunState.mech = m.to_dict()
	assert_eq(SaveManager.save_run(), OK)
	RunState.new_run(1)
	assert_true(RunState.mech.is_empty())
	assert_true(SaveManager.load_run())
	var n := MechIntegrity.new(stats, 3)
	n.load_dict(RunState.mech)
	assert_true(n.destroyed(&"left_arm"))
	assert_false(n.arm_usable(&"left_arm"))
	for c: StringName in m.ids:
		assert_almost_eq(float(n.hp[c]), float(m.hp[c]), 0.01, "%s HP" % c)
		assert_almost_eq(float(n.armor[c]), float(m.armor[c]), 0.0001, "%s armor" % c)
	assert_almost_eq(n.structure, m.structure, 0.01)
	assert_eq(n.charges, m.charges, "a spent repair charge stays spent")


## The M9 acceptance check: marks and missing plates go through the run
## save (JSON) and come back the same, to the centimetre.
func test_mech_marks_save_and_load() -> void:
	var stats: MechStats = load("res://data/mech/mech_stats.tres") as MechStats
	var a := MechIntegrity.new(stats, 3)
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = 3
	for i: int in 40:
		(a.marks[&"torso"] as DamageMarks).add(Vector3(r.randf_range(-4, 4), r.randf_range(-2, 2), 0.25), r.randf_range(0.3, 1.5), r.randf_range(0.03, 0.3), r.randi_range(0, 3))
	(a.marks[&"left_arm"] as DamageMarks).add(Vector3(0.1, 0.2, -1.0), 0.8, 0.1, DamageMarks.Type.SCORCH)
	a.apply(&"right_arm", 1.0e6, DamageInfo.Type.KINETIC)
	a.armor[&"legs"] = 0.0
	RunState.new_run(5)
	RunState.mech = a.to_dict()
	assert_eq(SaveManager.save_run(), OK)
	RunState.new_run(1)
	assert_true(SaveManager.load_run())
	var b := MechIntegrity.new(stats, 3)
	b.load_dict(RunState.mech)
	for c: StringName in a.ids:
		var ma: DamageMarks = a.marks[c]
		var mb: DamageMarks = b.marks[c]
		assert_eq(mb.size(), ma.size(), "%s mark count" % c)
		for i: int in ma.size():
			assert_almost_eq(mb.pos[i], ma.pos[i], Vector3.ONE * 0.006, "%s mark %d" % [c, i])
			assert_almost_eq(mb.radius[i], ma.radius[i], 0.006)
			assert_almost_eq(mb.depth[i], ma.depth[i], 0.006)
			assert_eq(mb.type[i], ma.type[i])
		assert_eq(b.plate_gone(c), a.plate_gone(c), "%s plate" % c)
	assert_true(b.plate_gone(&"right_arm") and b.plate_gone(&"legs"))
	assert_false(b.plate_gone(&"torso"))


func test_version_one_saves_migrate() -> void:
	var old: Dictionary = {"version": 1, "data": {"rng": {}, "depth": 2, "money": 10}}
	var up: Dictionary = SaveManager.migrate(old)
	assert_eq(int(up["version"]), SaveManager.VERSION)
	assert_eq(up["data"]["mech"], {})
	var lo: Loadout = Loadout.from_dict(up["data"]["loadout"] as Dictionary)
	assert_eq(lo.get_module(&"right_arm").def_id, &"rotary", "an old run gets the starter loadout")
	assert_eq(up["data"]["inventory"], [])


func test_meta_save_round_trip() -> void:
	MetaState.pilot_xp = 450
	MetaState.unlocks.assign(["chassis_light", "module_minigun"])
	assert_eq(SaveManager.save_meta(), OK)
	MetaState.pilot_xp = 0
	MetaState.unlocks.clear()
	assert_true(SaveManager.load_meta())
	assert_eq(MetaState.pilot_xp, 450)
	assert_eq(MetaState.unlocks, ["chassis_light", "module_minigun"] as Array[String])
	MetaState.pilot_xp = 0
	MetaState.unlocks.clear()
