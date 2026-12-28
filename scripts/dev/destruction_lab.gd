class_name DestructionLab
extends Node3D
## Dev tool scene (spec v2.8 3.7): one building on a square, to break. Keys 1
## to 4 give it a tier of damage, R puts up the next kind of building, and the
## label shows what came off it. With arguments it breaks and films itself:
## `-- kind=<archetype id> do=<s>:<what>,… [film=<from s>:<step s>:<to s>]
## [out=<png prefix>] [cam=x:y:z:tx:ty:tz] [seed=<n>] [floors=<n>]
## [cells=<nx>:<nz>] [time=<time of day>] [fast=1: draws only round the
## pictures, so that its dust stays young] [bare=1: no fire, smoke or dust]`; what = t0 | t1 | t2 | t3 (a tier),
## hit:<damage>:<radius>:<across -1..1>:<height 0..1> (on its front) or
## base:<share> (its ground columns from the left on). It ends with the
## metrics of the spec's validators, headless too. `kaiju=<seed>` or `mech=1`
## [walk=<x>:<z>:<to x>:<to z>] sends one through it, the mech seen from its seat.
## `next=<kind>:<x>:<z>:<floors>:<nx>:<nz>[,…]` puts up others round it.

const KINDS: Array[String] = ["residential", "tower_glass", "tower_stone", "tower_fins", "house", "cottage", "office", "warehouse", "highway", "shed", "stack", "tank", "landmark"]
const TIERS: Dictionary = {
	"t0": ["hit:70:6:-0.3:0.4", "hit:70:6:0.2:0.45", "hit:70:6:0.5:0.3"],
	"t1": ["hit:108:9.8:-0.25:0.45", "hit:108:9.8:0.35:0.35"],
	"t2": ["hit:1600:18:0.1:0.4"],
	"t3": ["base:0.7"],
}

var city := City.new()
var building: Building = null
var stages: Array[String] = []  ## "<stage> <s>" of its collapse
var fell: Vector2 = Vector2(INF, 0.0)  ## s its first piece let go, s the last one landed
var bare: bool = false
var _t: float = 0.0
var _kind: int = 0
var _label := Label.new()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	if args.has("time"):
		WeatherManager.set_plan(&"clear", &"summer", StringName(str(args["time"])))
	var env: Dictionary = EnvironmentBuilder.build(self)
	if args.has("time"):
		var view := WeatherView.new()
		add_child(view)
		view.setup(env, null)
	_ground()
	add_child(city)
	city.build_streamed(null, 1)
	city.set_physics_process(true)
	GameState.city = city
	var cam := Camera3D.new()
	cam.name = "Outside"
	cam.far = 3000.0
	cam.cull_mask &= ~Layers.RENDER_CABIN
	cam.fov = 60.0
	add_child(cam)
	cam.make_current()
	var layer := CanvasLayer.new()
	layer.add_child(_label)
	add_child(layer)
	_kind = maxi(KINDS.find(str(args.get("kind", "residential"))), 0)
	put_up(int(args.get("seed", 5)), int(args.get("floors", 0)), str(args.get("cells", "")))
	for other: String in str(args.get("next", "")).split(",", false):
		var o: PackedStringArray = other.split(":")
		_build(o[0], Vector3(float(o[1]), 0.0, float(o[2])), Vector3i(int(o[4]), int(o[3]), int(o[5])), 7)
	var h: float = building.height()
	cam.look_at_from_position(Vector3(h * 0.45 + 14.0, h * 0.35 + 6.0, h * 0.95 + 42.0), Vector3(0.0, h * 0.45, 0.0))
	if args.has("cam"):
		var c: PackedFloat64Array = str(args["cam"]).split_floats(":")
		cam.look_at_from_position(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]))
	if args.has("kaiju") or args.has("mech"):
		_send(args, str(args.get("walk", "0:-90:0:200")).split_floats(":"))
	if args.has("do") or args.has("film"):
		_run.call_deferred(args)


