extends SceneTree
## Generates data/mech/cockpit_bank.tres with all 6 spec v2.1 2.4 cockpits:
## panoramic_canopy, wide_visor, split_dual_pane (starter), quad_pane, dome, narrow_slit.
## Run: godot --headless --path . --script res://tools/gen_cockpit_bank.gd

const OUT_PATH: String = "res://data/mech/cockpit_bank.tres"
const EYE := Vector3(0.0, 0.45, -0.35)
const REF_AREA: float = 6.5

## A pane's `opening` and a cockpit's `hud_rect` are what the eye sees of them,
## in tangents of the view (left, bottom, width, height). After moving a pane,
## strut or screen run test_cockpit_variants: it casts rays at the built cockpit
## and prints where an opening is blocked.


func _initialize() -> void:
	var bank := CockpitBank.new()
	bank.cockpits.append(_make_split_dual_pane())
	bank.cockpits.append(_make_panoramic_canopy())
	bank.cockpits.append(_make_wide_visor())
	bank.cockpits.append(_make_quad_pane())
	bank.cockpits.append(_make_dome())
	bank.cockpits.append(_make_narrow_slit())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_PATH.get_base_dir()))
	var err: Error = ResourceSaver.save(bank, OUT_PATH)
	print("gen_cockpit_bank: saved ", bank.cockpits.size(), " cockpits -> ", OUT_PATH, " err=", err)
	quit(0 if err == OK else 1)


func _base(p_id: StringName, p_name: String, desc: String, tier: int, price: int, style: StringName) -> CockpitDef:
	var d := CockpitDef.new()
	d.id = p_id
	d.display_name = p_name
	d.description = desc
	d.price_tier = tier
	d.price = price
	d.eye_position = EYE
	d.panel_origin = Vector3(0.0, -0.55, -1.6)
	d.panel_rot_deg = Vector3(28.0, 0.0, 0.0)
	d.panel_spacing = 0.20
	d.light_positions = [Vector3(0.0, 1.5, 0.2), Vector3(0.0, 0.8, -1.6)]
	d.cosmetic_style = style
	d.reference_area = REF_AREA
	return d


func _screen(pos: Vector3, sz: Vector2, look_at_eye: bool = true) -> Dictionary:
	return {"pos": pos, "size": sz, "rot_deg": Vector3.ZERO, "look_at_eye": look_at_eye}


## 1. Split dual-pane (starter): two armored panes separated by a central pillar
## creating a genuine center blind spot; screens flank below and to the sides.
func _make_split_dual_pane() -> CockpitDef:
	var d := _base(&"split_dual_pane", "Split Dual-Pane",
		"Two reinforced panes split by a central armored pillar. Balanced protection and forward view.",
		1, 450, &"industrial_standard")
	d.hud_rect = Rect2(-1.14, -0.39, 2.28, 0.84)
	d.glass_panes = [
		{"id": &"left", "center": Vector3(-1.12, 0.5, -2.1), "size": Vector2(1.9, 1.65), "rot_deg": Vector3.ZERO, "opening": Rect2(-0.99, -0.36, 0.85, 0.8), "hp": 110.0, "seed": 11},
		{"id": &"right", "center": Vector3(1.12, 0.5, -2.1), "size": Vector2(1.9, 1.65), "rot_deg": Vector3.ZERO, "opening": Rect2(0.14, -0.36, 0.85, 0.8), "hp": 110.0, "seed": 12},
	]
	d.struts = [
		{"center": Vector3(0.0, 0.5, -2.04), "size": Vector3(0.24, 1.75, 0.24), "rot_deg": Vector3.ZERO},
		{"center": Vector3(-2.14, 0.5, -2.04), "size": Vector3(0.16, 1.75, 0.24), "rot_deg": Vector3.ZERO},
		{"center": Vector3(2.14, 0.5, -2.04), "size": Vector3(0.16, 1.75, 0.24), "rot_deg": Vector3.ZERO},
	]
	d.screen_layout = {
		&"S1": _screen(Vector3(-0.96, -0.34, -1.78), Vector2(0.54, 0.34)),
		&"S2": _screen(Vector3(-0.34, -0.34, -1.78), Vector2(0.54, 0.34)),
		&"S4": _screen(Vector3(0.34, -0.34, -1.78), Vector2(0.54, 0.34)),
		&"S3": _screen(Vector3(0.96, -0.34, -1.78), Vector2(0.54, 0.34)),
		&"S5": _screen(Vector3(-1.5, -0.06, -1.42), Vector2(0.56, 0.35)),
		&"S6": _screen(Vector3(1.5, -0.06, -1.42), Vector2(0.56, 0.35)),
		&"S7": _screen(Vector3(1.52, 0.44, -1.28), Vector2(0.54, 0.34)),
	}
	return d


