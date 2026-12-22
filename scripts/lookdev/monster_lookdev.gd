extends Node3D
## Spec v2.2 4.5 look-dev scene for MasterOrganic: one generated monster
## under lighting presets (day, dusk backlight, night over a burning city,
## storm rain, overcast haze) on a ground plane, with a turntable camera.
## Keys: 1-5 presets, Left/Right turn, Up/Down distance.
## Capture: tools/capture.sh res://scenes/lookdev/monster_lookdev.tscn
##   user://x.png 90 "preset:dusk,size:0,plan:biped,angle:30,dist:1.6" (size before plan)

const PRESETS: Dictionary = {
	&"day": {"sky": "sky.hdri.day", "sky_energy": 1.0, "sun": Color(1.0, 0.97, 0.92), "sun_energy": 1.5,
		"sun_angle": Vector2(-48.0, 30.0), "fog": 0.0006, "fog_color": Color(0.62, 0.68, 0.76), "wet": 0.0, "fire": 0.0},
	&"dusk": {"sky": "sky.hdri.dusk", "sky_energy": 0.8, "sun": Color(1.0, 0.62, 0.36), "sun_energy": 2.2,
		"sun_angle": Vector2(-7.0, 180.0), "fog": 0.0012, "fog_color": Color(0.75, 0.5, 0.36), "wet": 0.0, "fire": 0.0},
	&"night_fire": {"sky": "sky.hdri.night", "sky_energy": 0.35, "sun": Color(0.55, 0.62, 0.85), "sun_energy": 0.25,
		"sun_angle": Vector2(-35.0, -60.0), "fog": 0.0015, "fog_color": Color(0.12, 0.07, 0.05), "wet": 0.0, "fire": 1.0},
	&"storm": {"sky": "sky.hdri.storm", "sky_energy": 0.55, "sun": Color(0.8, 0.84, 0.9), "sun_energy": 0.6,
		"sun_angle": Vector2(-60.0, 20.0), "fog": 0.0025, "fog_color": Color(0.34, 0.37, 0.4), "wet": 1.0, "fire": 0.0},
	&"overcast": {"sky": "sky.hdri.overcast", "sky_energy": 0.9, "sun": Color(0.9, 0.92, 0.95), "sun_energy": 0.7,
		"sun_angle": Vector2(-65.0, 60.0), "fog": 0.003, "fog_color": Color(0.6, 0.62, 0.64), "wet": 0.25, "fire": 0.0},
}

var preset: StringName = &"day"
var angle: float = 30.0  ## camera around the monster, degrees from its front
var dist: float = 1.6  ## camera distance in body heights
var focus: String = ""  ## "" = the whole body, else a body node: head, torso, pelvis
var hue: float = -1.0  ## skin hue override (picks the hide too), -1 = the seed's
var monster_seed: int = 4100
var size_class: int = 0
var body: MonsterBody = null
var mech: String = ""  ## "" = the monster, else the player's mech in this paint ("1" default, or hex)
var mech_body: MechBody = null
var _setup: String = ""


## The value of token `key` in the capture setup ("" if absent).
func setup_value(key: String) -> String:
	for tok: String in _setup.split(","):
		if tok.get_slice(":", 0) == key:
			return tok.get_slice(":", 1)
	return ""
var _env: Environment
var _sun: DirectionalLight3D
var _cam: Camera3D
var _stats: MonsterStats
var _fires: Array[OmniLight3D] = []
var _box := AABB()


func _ready() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = Sky.new()
	_env.sky.sky_material = PanoramaSkyMaterial.new()
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.fog_enabled = true
	_env.fog_aerial_perspective = 0.6
	_env.ssao_enabled = true
	_env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 600.0
	add_child(_sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1200.0, 1200.0)
	ground.mesh = plane
	ground.material_override = MeshUtil.pbr_mat("worn_asphalt", Color(0.8, 0.8, 0.8), 0.9, 0.0, 0.05)
	add_child(ground)
	for i: int in 5:
		var f := OmniLight3D.new()
		f.light_color = MonsterBody.FIRE_GLOW
		f.omni_range = 70.0
		f.position = Vector3(cos(i * 1.3) * 40.0, 3.0, sin(i * 1.3) * 40.0 - 10.0)
		add_child(f)
		_fires.append(f)
	_cam = Camera3D.new()
	_cam.far = 4000.0
	add_child(_cam)
	_cam.make_current()
	_build()
	_apply()