## Someone sets out to walk through the building.
func _send(args: Dictionary, w: PackedFloat64Array) -> void:
	GameState.reset_fight()
	GameState.flow = GameState.Flow.INTRO
	GameState.god_mode = true
	GameState.projectiles = ProjectileManager.new()
	add_child(GameState.projectiles)
	var from := Vector3(w[0], 0.5, w[1])
	var to := Vector3(w[2], 0.0, w[3])
	var mech := (load("res://scenes/mech/mech.tscn") as PackedScene).instantiate() as Mech  # a kaiju looks at one
	mech.position = from if args.has("mech") else to
	add_child(mech)
	GameState.mech = mech
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	mech.legs_heading = Arena.facing(from, to)
	mech.torso.halt()
	if args.has("mech"):
		mech.input.move = float(str(args["mech"]))  # mech=0 stands and looks
		mech.rig.find_children("*", "Camera3D", true, false).map(func(c: Camera3D) -> void: c.make_current())
		return
	var monster := Monster.new()
	monster.stats = MonsterGenerator.generate(int(str(args["kaiju"])), 1)
	monster.position = from
	monster.rotation.y = Arena.facing(from, to)
	add_child(monster)
	GameState.monster = monster
	(find_child("Outside", false, false) as Camera3D).make_current()
	monster.ai.walk_target = to


func _ground() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1200.0, 1200.0)
	mi.mesh = plane
	mi.material_override = MeshUtil.pbr_mat("worn_asphalt", Color.WHITE, 0.9, 0.0, 0.12, true, false)
	body.add_child(mi)
	add_child(body)


## Puts up a building of the kind that is on; 0 floors: what its archetype asks for.
func put_up(sd: int, floors: int = 0, cells: String = "") -> void:
	if building:
		city.leave(building)
		building.queue_free()
	_rng.seed = sd
	stages.clear()
	fell = Vector2(INF, 0.0)
	_t = 0.0
	var arch := load("res://data/city/building_archetype_%s.tres" % KINDS[_kind]) as BuildingArchetype
	var n := Vector2i(arch.footprint_min, arch.footprint_min + (1 if arch.footprint_max > arch.footprint_min else 0))
	if arch.kind == BuildingArchetype.Kind.ELEVATED:
		n = Vector2i(16, arch.footprint_min)
	if cells != "":
		n = Vector2i(int(cells.get_slice(":", 0)), int(cells.get_slice(":", 1)))
	building = _build(KINDS[_kind], Vector3.ZERO, Vector3i(n.x, floors if floors > 0 else floori((arch.floors_min + arch.floors_max) * 0.5), n.y), sd)


func _build(kind: String, at: Vector3, n: Vector3i, sd: int) -> Building:
	var b := Building.new()
	city.add_child(b)
	b.setup({"archetype": load("res://data/city/building_archetype_%s.tres" % kind), "pos": at, "nx": n.x, "nz": n.z, "seed": sd, "rot": 0.0, "ny": n.y}, city.layout, city)
	city.join(b)
	return b


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode >= KEY_1 and k.keycode <= KEY_4:
		act("t%d" % (k.keycode - KEY_1))
	elif k.keycode == KEY_R:
		_kind = (_kind + 1) % KINDS.size()
		put_up(_rng.randi())


## One of the things listed at the top.
func act(what: String) -> void:
	if TIERS.has(what):
		for w: String in TIERS[what]:
			act(w)
		return
	var p: PackedStringArray = what.split(":")
	var size: Vector2 = building.footprint_size()
	if p[0] == "hit":
		var at := Vector3(size.x * 0.5 * float(p[3]), building.height() * float(p[4]), size.y * 0.5)
		var info := DamageInfo.make(float(p[1]), DamageInfo.Type.EXPLOSIVE, at, Vector3.FORWARD, self)
		info.splash = float(p[2])
		Combat.explode(get_world_3d().direct_space_state, at, float(p[2]), info, Layers.BUILDINGS | Layers.LOW_BUILDINGS)
		if not bare:
			VfxManager.spawn(&"explosion", at, Vector3.BACK, clampf(float(p[2]) / 8.0, 0.6, 3.0))
	elif p[0] == "base":
		for c: int in building.stress.columns():
			var q: Vector3 = building.grid.center(c)
			if building.grid.coords(c).y < 2 and q.x < size.x * (float(p[1]) - 0.5):
				building.take_hit(DamageInfo.make(1.0e6, DamageInfo.Type.EXPLOSIVE, building.to_global(q), Vector3.ZERO, self), null)


