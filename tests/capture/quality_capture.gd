extends Scenario
## Spec v2.2 Q0 "before" captures (and the "after" set for every later
## visual milestone): each body plan from 3 angles and 3 distances in
## neutral and in-mission light, then a severing, a weak-point hit, a heavy
## blood spray, a stump, blood on the cockpit glass and the mech hit by the
## monster. Needs the real renderer:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --audio-driver Dummy --fixed-fps 60 --resolution 1280x720 \
##     res://tests/capture/quality_capture.tscn -- --quality=medium --capture-out=user://audit/before
## tools/contact_sheet.py turns the folder into one sheet per subject.
## `--only=gore` skips the body plans.

const ARENA: String = "res://scenes/arena/arena.tscn"
const ANGLES: Array[float] = [0.0, 90.0, 225.0]  ## front, side, three-quarter rear
const DISTANCES: Array[float] = [1.2, 2.5, 5.0]  ## times the body's height
const LIGHTS: Array = [["neutral", "clear", "summer", "day"], ["mission", "overcast", "autumn", "dusk"]]

var out: String = "user://audit/before"
var only_gore: bool = false
var cam: Camera3D = null


func _init() -> void:
	scene_path = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-out="):
			out = arg.get_slice("=", 1)
		only_gore = only_gore or arg == "--only=gore"


func run() -> void:
	timeout_sec = 1800.0
	DirAccess.make_dir_recursive_absolute(out)
	for style: int in ([] if only_gore else range(BodyPlan.Style.size())):
		var plan: String = String(BodyPlan.Style.keys()[style]).to_lower()
		for light: Array in LIGHTS:
			await _load(_seed_for(style), light)
			arena.monster.ai.frozen = true
			await frames(30)
			var box: AABB = _bounds(arena.monster.body)
			print("capture: %s %s bounds %s" % [plan, light[0], box])
			for a: float in ANGLES:
				for d: float in DISTANCES:
					var dir := Vector3(sin(deg_to_rad(a)), 0.0, cos(deg_to_rad(a)))
					var front: Vector3 = -arena.monster.global_basis.z
					dir = Basis(Vector3.UP, front.signed_angle_to(Vector3.BACK, Vector3.UP) * -1.0) * dir
					var c: Vector3 = box.get_center()
					await shot("%s_%s_a%03d_d%.1f" % [plan, light[0], int(a), d], c + dir * box.size.y * d + Vector3.UP * box.size.y * 0.25, c)
	await _gore()
	check(true, "captures written to %s" % ProjectSettings.globalize_path(out))