## "preset:dusk,size:0,plan:biped,angle:30,dist:1.6" (or seed:4100); also
## jaw:1, wound:0.6 (every part), core:1 (ribs open), sever:left_arm,
## walk:2.4 (seconds walked from a stand; the camera follows), swipe:1.2
## (seconds into a claw swipe: telegraph, strike on the hit frame, recovery),
## hit:0.15 (seconds after a hit on the head from the camera), focus:head (frame the head; dist still in body heights),
## hue:0.3 (skin hue; under 0.45 a biped wears hide_scaled, else hide_volcanic),
## fly:1 (a flyer's wings spread); mech:1 (the mech instead, or mech:c04030 painted),
## punch:1 (its right arm thrown), pitch:-0.3, twist:0.6 (torso yaw), marks:1,
## arms:gauss+plasma (its weapons), mods:radar_suite+jump_pack (modules in their slots), wreck:1.
func debug_capture_setup(setup: String) -> void:
	_setup = setup
	var extra: Array[String] = []
	for tok: String in setup.split(","):
		var k: String = tok.get_slice(":", 0)
		var v: String = tok.get_slice(":", 1)
		match k:
			"preset":
				preset = StringName(v)
			"seed":
				monster_seed = v.to_int()
			"plan":  # the first seed from 4100 with this body plan
				var style: int = BodyPlan.Style.keys().find(v.to_upper())
				monster_seed = 4100
				while MonsterGenerator.generate(monster_seed, size_class).plan != style and monster_seed < 4400:
					monster_seed += 1
			"size":
				size_class = v.to_int()
			"angle":
				angle = v.to_float()
			"dist":
				dist = v.to_float()
			"focus":
				focus = v
			"hue":
				hue = v.to_float()
			"mech":
				mech = v
			"jaw", "wound", "core", "sever", "walk", "swipe", "hit", "fly", "fx":
				extra.append(tok)
	_build()
	if mech_body != null:
		var arm: Vector3 = Vector3.ZERO  # punch, pitch, twist
		for tok: String in setup.split(","):
			var i: int = ["punch", "pitch", "twist"].find(tok.get_slice(":", 0))
			if i >= 0:
				arm[i] = tok.get_slice(":", 1).to_float()
		mech_body.pose(0.0, arm.z, arm.y, 0.0, 0.0)
		mech_body.pose_arms(0.0, arm.x, 0.0)
		if setup.contains("marks"):  # a dozen hits of every kind on each part, shot from the camera's side
			var r := RandomNumberGenerator.new()
			var from := Vector3(sin(deg_to_rad(angle)), 0.3, -cos(deg_to_rad(angle))).normalized()
			for c: StringName in mech_body.plates:
				var m := DamageMarks.new()
				var mi: MeshInstance3D = mech_body.plates[c]
				var box: AABB = mi.mesh.get_aabb()
				for i: int in 12:
					var at: Vector3 = mi.global_transform * (box.position + box.size * Vector3(r.randf(), r.randf(), r.randf()))
					m.add(mech_body.plate_point(c, at, -from), r.randf_range(0.6, 1.6), r.randf_range(0.05, 0.3), i % 4)
				mech_body.show_marks(c, m)
		_apply()
		return
	for tok: String in extra:
		var v: String = tok.get_slice(":", 1)
		match tok.get_slice(":", 0):
			"jaw":
				body.jaw_open = v.to_float()
			"wound":
				for id: StringName in MonsterBody.PARTS:
					body.set_wound(id, v.to_float())
			"core":
				body.set_core_exposure(1.0, true)
				for i: int in 30:
					body.pose(0.1, 0.0, Vector3.INF, 0.0, 0.0, 0.0)
			"sever":
				body.sever(StringName(v), self, Vector3.ZERO).freeze = true
			"walk":  # eases up to walk speed along -Z, as the AI does
				var top: float = _stats.walk_speed
				var ramp: float = body.motion.ramp_time(body.global_basis.get_scale().y, false)
				for f: int in roundi(v.to_float() * 60.0):
					var vel := Vector3(0.0, 0.0, -minf(top, top * float(f) / 60.0 / ramp))
					body.global_position += vel / 60.0
					body.walk(1.0 / 60.0, vel)
					body.pose(1.0 / 60.0, vel.length() / top, Vector3.INF, 0.0, 0.0, 0.0)
			"swipe":
				_swipe(v.to_float())
			"hit":  # a heavy hit on the head from the camera's side
				var from := Vector3(sin(deg_to_rad(angle)), 0.0, -cos(deg_to_rad(angle)))
				body.apply_joint_kick(&"head", -from, 1.0)
				for f: int in roundi(v.to_float() * 60.0):
					body.pose(1.0 / 60.0, 0.0, Vector3.INF, 0.0, 0.0, 0.0)
			"fx":  # an effect from the chest at scale 3, toward the camera
				VfxManager.spawn(StringName(v), (body.aim_nodes[&"core"] as Node3D).global_position, Vector3(0.3, 0.6, 1.0).normalized(), 3.0)
			"fly":  # wings spread (0..1); the camera frames it where it stands
				body.flap = v.to_float()
				body.pose(0.0, 0.0, Vector3.INF, 0.0, 0.0, 0.0)
	if extra.any(func(t: String) -> bool: return t.begins_with("jaw")):
		body.pose(0.0, 0.0, Vector3.INF, 0.0, 0.0, 0.0)
	_apply()


