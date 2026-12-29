extends GutTest
## docs/TUNING.md names every exported field of every tuning resource class
## (spec 12: it "lists every tunable resource, its purpose, and safe ranges").


func test_every_tunable_is_documented() -> void:
	var classes: Array[Script] = [DifficultyPreset, QualityPreset, MechStats, MechComponentStats, WeaponStats,
		MonsterStats, MonsterPartStats, AttackStats, CityLayout, BuildingArchetype, PropStats, SoundBank,
		SoundEvent, FlowStats, AttentionConfig, CommsConfig, CommsEvent, CommsLine, VoiceConfig, VoiceProfile, ReactionProfile, MechLoadout, AttackRules, WorldLayout, ZoneDef,
		WeatherTable, WeatherDef, SeasonDef, TimeOfDayDef, ItemCatalog, ModuleDef, AffixDef, SetDef, RelicDef,
		ConsumableDef, EconomyConfig, SupportDef, MonsterGenConfig, BodyPlan, SizeClass, PartVariant, AbilityDef,
		TraitDef, RunMapConfig, MissionDef, EventDef, EventChoice, BiomeDef, HorizonDef, MetaConfig, MetaUnlock, ApexDef,
		ImpactConfig, ImpactBank, ImpactProfile, HudWidgetDef, ConditionEvent, ConditionEventBank,
		CockpitDef, CockpitBank, SensorTierDef, SensorTierBank, SyncConfig,
		PilotProfile, EnemyMechDef, EnemyMechBank, DropConfig, ArtPalette, GradingPreset, PerfBudgets, GovernorConfig, WorkSchedulerConfig,
		HitProxyConfig, AimAssistConfig, OrganicMaterialDef, FluidProfile, MotionProfile, RubbleConfig, MaterialDef, ScatterDef, AmbientConfig, EffectBudgetConfig, BloodEmissionProfile, BlastChunkingConfig]
	var doc: String = FileAccess.get_file_as_string("res://docs/TUNING.md")
	var missing: Array[String] = []
	for s: Script in classes:
		for p: Dictionary in s.get_script_property_list():
			var usage: int = p["usage"]
			var field: String = p["name"]
			if usage & PROPERTY_USAGE_SCRIPT_VARIABLE and usage & PROPERTY_USAGE_EDITOR \
					and RegEx.create_from_string("\\b%s\\b" % field).search(doc) == null:
				missing.append("%s.%s" % [s.get_global_name(), field])
	assert_eq(missing.size(), 0, "missing from docs/TUNING.md: " + ", ".join(missing))
