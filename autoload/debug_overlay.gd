extends CanvasLayer
## F3 debug overlay (FPS and the frame time split into process, physics and
## render, physics bodies, particles, mech, monster, city, phase, run seed,
## weather) and debug hotkeys: F1 / F2 next left / right arm weapon, F4
## teleport to the crosshair, F5 heal, F6
## kill targeted part, F7 next phase, F8 debris storm, F9 god mode, F10
## pause, F11 step one physics frame while paused (spec v2: no slow motion).

const REFRESH: float = 0.25

var _label: Label
var _timer: float = 0.0
## Screenshot capture from the command line (debug tooling):
##   godot --path . <scene> -- --capture=res://tests/screens/x.png --capture-frames=120 [--capture-setup=<name>]
var _capture_path: String = ""
var _capture_frames: int = 0
var _capture_setup: String = ""


## Spec v2.1 0 & 1.2: the F3 debug overlay is only allowed in debug builds.
func can_show_in_build(is_debug: bool = OS.is_debug_build()) -> bool:
	return is_debug


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.62)
	style.set_content_margin_all(8.0)
	panel.add_theme_stylebox_override(&"panel", style)
	panel.position = Vector2(12.0, 12.0)
	_label = Label.new()
	_label.add_theme_font_size_override(&"font_size", 15)
	_label.add_theme_color_override(&"font_color", Color(0.75, 1.0, 0.75))
	panel.add_child(_label)
	add_child(panel)
	visible = false
	if not can_show_in_build():
		set_process(false)
		set_process_unhandled_input(false)
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture_path = arg.get_slice("=", 1)
			_capture_frames = 120
		elif arg.begins_with("--capture-frames="):
			_capture_frames = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--capture-setup="):
			_capture_setup = arg.get_slice("=", 1)
			WeatherManager.debug_setup(_capture_setup)
		elif arg == "--debug-overlay":
			visible = true
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), visible)


## The value of a "key:value" token in --capture-setup ("" if absent).
func setup_value(key: String) -> String:
	for tok: String in _capture_setup.split(","):
		if tok.begins_with(key + ":"):
			return tok.get_slice(":", 1)
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if not can_show_in_build():
		return
	if event.is_action_pressed(&"debug_overlay"):
		visible = not visible
		_timer = 0.0
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), visible)
	elif event.is_action_pressed(&"debug_teleport"):
		_call(GameState.mech, &"debug_teleport")
	elif event.is_action_pressed(&"debug_cycle_left") and GameState.mech is Mech:
		(GameState.mech as Mech).debug_cycle_weapon(MechWeapons.LEFT)
	elif event.is_action_pressed(&"debug_cycle_right") and GameState.mech is Mech:
		(GameState.mech as Mech).debug_cycle_weapon(MechWeapons.RIGHT)
	elif event.is_action_pressed(&"debug_god_mode"):
		GameState.god_mode = not GameState.god_mode
	elif event.is_action_pressed(&"debug_pause"):
		get_tree().paused = not get_tree().paused
	elif event.is_action_pressed(&"debug_step") and get_tree().paused:
		_step()
	elif event.is_action_pressed(&"debug_heal"):
		_call(GameState.mech, &"debug_heal")
	elif event.is_action_pressed(&"debug_kill_part"):
		_call(GameState.monster, &"debug_kill_targeted_part")
	elif event.is_action_pressed(&"debug_next_phase"):
		_call(GameState.monster, &"debug_next_phase")
	elif event.is_action_pressed(&"debug_debris_storm"):
		_call(GameState.city, &"debug_debris_storm")


## Runs one physics frame, then pauses again: the first await resumes as that
## frame starts, the second once it has run.
func _step() -> void:
	get_tree().paused = false
	await get_tree().physics_frame
	await get_tree().physics_frame
	get_tree().paused = true


func _process(delta: float) -> void:
	if _capture_path != "":
		_tick_capture()
	if not visible:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = REFRESH
	_label.text = "\n".join(lines())


func lines() -> PackedStringArray:
	var vp: RID = get_viewport().get_viewport_rid()
	var out := PackedStringArray([
		"%s  FPS %d  draw calls %d" % [GameInfo.TITLE, Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)],
		"frame ms: process %.2f  physics %.2f  render cpu %.2f gpu %.2f" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			RenderingServer.viewport_get_measured_render_time_cpu(vp), RenderingServer.viewport_get_measured_render_time_gpu(vp)],
		"rigid bodies active %d  particles ~%d%s%s" % [awake_rigid_bodies(), _particle_count(),
			"  PAUSED" if get_tree().paused else "", "  GOD" if GameState.god_mode else ""],
		"flow %s  phase %d  fight time %.0fs" % [GameState.Flow.keys()[GameState.flow], GameState.phase, GameState.fight_time],
		"run seed %d  depth %d  weather %s" % [RunRng.run_seed, RunState.depth, WeatherManager.forecast()],
	])
	for n: Node in [GameState.mech, GameState.monster, GameState.city]:
		if n and n.has_method(&"debug_lines"):
			out.append_array(n.call(&"debug_lines") as PackedStringArray)
	return out


func _tick_capture() -> void:
	_capture_frames -= 1
	if _capture_frames == 30 and _capture_setup != "":
		var skip := InputEventAction.new()  # a staged shot starts the fight
		skip.action = &"skip_intro"
		skip.pressed = true
		Input.parse_input_event(skip)
		for n: Node in [GameState.mech, GameState.monster, GameState.city, get_tree().current_scene]:
			if n and n.has_method(&"debug_capture_setup"):
				n.call(&"debug_capture_setup", _capture_setup)
	if _capture_frames > 0:
		return
	var vp: RID = get_viewport().get_viewport_rid()
	print("capture: %s, %d draw calls in the frame (main view %d + its shadows %d), %d objects, %d primitives" % [
		Settings.quality_preset().display_name, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	var vram_mb: float = float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / 1048576.0
	var tex_mb: float = float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)) / 1048576.0
	var buf_mb: float = float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)) / 1048576.0
	print("capture vram: total %.1f MB (textures %.1f MB, buffers %.1f MB), load %.2f s" % [
		vram_mb, tex_mb, buf_mb, float(Time.get_ticks_msec()) / 1000.0])
	var img: Image = get_viewport().get_texture().get_image()
	var path: String = _capture_path
	_capture_path = ""
	if img == null:
		push_error("capture: no image (headless renderer?)")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var err: Error = img.save_png(path)
	print("capture saved: ", path, " err=", err)
	get_tree().quit(0 if err == OK else 1)


## Rigid bodies simulating right now (not asleep, frozen or paused): the
## spec's "active rigid bodies" budget. Jolt reports 0 for the physics
## server's active-object count, so they are counted in the tree.
func awake_rigid_bodies() -> int:
	var n: int = 0
	for node: Node in get_tree().root.find_children("*", "RigidBody3D", true, false):
		var body := node as RigidBody3D
		if body.can_process() and not body.freeze and not body.sleeping:
			n += 1
	return n


func _particle_count() -> int:
	return int(VfxManager.call(&"active_particles")) if VfxManager.has_method(&"active_particles") else 0


func _call(target: Node, method: StringName) -> void:
	if target and target.has_method(method):
		target.call(method)