## `claw_swipe` with the left arm, posed as `MonsterAI._pose` does (rest,
## windup and strike blended by `AttackMotion`), `t` seconds in.
func _swipe(t: float) -> void:
	var a: AttackStats = load("res://data/monster/attacks/claw_swipe.tres") as AttackStats
	for f: int in roundi(t * 60.0) + 1:
		var at: float = float(f) / 60.0
		var state: int = MonsterBrain.State.TELEGRAPH
		var st: float = at
		if at >= a.windup + a.active:
			state = MonsterBrain.State.RECOVER
			st = at - a.windup - a.active
		elif at >= a.windup:
			state = MonsterBrain.State.ATTACK
			st = at - a.windup
		var w: Vector2 = AttackMotion.weights(state, st, a.windup, a.active, a.recovery)
		var k: float = clampf(st / a.active, 0.0, 1.0) if state == MonsterBrain.State.ATTACK else (1.0 if state == MonsterBrain.State.RECOVER else 0.0)
		body.act_target.fill(0.0)
		body.act_target[MonsterBody.Act.RAISE_L] = w.x * 1.0 + w.y * 0.6
		body.act_target[MonsterBody.Act.SWEEP_L] = w.x * -1.0 + w.y * lerpf(-1.0, 1.0, smoothstep(0.0, 1.0, k))
		body.act_target[MonsterBody.Act.LUNGE] = w.y * 0.3
		body.act_snap = true
		body.pose(1.0 / 60.0, 0.0, Vector3.INF, 0.0, 0.0, 0.0)


func _build() -> void:
	if body != null:
		body.queue_free()
	if mech != "":
		mech_body = MechBody.new()
		if mech.is_valid_html_color():
			mech_body.paint = Color.html(mech)
		add_child(mech_body)
		mech_body.build()
		var arms: PackedStringArray = (setup_value("arms") if setup_value("arms") != "" else "rotary+autocannon").split("+")
		for i: int in 2:
			mech_body.mount_weapon(-1 if i == 0 else 1, load("res://data/mech/weapon_stats_%s.tres" % arms[i]) as WeaponStats)
		var l := Loadout.new()
		for id: String in setup_value("mods").split("+", false):
			var m := ModuleInstance.make(StringName(id))
			for slot: StringName in Loadout.SLOTS:
				if l.fits(slot, m) and l.get_module(slot) == null:
					l.equip(slot, m)
					break
		mech_body.show_modules(l)
		if setup_value("wreck") != "":
			mech_body.burn_out()
		_frame(mech_body)
		return
	body = MonsterBody.new()
	add_child(body)
	_stats = MonsterGenerator.generate(monster_seed, size_class)
	if hue >= 0.0:
		_stats.skin_hue = hue
	body.build(self, _stats)
	_frame(body)


func _frame(subject: Node3D) -> void:
	_box = AABB()
	for n: Node in subject.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var b: AABB = mi.global_transform * mi.get_aabb()
		_box = b if _box.size == Vector3.ZERO else _box.merge(b)


func _apply() -> void:
	var p: Dictionary = PRESETS.get(preset, PRESETS[&"day"])
	var path: String = ContentRegistry.resolve_path(String(p["sky"]))
	(_env.sky.sky_material as PanoramaSkyMaterial).panorama = load(path) as Texture2D
	(_env.sky.sky_material as PanoramaSkyMaterial).energy_multiplier = float(p["sky_energy"])
	_env.fog_density = float(p["fog"])
	_env.fog_light_color = p["fog_color"]
	var sa: Vector2 = p["sun_angle"]
	_sun.rotation_degrees = Vector3(sa.x, sa.y, 0.0)
	_sun.light_color = p["sun"]
	_sun.light_energy = float(p["sun_energy"])
	var fire: float = float(p["fire"])
	for f: OmniLight3D in _fires:
		f.light_energy = 6.0 * fire
		f.visible = fire > 0.0
	RenderingServer.global_shader_parameter_set(&"weather_wetness", float(p["wet"]))
	RenderingServer.global_shader_parameter_set(&"monster_under_glow",
		Vector4(MonsterBody.FIRE_GLOW.r, MonsterBody.FIRE_GLOW.g, MonsterBody.FIRE_GLOW.b, fire))
	var h: float = maxf(_box.size.y, 10.0)
	var subject: Node3D = body
	if mech_body != null:
		subject = mech_body
	var c: Vector3 = _box.get_center() + subject.global_position if focus == "" else (subject.get(focus) as Node3D).global_position
	var dir := Vector3(sin(deg_to_rad(angle)), 0.0, -cos(deg_to_rad(angle)))
	_cam.look_at_from_position(c + dir * h * dist + Vector3.UP * h * 0.1 * minf(dist, 1.5), c)


func _unhandled_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed:
		return
	var keys: Array = PRESETS.keys()
	if k.keycode >= KEY_1 and k.keycode < KEY_1 + keys.size():
		preset = keys[k.keycode - KEY_1]
	elif k.keycode == KEY_LEFT:
		angle -= 15.0
	elif k.keycode == KEY_RIGHT:
		angle += 15.0
	elif k.keycode == KEY_UP:
		dist = maxf(dist - 0.2, 0.4)
	elif k.keycode == KEY_DOWN:
		dist += 0.2
	_apply()
