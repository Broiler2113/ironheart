class_name BloodLab
extends Node3D
## Dev tool scene (spec v2.9 9): a street corner to shed blood on. Keys 1 to 9
## let off each BloodEmissionProfile from the hanging wound, W opens a wound
## there that bleeds by BloodModel, C cleans up, and the label shows where all
## of it went (it must add up) and what following it costs. With arguments it
## films itself: `-- shoot=<id>[:<scale>],… at=<s>,… out=<png prefix>
## [cam=x:y:z:tx:ty:tz] [from=x:y:z] [way=x:y:z] [wind=x:z] [wound=<area>]`.

const WALL: float = -14.0  ## m: where the house front stands

var from := Vector3(0.0, 14.0, 4.0)
var way := Vector3(0.0, 0.35, -1.0)
var _label := Label.new()
var _supply: BloodModel = null
var _hook := Node3D.new()


func _ready() -> void:
	EnvironmentBuilder.build(self)
	_block(Vector3(200.0, 2.0, 200.0), Vector3(0.0, -1.0, 0.0), "worn_asphalt", 6.0)
	_block(Vector3(40.0, 0.4, 9.0), Vector3(0.0, 0.2, WALL + 4.5), "hangar_concrete_floor", 4.0)
	_block(Vector3(16.0, 24.0, 8.0), Vector3(-8.0, 12.0, WALL - 4.0), "factory_brick", 4.0)
	_block(Vector3(16.0, 11.0, 8.0), Vector3(8.0, 5.5, WALL - 4.0), "hangar_concrete_floor", 5.0)
	for y: float in [6.0, 12.0, 18.0] as Array[float]:  # ledges, for it to drip from
		_block(Vector3(15.0, 0.4, 0.8), Vector3(-8.0, y, WALL + 0.4), "hangar_concrete_floor", 4.0)
	var ramp: Node3D = _block(Vector3(8.0, 0.5, 9.0), Vector3(12.0, 1.6, 2.0), "hangar_concrete_floor", 4.0)
	ramp.rotation.z = deg_to_rad(20.0)
	add_child(_hook)
	var cam := Camera3D.new()
	cam.far = 1000.0
	cam.fov = 60.0
	add_child(cam)
	cam.look_at_from_position(Vector3(14.0, 9.0, 22.0), Vector3(-2.0, 6.0, WALL))
	cam.make_current()
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	if args.has("shoot"):
		_film.call_deferred(args, cam)


func _block(size: Vector3, at: Vector3, tex: String, metres: float) -> Node3D:
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var m := StandardMaterial3D.new()
	var dir: String = "res://assets/textures/materials/" + tex
	m.albedo_texture = load(dir + "_albedo.jpg") as Texture2D
	m.normal_enabled = true
	m.normal_texture = load(dir + "_normal.jpg") as Texture2D
	m.roughness = 0.85
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / metres
	mi.material_override = m
	body.add_child(mi)
	body.position = at
	add_child(body)
	return body


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var i: int = k.keycode - KEY_1
	if i >= 0 and i < BloodEmissionProfile.IDS.size():
		VfxManager.spray(BloodEmissionProfile.IDS[i], from, way, 1.5)
	elif k.keycode == KEY_W:
		wound(6.0)
	elif k.keycode == KEY_C:
		VfxManager.clear()


## A wound of `area` m2 on a body of a big kaiju's size.
func wound(area: float) -> void:
	if _supply == null:
		_supply = BloodModel.new(load("res://data/monster/monster_stats.tres") as MonsterStats)
	_hook.position = from
	_supply.open(&"core", _hook, from, way, area)


func _process(delta: float) -> void:
	if _supply:
		var jet: BloodEmissionProfile = BloodEmissionProfile.get_profile(&"arterial")
		for e: Array in _supply.tick(delta):
			var hard: float = e[2]
			VfxManager.squirt(from, way.normalized() * jet.speed() * sqrt(1.6 * hard), float(e[1]), jet.stray * (0.4 + hard), jet.leave)
	_label.text = balance()


## Where the blood is, and how much of what was poured is missing.
static func balance() -> String:
	var g: BloodGouts = VfxManager.gouts
	var f: BloodFlow = VfxManager.flow
	var there: float = g.airborne + g.on_mech + g.lost + f.landed + f.running + f.pooled
	return "poured %.3f m3 = air %.3f + dry %.3f + running %.3f + pools %.3f + mech %.3f + off the map %.3f (missing %.4f %%)\n%d parcels, %d rivulets, %d marks" % [
		g.poured, g.airborne, f.landed, f.running, f.pooled, g.on_mech, g.lost, 100.0 * (g.poured - there) / maxf(g.poured, 0.001), g.alive(), f.rivulets(), VfxManager.blood.count()]


func _vec(s: String) -> Vector3:
	var p: PackedStringArray = s.split(":")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _film(args: Dictionary, cam: Camera3D) -> void:
	if args.has("from"):
		from = _vec(str(args["from"]))
	if args.has("way"):
		way = _vec(str(args["way"]))
	if args.has("cam"):
		var c: PackedStringArray = str(args["cam"]).split(":")
		cam.look_at_from_position(_vec(":".join(c.slice(0, 3))), _vec(":".join(c.slice(3))))
	if args.has("wind"):
		WeatherManager.wind = Vector2(float(str(args["wind"]).get_slice(":", 0)), float(str(args["wind"]).get_slice(":", 1)))
	_label.visible = false
	for i: int in 3:
		await RenderingServer.frame_post_draw
	for s: String in str(args["shoot"]).split(",", false):
		VfxManager.spray(StringName(s.get_slice(":", 0)), from, way, float(s.get_slice(":", 1)) if s.contains(":") else 1.5)
	if args.has("wound"):
		wound(float(args["wound"]))
	var t: float = 0.0
	var k: int = 0
	for at: String in str(args["at"]).split(","):
		while t < float(at):
			await get_tree().process_frame
			t += get_process_delta_time()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%d.png" % [args["out"], k])
		print("%.2f s: %s" % [t, balance()])
		k += 1
	get_tree().quit()
