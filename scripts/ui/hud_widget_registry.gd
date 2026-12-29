class_name HudWidgetRegistry
extends RefCounted
## Authoritative registry of every in-mission release HUD widget across the
## diegetic glass HUD and screens S1..S7 (spec v2.1 1.2, 1.4, 1.5).
## Audited by test_diegetic_hud.gd: no release widget may reveal enemy health.

static var _cache: Array[HudWidgetDef] = []
static var _by_id: Dictionary[StringName, HudWidgetDef] = {}


static func release_widgets() -> Array[HudWidgetDef]:
	if _cache.is_empty():
		_cache = [
			# Glass HUD widgets (spec 1.4, 1.6, 1.7)
			HudWidgetDef.make(&"glass.reticle", "Weapon Reticle & Lead", &"glass", 0, true),
			HudWidgetDef.make(&"glass.compass", "Heading Compass Strip", &"glass", 1),
			HudWidgetDef.make(&"glass.speed", "Ground Speed Readout", &"glass", 1),
			HudWidgetDef.make(&"glass.target_frames", "Target Tracking Frames", &"glass", 1),
			HudWidgetDef.make(&"glass.locked_frame", "Frame Round The Locked Part", &"glass", 1, true),
			HudWidgetDef.make(&"glass.part_frames", "Target Part Frames", &"glass", 2),
			HudWidgetDef.make(&"glass.edge_indicators", "Off-Glass Threat Edge Indicators", &"glass", 1, true),
			HudWidgetDef.make(&"glass.danger_zones", "Telegraph Ground Danger Zones", &"glass", 1, true),
			HudWidgetDef.make(&"glass.structural_analysis", "Building Integrity Overlay", &"glass", 2),
			HudWidgetDef.make(&"glass.wireframe_vision", "Smoke/Fog Wireframe Vision", &"glass", 2),
			HudWidgetDef.make(&"glass.predicted_path", "Predicted Path", &"glass", 2),
			HudWidgetDef.make(&"glass.projectile_arcs", "Projectile Arcs", &"glass", 2),
			HudWidgetDef.make(&"glass.shield_ripple", "Shield Triangle Ripples", &"glass", 0, true),
			HudWidgetDef.make(&"glass.warning_banners", "Condition & Alert Banners", &"glass", 0, true),
			HudWidgetDef.make(&"glass.phase_cards", "Phase Title Cards", &"glass", 0, true),
			HudWidgetDef.make(&"glass.objective_markers", "Objective & Friendly Markers", &"glass", 0, true),
			HudWidgetDef.make(&"glass.lock_warnings", "Incoming Lock-On Warnings", &"glass", 0, true),
			HudWidgetDef.make(&"glass.pattern_readout", "Attack Pattern Readout", &"glass", 2),
			HudWidgetDef.make(&"glass.grapple_prompt", "Grapple / Finisher Prompts", &"glass", 0, true),
			HudWidgetDef.make(&"glass.repair_select", "Diegetic Field Repair Selector", &"glass", 0, true),
			HudWidgetDef.make(&"glass.subtitles_mirror", "Optional Subtitle Mirror", &"glass", 0, true),
			HudWidgetDef.make(&"glass.boot_sequence", "Cockpit Boot Sequence", &"glass", 0, true),
			# Required diegetic cockpit screens S1..S7 (spec 1.2)
			HudWidgetDef.make(&"screen.s1_schematic", "S1 Mech Schematic & Repair", &"S1", 0),
			HudWidgetDef.make(&"screen.s2_tactical", "S2 Tactical Map & Support Table", &"S2", 0),
			HudWidgetDef.make(&"screen.s3_analysis", "S3 Target Analysis & Adaptation", &"S3", 0),
			HudWidgetDef.make(&"screen.s4_systems", "S4 Power, Heat, Weapons & Sync", &"S4", 0),
			HudWidgetDef.make(&"screen.s5_comms", "S5 Sound-Only Comms & Objectives", &"S5", 0),
			HudWidgetDef.make(&"screen.s6_support", "S6 Support Deck Status", &"S6", 0),
			HudWidgetDef.make(&"screen.s7_feed", "S7 PiP Feed & Pilot Vitals", &"S7", 0),
		]
	return _cache


static func widget(id: StringName) -> HudWidgetDef:
	if _by_id.is_empty():
		for w: HudWidgetDef in release_widgets():
			_by_id[w.id] = w
	return _by_id[id]


static func has_enemy_health_widget() -> bool:
	for w: HudWidgetDef in release_widgets():
		if w.reveals_enemy_health:
			return true
	return false
