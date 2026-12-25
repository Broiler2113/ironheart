class_name ImpactLab
extends Node3D
## Dev tool scene (spec v2.1 4.8): pick any ImpactProfile (weapon, attack,
## explosion, hit), pick a target dummy kind (armor, flesh, weakpoint,
## enemy_mech, building, glass, ground), tweak every ImpactProfile field live
## with sliders, trigger test impacts and export the tuned profile to .tres.

const TARGET_KINDS: Array[StringName] = [&"armor", &"flesh", &"weakpoint", &"enemy_mech", &"building", &"glass", &"ground"]

var selected_id: StringName = &"autocannon"
var target_kind: StringName = &"armor"
var working_profile: ImpactProfile = null
var dummy_pos := Vector3(0.0, 12.0, -45.0)

var _profile_opt: OptionButton = null
var _target_opt: OptionButton = null
var _status_lbl: Label = null
var _sliders: Dictionary = {}  ## field -> HSlider
var _dummy_mesh: MeshInstance3D = null
var _cam: Camera3D = null


func _ready() -> void:
	_build_stage()
	_build_ui()
	_select_profile(selected_id)


func _build_stage() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45.0, 35.0, 0.0)
	add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200.0, 200.0)
	floor_mesh.mesh = plane
	floor_mesh.material_override = LookdevStage.mat(Color(0.22, 0.23, 0.24), 0.9)
	add_child(floor_mesh)
	_dummy_mesh = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(12.0, 24.0, 12.0)
	_dummy_mesh.mesh = box
	_dummy_mesh.position = dummy_pos
	_dummy_mesh.material_override = LookdevStage.mat(Color(0.6, 0.35, 0.2), 0.6, 0.3)
	add_child(_dummy_mesh)
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.look_at_from_position(Vector3(0.0, 16.0, 10.0), dummy_pos)
	_cam.make_current()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(16.0, 16.0)
	panel.custom_minimum_size = Vector2(420.0, 680.0)
	layer.add_child(panel)
	var root := VBoxContainer.new()
	panel.add_child(root)
	var title := Label.new()
	title.text = "IMPACT LAB (SPEC v2.1)"
	title.add_theme_font_size_override(&"font_size", 20)
	root.add_child(title)

	var top := HBoxContainer.new()
	root.add_child(top)
	_profile_opt = OptionButton.new()
	_profile_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ids: Array[StringName] = ImpactDirector.all_profile_ids()
	for i: int in ids.size():
		_profile_opt.add_item(String(ids[i]))
		if ids[i] == selected_id:
			_profile_opt.selected = i
	_profile_opt.item_selected.connect(func(idx: int) -> void:
		_select_profile(StringName(_profile_opt.get_item_text(idx))))
	top.add_child(_profile_opt)

	_target_opt = OptionButton.new()
	for tk: StringName in TARGET_KINDS:
		_target_opt.add_item(String(tk))
	_target_opt.item_selected.connect(func(idx: int) -> void:
		target_kind = TARGET_KINDS[idx])
	top.add_child(_target_opt)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	var fields: Array = [
		["base_energy", 0.0, 3000.0, 10.0],
		["camera_trauma", 0.0, 1.0, 0.02],
		["camera_fov_punch", -10.0, 10.0, 0.1],
		["camera_directional", 0.0, 1.0, 0.05],
		["cockpit_flash_energy", 0.0, 10.0, 0.2],
		["cockpit_flash_duration", 0.0, 0.6, 0.01],
		["cockpit_rattle", 0.0, 6.0, 0.1],
		["cockpit_hud_glitch", 0.0, 1.0, 0.05],
		["audio_duck_db", -18.0, 0.0, 0.5],
		["audio_duck_duration", 0.0, 2.0, 0.05],
		["audio_concussion_radius", 0.0, 150.0, 5.0],
		["vfx_scale", 0.0, 4.0, 0.1],
		["vfx_dust_blast", 0.0, 3.0, 0.1],
		["physics_impulse", 0.0, 1000.0, 10.0],
		["physics_knockback", 0.0, 60.0, 1.0],
		["physics_joint_kick", 0.0, 3.0, 0.1],
		["shockwave_radius", 0.0, 200.0, 5.0],
		["haptics_weak", 0.0, 1.0, 0.05],
		["haptics_strong", 0.0, 1.0, 0.05],
		["haptics_duration", 0.0, 1.0, 0.02],
	]
	for spec: Array in fields:
		var fname: String = spec[0] as String
		var lbl := Label.new()
		lbl.text = fname
		grid.add_child(lbl)
		var sl := HSlider.new()
		sl.min_value = float(spec[1])
		sl.max_value = float(spec[2])
		sl.step = float(spec[3])
		sl.custom_minimum_size = Vector2(180.0, 20.0)
		sl.value_changed.connect(func(v: float) -> void:
			if working_profile:
				working_profile.set(fname, v)
				ImpactDirector.set_profile(working_profile))
		grid.add_child(sl)
		_sliders[fname] = sl

	var btns := HBoxContainer.new()
	root.add_child(btns)
	var fire_btn := Button.new()
	fire_btn.text = "Trigger Impact"
	fire_btn.pressed.connect(trigger_test_impact)
	btns.add_child(fire_btn)
	var export_btn := Button.new()
	export_btn.text = "Export .tres"
	export_btn.pressed.connect(func() -> void: export_profile())
	btns.add_child(export_btn)

	_status_lbl = Label.new()
	_status_lbl.text = "Ready"
	root.add_child(_status_lbl)


func _select_profile(pid: StringName) -> void:
	selected_id = pid
	var src: ImpactProfile = ImpactDirector.get_profile(pid)
	if src == null:
		return
	working_profile = src.duplicate() as ImpactProfile
	for fname: String in _sliders:
		(_sliders[fname] as HSlider).set_value_no_signal(float(working_profile.get(fname)))
	if _status_lbl:
		_status_lbl.text = "Loaded %s (tier %d)" % [pid, working_profile.tier]


func trigger_test_impact() -> ImpactEvent:
	if working_profile == null:
		return null
	ImpactDirector.set_profile(working_profile)
	var kind: StringName = &"shot" if working_profile.category == &"weapon" else working_profile.category
	var ev: ImpactEvent = ImpactDirector.trigger(kind, working_profile.id, dummy_pos, Vector3.FORWARD,
		working_profile.base_energy, target_kind, self)
	if _status_lbl:
		_status_lbl.text = "Fired %s -> %s (dispatched=%d clamps=%d)" % [
			working_profile.id, target_kind, ImpactDirector.events_dispatched, ImpactDirector.budget_clamps]
	return ev


## Exports the tuned working_profile to data/impact/profiles/<id>.tres (or custom path).
func export_profile(out_path: String = "") -> Error:
	if working_profile == null:
		return ERR_UNCONFIGURED
	var path: String = out_path if out_path != "" else ImpactDirector.PROFILE_OVERRIDES_DIR.path_join(String(working_profile.id) + ".tres")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var err: Error = ResourceSaver.save(working_profile, path)
	if _status_lbl:
		_status_lbl.text = "Exported %s (err=%d)" % [path, err]
	return err