## 2. Panoramic canopy: one huge front pane + angled side panes with minimal thin
## struts; widest view & highest HUD area; higher glass exposure multiplier.
func _make_panoramic_canopy() -> CockpitDef:
	var d := _base(&"panoramic_canopy", "Panoramic Canopy",
		"Huge panoramic front and side canopy with minimal struts. Maximum glass HUD space, higher cockpit exposure.",
		3, 900, &"canopy_aero")
	d.hud_rect = Rect2(-1.73, -0.5, 3.46, 1.2)
	d.glass_panes = [
		{"id": &"main", "center": Vector3(0.0, 0.56, -2.1), "size": Vector2(3.4, 2.05), "rot_deg": Vector3.ZERO, "opening": Rect2(-0.85, -0.42, 1.7, 1.0), "hp": 85.0, "seed": 21},
		{"id": &"side_l", "center": Vector3(-2.05, 0.56, -1.65), "size": Vector2(1.15, 1.9), "rot_deg": Vector3(0.0, 38.0, 0.0), "opening": Rect2(-1.73, -0.44, 0.62, 1.04), "hp": 80.0, "seed": 22},
		{"id": &"side_r", "center": Vector3(2.05, 0.56, -1.65), "size": Vector2(1.15, 1.9), "rot_deg": Vector3(0.0, -38.0, 0.0), "opening": Rect2(1.11, -0.24, 0.58, 0.84), "hp": 80.0, "seed": 23},
	]
	d.struts = [
		{"center": Vector3(-1.74, 0.56, -2.02), "size": Vector3(0.08, 2.05, 0.14), "rot_deg": Vector3.ZERO},
		{"center": Vector3(1.74, 0.56, -2.02), "size": Vector3(0.08, 2.05, 0.14), "rot_deg": Vector3.ZERO},
	]
	d.screen_layout = {
		&"S1": _screen(Vector3(-0.98, -0.44, -1.78), Vector2(0.54, 0.34)),
		&"S2": _screen(Vector3(-0.34, -0.44, -1.8), Vector2(0.54, 0.34)),
		&"S4": _screen(Vector3(0.34, -0.44, -1.8), Vector2(0.54, 0.34)),
		&"S3": _screen(Vector3(0.98, -0.44, -1.78), Vector2(0.54, 0.34)),
		&"S5": _screen(Vector3(-1.55, -0.34, -1.42), Vector2(0.54, 0.34)),
		&"S6": _screen(Vector3(1.55, -0.34, -1.42), Vector2(0.54, 0.34)),
		&"S7": _screen(Vector3(1.62, -0.02, -1.16), Vector2(0.52, 0.33)),
	}
	return d


## 3. Wide visor: wide, short horizontal visor; screens stacked cleanly below.
func _make_wide_visor() -> CockpitDef:
	var d := _base(&"wide_visor", "Wide Visor",
		"Wide, low-profile horizontal viewport with unobstructed center horizon and stacked lower displays.",
		2, 620, &"visor_tac")
	d.hud_rect = Rect2(-1.16, -0.21, 2.32, 0.66)
	d.glass_panes = [
		{"id": &"visor_center", "center": Vector3(0.0, 0.66, -2.1), "size": Vector2(4.2, 1.32), "rot_deg": Vector3.ZERO, "opening": Rect2(-1.1, -0.21, 2.2, 0.66), "hp": 105.0, "seed": 31},
	]
	d.struts = [
		{"center": Vector3(-2.18, 0.66, -2.04), "size": Vector3(0.16, 1.4, 0.22), "rot_deg": Vector3.ZERO},
		{"center": Vector3(2.18, 0.66, -2.04), "size": Vector3(0.16, 1.4, 0.22), "rot_deg": Vector3.ZERO},
	]
	d.screen_layout = {
		&"S1": _screen(Vector3(-0.94, -0.3, -1.76), Vector2(0.56, 0.34)),
		&"S2": _screen(Vector3(-0.32, -0.3, -1.76), Vector2(0.56, 0.34)),
		&"S4": _screen(Vector3(0.32, -0.3, -1.76), Vector2(0.56, 0.34)),
		&"S3": _screen(Vector3(0.94, -0.3, -1.76), Vector2(0.56, 0.34)),
		&"S5": _screen(Vector3(-1.48, -0.14, -1.44), Vector2(0.56, 0.35)),
		&"S6": _screen(Vector3(1.48, -0.14, -1.44), Vector2(0.56, 0.35)),
		&"S7": _screen(Vector3(1.52, 0.24, -1.32), Vector2(0.54, 0.34)),
	}
	return d


