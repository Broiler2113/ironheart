class_name HudWidgetDef
extends Resource
## Registry entry for one in-mission HUD widget (spec v2.1 1.5, 5).
## Every release HUD widget MUST declare `reveals_enemy_health = false`;
## the UI audit unit test enforces this hard rule.

@export var id: StringName = &""
@export var display_name: String = ""
## Surface id: &"glass" or &"S1"..&"S7".
@export var surface: StringName = &"glass"
## Minimum HUD density mode: 0 Minimal, 1 Standard, 2 Full Analysis.
@export var min_density: int = 0
## Shown however hectic it gets when the density adapts (spec v2.6 4.3).
@export var critical: bool = false
## Hard audit flag (spec v2.1 1.5): MUST be false for every release widget.
@export var reveals_enemy_health: bool = false


static func make(p_id: StringName, p_name: String, p_surface: StringName, p_density: int = 0, p_critical: bool = false) -> HudWidgetDef:
	var w := HudWidgetDef.new()
	w.id = p_id
	w.display_name = p_name
	w.surface = p_surface
	w.min_density = p_density
	w.critical = p_critical
	return w
