extends CanvasLayer
## F3 debug overlay (FPS and the frame time split into process, physics and
## render, physics bodies, particles, mech, monster, city, phase, run seed,
## weather) and debug hotkeys: F1 / F2 next left / right arm weapon, F4
## teleport to the crosshair, F5 heal, F6
## kill targeted part, F7 next phase, F8 debris storm, F9 god mode, F10
## pause, F11 step one physics frame while paused (spec v2: no slow motion),
## F12 show the monster's and enemy mechs' hitboxes and hit proxies (spec
## v2.2 2.9). Hit telemetry by size class is on the overlay.

const REFRESH: float = 0.25

var _label: Label
var _timer: float = 0.0
var _probes: Dictionary = {}  ## PerfProbe key -> usec, the last frame (budget lines)
var _budgets: PerfBudgets = PerfBudgets.get_budgets()
## Screenshot capture from the command line (debug tooling):
##   godot --path . <scene> -- --capture=res://tests/screens/x.png --capture-frames=120 [--capture-setup=<name>]
var _capture_path: String = ""
var _capture_frames: int = 0
var _capture_setup: String = ""
var _hitbox_view: bool = false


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
			Settings.governor = false  # a capture shows the tier as set (software rendering would degrade it all)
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
		PerfProbe.enabled = visible
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), visible)
	elif event.is_action_pressed(&"debug_teleport"):
		_call(GameState.mech, &"debug_teleport")
	elif event.is_action_pressed(&"debug_cycle_left") and GameState.mech is Mech:
		(GameState.mech as Mech).debug_cycle_weapon(MechWeapons.LEFT)
	elif event.is_action_pressed(&"debug_cycle_right") and GameState.mech is Mech:
		(GameState.mech as Mech).debug_cycle_weapon(MechWeapons.RIGHT)
	elif event.is_action_pressed(&"debug_hitboxes"):
		_hitbox_view = not _hitbox_view
		show_hitboxes(_hitbox_view)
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
	PerfProbe.enabled = true
	_probes = PerfProbe.frame.duplicate()
	PerfProbe.frame.clear()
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
	out.append_array(budget_lines())
	var tel: HitTelemetry = GameState.projectiles.telemetry if GameState.projectiles else null
	if tel:
		for size: StringName in tel.shots:
			var t: Vector2i = tel.shots[size] as Vector2i
			out.append("hits vs %s: %d of %d (%.0f%%), proxy %.0f%% of hits" % [size, t.y, t.x,
				tel.hit_rate(size) * 100.0, tel.proxy_share(size) * 100.0])
	for n: Node in [GameState.mech, GameState.monster, GameState.city]:
		if n and n.has_method(&"debug_lines"):
			out.append_array(n.call(&"debug_lines") as PackedStringArray)
	return out


## Draws (or removes) every target hitbox and each target's hit proxy.
func show_hitboxes(on: bool) -> void:
	for t: Node3D in HitProxy.targets():
		for n: Node in t.find_children("DebugHitbox*", "MeshInstance3D", true, false):
			n.queue_free()
		if not on:
			continue
		for n: Node in t.find_children("*", "CollisionShape3D", true, false):
			var area := n.get_parent() as Area3D
			if area == null or (area.collision_layer & HitProxy.TARGET_MASK) == 0:
				continue
			var mi := MeshInstance3D.new()
			mi.name = "DebugHitbox"
			mi.mesh = (n as CollisionShape3D).shape.get_debug_mesh()
			mi.material_override = _debug_mat(Color(1.0, 0.25, 0.2, 0.4))
			n.add_child(mi)
		var cap: Array = t.call(&"proxy_capsule") as Array
		var a: Vector3 = t.to_local(cap[0] as Vector3)
		var b: Vector3 = t.to_local(cap[1] as Vector3)
		var mesh := CapsuleMesh.new()
		mesh.radius = float(cap[2])
		mesh.height = a.distance_to(b) + mesh.radius * 2.0
		var pm := MeshInstance3D.new()
		pm.name = "DebugHitboxProxy"
		pm.mesh = mesh
		pm.material_override = _debug_mat(Color(0.3, 0.6, 1.0, 0.15))
		pm.position = (a + b) * 0.5
		if a.distance_to(b) > 0.01:
			pm.basis = Basis(Quaternion(Vector3.UP, (b - a).normalized()))
		t.add_child(pm)


static func _debug_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.albedo_color = c
	return m


## Spec v2.3 2.2: measured against data/perf/budgets.tres, and the governor.
func budget_lines() -> PackedStringArray:
	var b: PerfBudgets = _budgets
	var vp: RID = get_viewport().get_viewport_rid()
	var scripts: float = 0.0
	for k: StringName in _probes:
		scripts += float(_probes[k]) / 1000.0
	var sim: float = float(_probes.get(&"city.process", 0)) / 1000.0
	for q: StringName in WorkScheduler.last:
		sim += float(WorkScheduler.last[q]) / 1000.0
	var gpu_budget: float = b.gpu_opaque_ms + b.gpu_shadows_ms + b.gpu_transparent_ms + b.gpu_post_ms
	var out := PackedStringArray([
		"budget ms: physics %.1f/%.1f  scripts %.1f/%.1f  sim %.1f/%.1f  render cpu %.1f/%.1f  gpu %.1f/%.1f" % [
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, b.physics_ms, scripts, b.scripts_ms,
			sim, b.simulation_ms, RenderingServer.viewport_get_measured_render_time_cpu(vp), b.render_cpu_ms,
			RenderingServer.viewport_get_measured_render_time_gpu(vp), gpu_budget],
		"budget counts: draw calls %d/%d  triangles %.2fM/%.0fM  awake bodies %d/%d  particles %d/%d" % [
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), b.draw_calls,
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1.0e6, float(b.triangles) / 1.0e6,
			awake_rigid_bodies(), b.active_bodies, _particle_count(), b.particles_sustained],
	])
	var scene: Node = get_tree().current_scene
	var g: PerfGovernor = scene.get(&"governor") as PerfGovernor if scene else null
	if g:
		out.append("governor %s  target %d  avg %.1f ms  scale %.2f  particles %.2f  fx lod %.2f  shadows %.2f  fog %.2f" % [
			"on" if Settings.governor else "off", Settings.target_fps, g.avg_ms, g.value(PerfGovernor.Knob.RENDER_SCALE),
			g.value(PerfGovernor.Knob.PARTICLES), g.value(PerfGovernor.Knob.EFFECT_LOD), g.value(PerfGovernor.Knob.SHADOWS),
			g.value(PerfGovernor.Knob.VOLUMETRIC)])
	return out


func _tick_capture() -> void:
	_capture_frames -= 1
	# "after:<frames>": the staged setup runs that many frames before the shot (default 30).
	if _capture_frames == maxi(setup_value("after").to_int(), 30) and _capture_setup != "":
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