func _physics_process(delta: float) -> void:
	_t += delta
	if bare:
		for c: Node in VfxManager.get_children():
			if c is Node3D:
				(c as Node3D).hide()
	var stage: StringName = building.collapse_stage
	if stage != &"" and (stages.is_empty() or stages[-1].get_slice(" ", 0) != stage):
		stages.append("%s %.2f" % [stage, _t])
	if building.is_busy():
		fell = Vector2(minf(fell.x, _t), _t)
	_label.text = "%s\n%s" % [building.debug_line(), " | ".join(stages)]


## What lies about and flies: how many pieces, their longest sides (m).
func pieces() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i: int in city.debris._order:
		var s: Vector3 = (city.debris._bodies[i].get_child(1) as Node3D).scale
		out.append(maxf(s.x, maxf(s.y, s.z)))
	for c: DebrisRegistry.Cell in city.debris.registry.cells.values():
		for a: PackedFloat32Array in c.arrays():
			for o: int in range(0, a.size(), DebrisRegistry.STRIDE):
				out.append(sqrt(maxf(a[o] ** 2 + a[o + 4] ** 2 + a[o + 8] ** 2, maxf(a[o + 1] ** 2 + a[o + 5] ** 2 + a[o + 9] ** 2, a[o + 2] ** 2 + a[o + 6] ** 2 + a[o + 10] ** 2))))
	return out


func report() -> String:
	var long: PackedFloat32Array = pieces()
	long.sort()
	var bins: Array[int] = [0, 0, 0, 0, 0, 0]
	for l: float in long:
		bins[clampi(floori(log(maxf(l, 0.01) / 0.3) / log(2.0)) + 1, 0, 5)] += 1
	var others: String = ""
	for b: Building in city.buildings:
		if b != building:
			others += "\nbeside: " + b.debug_line()
	return "%s  %.0f m\nstages %s\nfall %.1f s (from %.2f to %.2f)\npieces %d, median %.2f m, longest %.2f m; <.3 .6 1.2 2.4 4.8 more: %s" % [
		building.debug_line(), building.height(), " | ".join(stages), fell.y - fell.x if fell.x < INF else 0.0, minf(fell.x, 999.0), fell.y,
		long.size(), long[floori(long.size() * 0.5)] if not long.is_empty() else 0.0, long[-1] if not long.is_empty() else 0.0, bins] + others


func _run(args: Dictionary) -> void:
	_label.visible = false
	bare = args.has("bare")
	for i: int in 4:
		await get_tree().process_frame
	_t = 0.0
	var todo: Array[Array] = []
	for d: String in str(args.get("do", "")).split(",", false):
		todo.append([float(d.get_slice(":", 0)), d.substr(d.find(":") + 1)])
	var film: PackedFloat64Array = str(args.get("film", "0:1:12")).split_floats(":")
	var next: float = film[0]
	var k: int = 0
	while _t <= film[2]:
		RenderingServer.render_loop_enabled = not args.has("fast") or _t >= next - 0.15
		for d: Array in todo.duplicate():
			if _t >= float(d[0]):
				todo.erase(d)
				act(str(d[1]))
		if _t >= next:
			next += film[1]
			if args.has("out") and DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_%03d.png" % [args["out"], k])
			k += 1
		await get_tree().process_frame
	print(report())
	get_tree().quit()