## 4. Quad-pane: four windows in a 2x2 grid with heavy central cross framing.
func _make_quad_pane() -> CockpitDef:
	var d := _base(&"quad_pane", "Quad-Pane",
		"Four armored panes in a reinforced 2x2 grid. Resilient modular glass segments with cross framing.",
		2, 680, &"industrial_heavy")
	d.hud_rect = Rect2(-1.11, -0.42, 2.22, 0.91)
	d.glass_panes = [
		{"id": &"top_left", "center": Vector3(-1.05, 0.96, -2.1), "size": Vector2(1.85, 0.78), "rot_deg": Vector3.ZERO, "opening": Rect2(-1.1, 0.1, 1.0, 0.38), "hp": 115.0, "seed": 41},
		{"id": &"top_right", "center": Vector3(1.05, 0.96, -2.1), "size": Vector2(1.85, 0.78), "rot_deg": Vector3.ZERO, "opening": Rect2(0.1, 0.1, 1.0, 0.38), "hp": 115.0, "seed": 42},
		{"id": &"bot_left", "center": Vector3(-1.05, 0.06, -2.1), "size": Vector2(1.85, 0.78), "rot_deg": Vector3.ZERO, "opening": Rect2(-1.06, -0.42, 0.95, 0.39), "hp": 115.0, "seed": 43},
		{"id": &"bot_right", "center": Vector3(1.05, 0.06, -2.1), "size": Vector2(1.85, 0.78), "rot_deg": Vector3.ZERO, "opening": Rect2(0.11, -0.42, 0.95, 0.39), "hp": 115.0, "seed": 44},
	]
	d.struts = [
		{"center": Vector3(0.0, 0.51, -2.04), "size": Vector3(0.2, 1.8, 0.24), "rot_deg": Vector3.ZERO},
		{"center": Vector3(0.0, 0.51, -2.04), "size": Vector3(4.1, 0.14, 0.24), "rot_deg": Vector3.ZERO},
	]
	d.screen_layout = {
		&"S1": _screen(Vector3(-0.96, -0.44, -1.74), Vector2(0.54, 0.34)),
		&"S2": _screen(Vector3(-0.34, -0.44, -1.74), Vector2(0.54, 0.34)),
		&"S4": _screen(Vector3(0.34, -0.44, -1.74), Vector2(0.54, 0.34)),
		&"S3": _screen(Vector3(0.96, -0.44, -1.74), Vector2(0.54, 0.34)),
		&"S5": _screen(Vector3(-1.52, -0.18, -1.36), Vector2(0.56, 0.35)),
		&"S6": _screen(Vector3(1.52, -0.18, -1.36), Vector2(0.56, 0.35)),
		&"S7": _screen(Vector3(1.54, 0.34, -1.26), Vector2(0.54, 0.34)),
	}
	return d