func _gore() -> void:
	await _load(_seed_for(BodyPlan.Style.BIPED), LIGHTS[1])
	var m: Monster = arena.monster
	m.ai.frozen = true
	await frames(30)
	var box: AABB = _bounds(m.body)
	var front: Vector3 = -m.global_basis.z
	var eye: Vector3 = box.get_center() + front * box.size.y * 1.1 + Vector3.UP * box.size.y * 0.1
	var weak: Area3D = null
	for id: StringName in m.body.hitboxes:
		for a: Area3D in m.body.hitboxes[id]:
			if weak == null and int(a.get_meta(&"zone_kind", m.part_hit_kind(id))) == DamageInfo.Hit.WEAK:
				weak = a
	if weak:
		var p: Vector3 = weak.global_position
		var info := DamageInfo.make(400.0, DamageInfo.Type.KINETIC, p, (p - eye).normalized(), arena.mech)
		Combat.hit(weak, info)
		await shot("gore_weakpoint_hit", p + front * 25.0 + Vector3.UP * 4.0, p, 4)
	var arm: Node3D = m.body.aim_nodes.get(&"left_arm") as Node3D
	if arm:
		var p: Vector3 = arm.global_position
		m.kill_part(&"left_arm", front)
		await shot("gore_severing", p + front * 40.0 + Vector3.UP * 6.0, p, 12)
		await frames(240)
		await shot("gore_stump", p + front * 16.0 + m.global_basis.x * -10.0, p, 2)
	var spray_at: Vector3 = box.get_center() + front * box.size.z * 0.3
	for k: int in 3:
		VfxManager.spray(&"fan", spray_at, (front + Vector3.UP * 0.4).normalized(), 3.0)
		VfxManager.spray(&"curtain", spray_at, Vector3.UP, 2.0)
	await shot("gore_blood_spray", spray_at + front * 45.0 + Vector3.UP * 8.0, spray_at, 30)
	var ground: Vector3 = Vector3(spray_at.x, 0.0, spray_at.z) + front * 30.0
	for k: int in 6:
		var dir: Vector3 = front.rotated(Vector3.UP, (float(k) - 2.5) * 0.4)
		VfxManager.squirt(ground + Vector3.UP * 20.0 + dir * float(k) * 3.0, dir * 10.0, 0.4, 2.0, 0.2)
	VfxManager.squirt(ground + Vector3.UP * 5.0, Vector3.DOWN * 5.0, 2.0, 1.0, 0.3)
	await shot("gore_blood_ground", ground + front * 40.0 + Vector3.UP * 30.0, ground, 60)
	VfxManager._time += 120.0
	VfxManager._dry()
	await shot("gore_blood_dried", ground + front * 40.0 + Vector3.UP * 30.0, ground, 4)
	var cockpit: Cockpit = arena.mech.cockpit
	cockpit.glass_state.splatter(&"blood", 0.8)
	cam.clear_current()
	await frames(20)
	await _save("gore_glass_blood")
	cam.make_current()
	var mech_at: Vector3 = arena.mech.global_position + Vector3.UP * 15.0
	var hb: Area3D = _hitbox(arena.mech)
	if hb:
		var info := DamageInfo.make(300.0, DamageInfo.Type.KINETIC, hb.global_position, front * -1.0, m)
		Combat.hit(hb, info)
	await shot("mech_hit_by_monster", mech_at + Vector3(30.0, 10.0, 30.0), mech_at, 3)


## A generated Standard monster of the given body plan.
func _seed_for(style: int) -> int:
	for s: int in range(1, 4000):
		if MonsterGenerator.generate(s, 0).plan == style:
			return s
	return 1


func _load(p_seed: int, light: Array) -> void:
	if arena:
		arena.queue_free()
		await frames(2)
	RunRng.start(p_seed)
	WeatherManager.set_plan(StringName(str(light[1])), StringName(str(light[2])), StringName(str(light[3])))
	arena = (load(ARENA) as PackedScene).instantiate() as Arena
	arena.play_intro = false
	arena.monster_stats = MonsterGenerator.generate(p_seed, 0)
	add_child(arena)
	await frames(2)
	GameState.god_mode = true
	cam = Camera3D.new()
	cam.far = 4000.0
	arena.add_child(cam)
	cam.make_current()


func shot(label: String, from: Vector3, at: Vector3, wait_frames: int = 6) -> void:
	cam.look_at_from_position(from, at)
	await frames(wait_frames)
	await _save(label)


func _save(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		check(false, "no image for %s (run with the real renderer)" % label)
		return
	img.save_png(out.path_join(label + ".png"))


func frames(n: int) -> void:
	for k: int in n:
		await get_tree().process_frame


static func _bounds(n: Node) -> AABB:
	var box := AABB()
	var first: bool = true
	for v: Node in n.find_children("*", "VisualInstance3D", true, false):
		var vi := v as VisualInstance3D
		if not vi.is_visible_in_tree() or not (vi is MeshInstance3D):
			continue
		var b: AABB = vi.global_transform * vi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## The first hitbox of `n`.
## A damage hitbox of `n`, its torso's if it has one (a mech: oil sprays there).
static func _hitbox(n: Node) -> Area3D:
	var any: Area3D = null
	for a: Node in n.find_children("*", "Area3D", true, false):
		if a.has_meta(&"damage_target"):
			if a.get_meta(&"component", &"") == &"torso":
				return a as Area3D
			any = a as Area3D if any == null else any
	return any
