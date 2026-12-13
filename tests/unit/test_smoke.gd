extends GutTest


func test_autoloads_present() -> void:
	for n: String in ["Events", "GameState", "Settings", "AudioManager", "VfxManager", "DebugOverlay"]:
		assert_not_null(get_tree().root.get_node_or_null(n), n)


func test_title_constant() -> void:
	assert_eq(GameInfo.TITLE, "IRONHEART")


func test_difficulty_presets_load() -> void:
	for p: String in GameState.DIFFICULTY_PATHS:
		var d: DifficultyPreset = load(p) as DifficultyPreset
		assert_not_null(d, p)
		assert_gt(d.monster_hp_mult, 0.0, p)