## 5. Dome: raised observation bubble with side & upward panes; screens ring the base.
func _make_dome() -> CockpitDef:
	var d := _base(&"dome", "Observation Dome",
		"Raised multi-facet bubble dome with superior upward and lateral sightlines for aerial kaiju.",
		3, 980, &"dome_recon")
	d.hud_rect = Rect2(-1.73, -0.35, 3.46, 1.3)
	d.glass_panes = [
		{"id": &"front", "center": Vector3(0.0, 0.62, -2.05), "size": Vector2(2.6, 1.5), "rot_deg": Vector3.ZERO, "opening": Rect2(-0.73, -0.27, 1.46, 0.56), "hp": 80.0, "seed": 51},
		{"id": &"upper", "center": Vector3(0.0, 1.48, -1.48), "size": Vector2(2.5, 1.15), "rot_deg": Vector3(42.0, 0.0, 0.0), "opening": Rect2(-0.76, 0.45, 1.52, 0.17), "hp": 75.0, "seed": 52},
		{"id": &"dome_l", "center": Vector3(-1.78, 0.72, -1.48), "size": Vector2(1.45, 1.45), "rot_deg": Vector3(0.0, 48.0, 0.0), "opening": Rect2(-1.5, -0.06, 0.42, 0.66), "hp": 80.0, "seed": 53},
		{"id": &"dome_r", "center": Vector3(1.78, 0.72, -1.48), "size": Vector2(1.45, 1.45), "rot_deg": Vector3(0.0, -48.0, 0.0), "opening": Rect2(1.1, -0.25, 0.63, 0.89), "hp": 80.0, "seed": 54},
	]
	d.struts = [
		{"center": Vector3(-1.34, 0.62, -1.98), "size": Vector3(0.08, 1.55, 0.14), "rot_deg": Vector3.ZERO},
		{"center": Vector3(1.34, 0.62, -1.98), "size": Vector3(0.08, 1.55, 0.14), "rot_deg": Vector3.ZERO},
	]
	d.screen_layout = {
		&"S1": _screen(Vector3(-0.96, -0.34, -1.72), Vector2(0.54, 0.34)),
		&"S2": _screen(Vector3(-0.34, -0.34, -1.74), Vector2(0.54, 0.34)),
		&"S4": _screen(Vector3(0.34, -0.34, -1.74), Vector2(0.54, 0.34)),
		&"S3": _screen(Vector3(0.96, -0.34, -1.72), Vector2(0.54, 0.34)),
		&"S5": _screen(Vector3(-1.45, -0.26, -1.35), Vector2(0.54, 0.34)),
		&"S6": _screen(Vector3(1.45, -0.26, -1.35), Vector2(0.54, 0.34)),
		&"S7": _screen(Vector3(-1.45, 0.18, -1.16), Vector2(0.52, 0.33)),
	}
	return d


## 6. Narrow slit: heavily armored viewing slit with minimal glass exposure;
## oversized front console dominated by all 7 screens.
func _make_narrow_slit() -> CockpitDef:
	var d := _base(&"narrow_slit", "Armored Slit",
		"Heavy bunker bulkhead with a narrow armored viewing slit. Lowest glass exposure; relies on full console instrumentation.",
		2, 720, &"bunker_armor")
	d.hud_rect = Rect2(-0.85, -0.07, 1.7, 0.34)
	d.glass_panes = [
		{"id": &"slit", "center": Vector3(0.0, 0.62, -2.1), "size": Vector2(3.1, 0.68), "rot_deg": Vector3.ZERO, "opening": Rect2(-0.81, -0.07, 1.62, 0.34), "hp": 150.0, "seed": 61},
	]
	d.struts = [
		{"center": Vector3(-1.66, 0.62, -2.02), "size": Vector3(0.24, 0.84, 0.28), "rot_deg": Vector3.ZERO},
		{"center": Vector3(1.66, 0.62, -2.02), "size": Vector3(0.24, 0.84, 0.28), "rot_deg": Vector3.ZERO},
	]
	d.screen_layout = {
		&"S1": _screen(Vector3(-0.96, -0.28, -1.76), Vector2(0.58, 0.36)),
		&"S2": _screen(Vector3(-0.32, -0.28, -1.76), Vector2(0.58, 0.36)),
		&"S4": _screen(Vector3(0.32, -0.28, -1.76), Vector2(0.58, 0.36)),
		&"S3": _screen(Vector3(0.96, -0.28, -1.76), Vector2(0.58, 0.36)),
		&"S5": _screen(Vector3(-0.96, 0.12, -1.78), Vector2(0.56, 0.34)),
		&"S6": _screen(Vector3(0.0, 0.12, -1.78), Vector2(0.56, 0.34)),
		&"S7": _screen(Vector3(0.96, 0.12, -1.78), Vector2(0.56, 0.34)),
	}
	return d
