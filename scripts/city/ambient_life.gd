class_name AmbientLife
extends Node3D
## Spec v2.3 4.4: the streets' traffic and crowds. AmbientSim decides what
## they do on a worker thread, a step for every frame, and the worker writes
## what changed into the buffers of four MultiMeshes: cars and people, near by
## (whole, with shadows) and far off (their coarsest level of detail). The
## main thread only tells it what there is to run from, answers what needs
## the physics space (who finds a house to hide in), sends the buffers up and
## plays what is heard and seen of it near by. The shaders move everybody from
## leg to leg. What it leaves lying is StreetRemains'.
##
## The quality tier sets how many there are, `density` (the governor's
## AMBIENT knob, set by the arena) how many of them are about.

const CIVILIAN: String = "res://assets/models/ambient/civilian.glb"
const POSES: PackedStringArray = ["walk_0", "walk_1", "walk_2", "walk_3", "run_0", "run_1", "run_2", "run_3", "down",
	"fall_0", "fall_1", "fall_2", "fall_3", "crouch", "wave_0", "wave_1", "kneel"]
const CRACKS: String = "res://assets/textures/vfx/glass_cracks.png"
const MAX_STEP: float = 0.1  ## a long frame (loading, a hitch) slows the streets, not teleports them
const NEAR: float = 120.0  ## m: nearer than this they are drawn whole
const NEAR_ROOM: Array[int] = [384, 1024]  ## cars and people that can be
const CAR_TRIANGLES: Array[int] = [580, 150]  ## a car's near by and far off, at most
const PAINTED: Array[int] = [3, 6, 7]  ## the models of car (prop_car.glb) that are grey, to take a paint
const SKIN_SIZE: int = 256
const NET_HALF: float = 1000.0  ## m: the streets known round the player,
const NET_STALE: float = 400.0  ## found anew this far from their middle
const NARROWEST: float = 5.0  ## m: tracks have no traffic,
const SWEEP: int = 24  ## steps in which everybody's distance is looked at again
const RAYS: int = 6  ## doors looked for a frame
const BLAST_TIME: float = 4.0  ## s a blast frightens
const HEARD: float = 260.0  ## m
const AHEAD: float = 0.1  ## s the streets are worked out before they are drawn: nobody is seen going on for a frame after they hit something


## A MultiMesh and whom it draws.
class Herd:
	var mm: MultiMesh = null
	var node: MultiMeshInstance3D = null
	var data := PackedFloat32Array()
	var who := PackedInt32Array()  ## slot -> agent
	var count: int = 0

	func put(slot: int, row: PackedFloat32Array) -> void:
		for k: int in 12:
			data[slot * 12 + k] = row[k]


static var _styles: ImageTexture = null

var sim := AmbientSim.new()
var remains := StreetRemains.new()
var density: float = 1.0  ## the governor's share of them (0 to 1)
var fleeing_near: int = 0  ## people running within NEAR
var houses: Array[Vector3] = []  ## those whose people run out (Occupants): x, z, how far round them
var hurt: Array[PackedFloat32Array] = []  ## the rows of those maimed by a blast: Occupants has them from here on
var newcomers: Array[Array] = []  ## who jumped out of one and runs on: [place, look]
var herds: Array[Herd] = []  ## near cars, far cars, near people, far people

var _plan: StreetPlan = null
var _clock: float = 0.0  ## the drawn one, AHEAD behind the sim's
var _next: Array[Array] = []  ## legs to be drawn once they begin: [agent, row]
var _task: int = -1
var _net_task: int = -1
var _net: AmbientSim.Net = null  ## made by _net_task
var _blows: Array[Vector4] = []  ## AmbientSim.crush calls to come
var _blasts: Array[Vector4] = []  ## x, z, reach and until when (_clock)
var _herd := PackedByteArray()  ## agent -> 1 + its herd, 0 when it is in none
var _slot := PackedInt32Array()
var _swept: int = 0
var _running: int = 0
var _evacuees: float = 0.0


## `traffic`: the share of the config's cars and people there are at all;
## `at`: where the player is (x, z).
func setup(plan: StreetPlan, cfg: AmbientConfig, p_seed: int, traffic: float = 1.0, paved: bool = true, at := Vector2.ZERO) -> void:
	_plan = plan
	sim.setup(AmbientSim.Net.new(plan, at, NET_HALF, NARROWEST), cfg, p_seed, roundi(cfg.cars * traffic), roundi(cfg.people * traffic), paved, at)
	_herd.resize(sim.count())
	_slot.resize(sim.count())
	remains.name = "Remains"
	add_child(remains)
	var looks: Array[ArrayMesh] = _car_meshes(cfg)
	looks.append_array([_people_mesh(cfg, ""), _people_mesh(cfg, "far_")])
	for k: int in 4:
		var h := Herd.new()
		var all: int = sim.cars if k < 2 else sim.count() - sim.cars
		var room: int = maxi(all if k % 2 == 1 else mini(all, NEAR_ROOM[k >> 1]), 1)
		h.data.resize(room * 12)
		h.who.resize(room)
		h.node = StreetRemains.instances(looks[k], room, AABB(-Vector3.ONE, Vector3.ONE * 2.0))
		h.mm = h.node.multimesh
		if k % 2 == 1:
			h.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if k < 2:
			h.node.layers |= Layers.RENDER_MIRROR
		add_child(h.node)
		herds.append(h)
	for kind: int in 2:  # StreetRemains.Kind.WRECK and BODY
		remains.meshes[kind] = herds[kind * 2].mm.mesh
		remains.far_meshes[kind] = herds[kind * 2 + 1].mm.mesh
	remains.meshes[StreetRemains.Kind.LIMB] = remains.meshes[StreetRemains.Kind.BODY]
	if WeatherManager.time_def().street_light > 0.0:  # the living drive with their lights on
		for k: int in 2:
			herds[k].mm.mesh = _with_lights(herds[k].mm.mesh as ArrayMesh)
	for i: int in sim.count():
		_pack(i, sim.row(i))
	_send()


func _ready() -> void:
	Events.explosion.connect(_on_explosion)
	Events.mech_footstep.connect(func(pos: Vector3, _side: int) -> void: crush(pos, 3.0))
	Events.monster_footstep.connect(func(pos: Vector3, strength: float) -> void: crush(pos, 5.0 + 6.0 * strength))
	Events.monster_landed.connect(func(pos: Vector3) -> void: crush(pos, 30.0))
	Settings.changed.connect(_on_settings_changed)


func _exit_tree() -> void:
	for task: int in [_task, _net_task]:
		if task >= 0:
			WorkerThreadPool.wait_for_task_completion(task)
	_task = -1
	_net_task = -1


func _on_settings_changed() -> void:
	for h: Herd in herds:
		(h.mm.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter(&"gore", VfxManager.gore_scale())


func _on_explosion(pos: Vector3, radius: float, _damage: float) -> void:
	crush(pos, radius, 15.0)
	var p: Vector3 = to_local(pos)
	var alarm := Vector4(p.x, p.z, radius * sim.cfg.blast_radius if sim.cfg else 0.0, _clock + BLAST_TIME)
	for k: int in _blasts.size():  # a salvo is one thing to run from
		if Vector2(_blasts[k].x, _blasts[k].y).distance_to(Vector2(p.x, p.z)) < 30.0:
			_blasts[k] = Vector4(_blasts[k].x, _blasts[k].y, maxf(_blasts[k].z, alarm.z), alarm.w)
			return
	_blasts.append(alarm)


## Crushes who and what is within `radius` of `at` (global) in the next
## step: see AmbientSim.crush.
func crush(at: Vector3, radius: float, push: float = 0.0) -> void:
	var p: Vector3 = to_local(at)
	_blows.append(Vector4(p.x, p.z, radius, push))


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"ambient_life.process", probe_t0)


func _probed_process(delta: float) -> void:
	if sim.count() == 0:
		return
	_clock += minf(delta, MAX_STEP)
	RenderingServer.global_shader_parameter_set(&"ambient_now", _clock)
	RenderingServer.global_shader_parameter_set(&"ambient_time", GameState.shader_time)
	if _task < 0 or WorkerThreadPool.is_task_completed(_task):
		finish()
		_begin(minf(delta, MAX_STEP))
	for h: Herd in herds:
		MotionBlur.stir(h.node)


# --- the worker's step ------------------------------------------------------------------

## Starts the next step, to AHEAD of the drawn moment. What it finds is drawn
## in the next two frames, `frame` s each.
func _begin(frame: float) -> void:
	var eye: Camera3D = get_viewport().get_camera_3d()
	var player: Node3D = eye if eye else GameState.mech
	if is_instance_valid(player):
		var p: Vector3 = to_local(player.global_position)
		sim.centre = Vector2(p.x, p.z)
		sim.view = Vector2(-player.global_basis.z.x, -player.global_basis.z.z).normalized()
	sim.share = density
	sim.dangers = _dangers()
	_doors(_clock + AHEAD - sim.clock)
	_streets()
	var blows: Array[Vector4] = _blows
	_blows = []
	_task = WorkerThreadPool.add_task(_step.bind(_clock + AHEAD - sim.clock, blows, _clock + frame * 2.0), true, "ambient life")


func _step(dt: float, blows: Array[Vector4], drawn: float) -> void:
	for i: int in sim.step(dt, blows):
		_next.append([i, sim.row(i)])
	var early: Array[Array] = []
	for n: Array in _next:
		var row: PackedFloat32Array = n[1]
		if row[6] <= drawn:
			_pack(n[0], row)
		else:
			early.append(n)
	_next = early
	for n: int in ceili(sim.count() / float(SWEEP)):  # whom the player has come nearer to, or left behind
		_swept += 1
		if _swept >= sim.count():
			_swept = 0
			fleeing_near = _running
			_running = 0
		if _herd[_swept] != _herd_of(_swept):
			_pack(_swept, sim.row(_swept))
		if _herd[_swept] == 3 and sim.state[_swept] == AmbientSim.State.FLEEING:
			_running += 1
	remains.take(sim)


## 1 + the herd agent i belongs to now, 0 for none.
func _herd_of(i: int) -> int:
	if sim.state[i] == AmbientSim.State.GONE:
		return 0
	var kind: int = 0 if i < sim.cars else 2
	var near: float = NEAR + (10.0 if _herd[i] == kind + 1 else -10.0)
	if sim.from[i].distance_squared_to(sim.centre) < near * near and (_herd[i] == kind + 1 or herds[kind].count < herds[kind].who.size()):
		return kind + 1
	return kind + 2


## Writes agent i, on the leg `row`, where it is drawn from now on.
func _pack(i: int, row: PackedFloat32Array) -> void:
	var to: int = _herd_of(i)
	if to != _herd[i]:
		if _herd[i] > 0:  # the last one takes its place
			var old: Herd = herds[_herd[i] - 1]
			var hole: int = _slot[i]
			old.count -= 1
			old.who[hole] = old.who[old.count]
			_slot[old.who[hole]] = hole
			for k: int in 12:
				old.data[hole * 12 + k] = old.data[old.count * 12 + k]
		_herd[i] = to
		if to > 0:
			var new: Herd = herds[to - 1]
			_slot[i] = new.count
			new.who[new.count] = i
			new.count += 1
	if to > 0:
		herds[to - 1].put(_slot[i], row)


# --- between two steps ------------------------------------------------------------------

## Waits for the step under way, if there is one, and shows what came of it.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_send()
	remains.send(8)
	remains.pour(_clock)
	_tell()


func _send() -> void:
	for h: Herd in herds:
		MotionBlur.fill(h.mm, h.data)
		h.mm.visible_instance_count = h.count
		var reach: float = sim.cfg.reach + 60.0
		var box := AABB(Vector3(sim.centre.x - reach, -1.0, sim.centre.y - reach), Vector3(reach * 2.0, 5.0, reach * 2.0))
		if not h.node.custom_aabb.is_equal_approx(box):
			h.node.custom_aabb = box


## What there is to run from: x, z and how far off it frightens.
func _dangers() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var beast: Variant = GameState.monster  # it may have been freed
	if is_instance_valid(beast) and beast.is_inside_tree() and not beast.get(&"dead"):
		out.append(_danger(beast as Node3D, sim.cfg.flee_radius))
	for m: Variant in GameState.enemy_mechs + [GameState.mech]:
		if is_instance_valid(m) and m.is_inside_tree():
			out.append(_danger(m as Node3D, sim.cfg.mech_radius))
	_blasts = _blasts.filter(func(b: Vector4) -> bool: return b.w > _clock)
	for b: Vector4 in _blasts:
		out.append(Vector3(b.x, b.y, b.z))
	return out


func _danger(what: Node3D, reach: float) -> Vector3:
	var p: Vector3 = to_local(what.global_position)
	return Vector3(p.x, p.z, reach)


## Finds those who want to hide a house, and lets others run out of the
## houses round what there is to run from.
func _doors(dt: float) -> void:
	var rays: int = RAYS
	while rays > 0 and not sim.wants.is_empty():
		var i: int = sim.wants.pop_back()
		if sim.state[i] != AmbientSim.State.FLEEING or sim.after[i] != AmbientSim.Then.GO_ON or not sim.net.roads.has(sim.road[i]):
			continue
		var r: StreetPlan.Street = sim.net.roads[sim.road[i]].street
		var p: Vector2 = sim.spot(i, sim.clock)
		var way: Vector2 = r.side * (1.0 if p.dot(r.side) > r.at else -1.0)
		var wall: float = _wall(p, way)
		if wall < INF:
			sim.hide(i, way, wall)
		rays -= 1
	if sim.wants.size() > 200:
		sim.wants.clear()
	for n: Array in newcomers:
		sim.join(n[0] as Vector2, float(n[1]))
	newcomers.clear()
	var from: Array[Vector3] = houses.duplicate()
	if not sim.dangers.is_empty() and sim.dangers[0].z >= sim.cfg.flee_radius * 0.99:
		from.append_array([sim.dangers[0], sim.dangers[0]])
	if from.is_empty():
		return
	_evacuees = minf(_evacuees + dt * sim.cfg.evacuees, 4.0)
	while rays > 0 and _evacuees >= 1.0:
		_evacuees -= 1.0
		rays -= 1
		var kerb: Array = sim.kerb_near(from[(rays + Engine.get_process_frames()) % from.size()])
		if not kerb.is_empty():
			var wall: float = _wall(kerb[1], kerb[2])
			if wall < INF:
				sim.come_out(kerb[0], kerb[1], kerb[2], wall)


## m from `p` towards `way` to the next house; INF when there is none within
## reach.
func _wall(p: Vector2, way: Vector2) -> float:
	var a: Vector3 = to_global(Vector3(p.x, 1.2, p.y))
	var q := PhysicsRayQueryParameters3D.create(a, a + Vector3(way.x, 0.0, way.y) * sim.cfg.hide_reach, Layers.BUILDINGS | Layers.LOW_BUILDINGS)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	return a.distance_to(hit["position"]) if not hit.is_empty() else INF


## Finds out about the streets ahead when the player gets far from the
## middle of those known.
func _streets() -> void:
	if _net_task >= 0:
		if WorkerThreadPool.is_task_completed(_net_task):
			WorkerThreadPool.wait_for_task_completion(_net_task)
			_net_task = -1
			sim.use(_net)
	elif sim.centre.distance_to(sim.net.centre) > NET_STALE:
		var at: Vector2 = sim.centre
		_net_task = WorkerThreadPool.add_task(func() -> void: _net = AmbientSim.Net.new(_plan, at, NET_HALF, NARROWEST), false, "ambient streets")


## What is heard and seen of the last step near by.
func _tell() -> void:
	hurt.append_array(sim.maimed)
	for c: Vector3 in sim.crashes:
		if Vector2(c.x, c.y).distance_to(sim.centre) < HEARD:
			get_tree().create_timer(AHEAD, false).timeout.connect(_crash.bind(_global(Vector2(c.x, c.y), 0.8), c.z))
	if not sim.jams.is_empty() and sim.jams[0].distance_to(sim.centre) < HEARD:
		AudioManager.play_3d(&"car_horn", _global(sim.jams[0], 1.0))
	for k: int in mini(sim.new_dead.size(), 6):
		var r: PackedFloat32Array = sim.new_dead[k]
		var p := Vector2(r[3], r[11])
		if p.distance_to(sim.centre) < HEARD:
			AudioManager.play_3d(&"body_hit", _global(p, 1.0))
			if r[8] > 0.0:  # what is left of the crushed
				VfxManager.spray(&"chunk_shower", _global(p, 0.5), Vector3.UP, 0.12)
	if fleeing_near > 0:
		AudioManager.loop(&"crowd_panic", clampf(fleeing_near / 120.0, 0.0, 1.0))


func _crash(at: Vector3, hard: float) -> void:
	AudioManager.play_3d(&"car_crash", at, hard)
	VfxManager.spawn(&"car_crash", at, Vector3.UP, clampf(hard / 14.0, 0.6, 1.5))
	VfxManager.spawn(&"glass_shards", at, Vector3.UP, 0.4)


func _global(p: Vector2, y: float) -> Vector3:
	return to_global(Vector3(p.x, y, p.y))


## Wrecked or abandoned cars and people killed so far.
func casualties() -> Vector2i:
	finish()
	return Vector2i(sim.wreck_at.size(), sim.killed)


# --- the models -----------------------------------------------------------------------------

## All the props' models of car in one mesh, for near by and for far off: a
## vertex looks its place up in the texture `cars` by its number, three rows of
## it a model (place and layer of `skins`; normal and whether it takes the
## paint; UV), so one draw call shows them all.
static func _car_meshes(cfg: AmbientConfig) -> Array[ArrayMesh]:
	var skins: Array[Image] = []
	var layers: Dictionary[Material, int] = {}
	var mats: Array[ShaderMaterial] = []
	var out: Array[ArrayMesh] = []
	for most: int in CAR_TRIANGLES:
		var rows: Array[PackedColorArray] = []
		var wide: int = 0
		for model: int in Prop.CAR_VARIANTS:
			var car: ArrayMesh = _coarse(Prop._mesh(PropStats.Kind.CAR, model), most)
			var at := PackedColorArray()
			var normal := PackedColorArray()
			var uv := PackedColorArray()
			for s: int in car.get_surface_count():
				var src := car.surface_get_material(s) as BaseMaterial3D
				if not layers.has(src):
					layers[src] = skins.size()
					skins.append(_skin(src.albedo_texture))
				var painted: float = float(model in PAINTED and not src.resource_name.contains("wheel"))
				var a: Array = car.surface_get_arrays(s)
				for k: int in a[Mesh.ARRAY_INDEX] as PackedInt32Array:
					var p: Vector3 = a[Mesh.ARRAY_VERTEX][k]
					var n: Vector3 = a[Mesh.ARRAY_NORMAL][k]
					at.append(Color(p.x, p.y, p.z, layers[src]))
					normal.append(Color(n.x, n.y, n.z, painted))
					uv.append(Color(a[Mesh.ARRAY_TEX_UV][k].x, a[Mesh.ARRAY_TEX_UV][k].y, 0.0))
			rows.append_array([at, normal, uv])
			wide = maxi(wide, at.size())
		var img := Image.create_empty(wide, rows.size(), false, Image.FORMAT_RGBAF)
		for r: int in rows.size():
			for k: int in rows[r].size():
				img.set_pixel(k, r, rows[r][k])
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/ambient_car.gdshader") as Shader
		mat.set_shader_parameter(&"cars", ImageTexture.create_from_image(img))
		mat.set_shader_parameter(&"paints", cfg.car_colors)
		mat.set_shader_parameter(&"gore", VfxManager.gore_scale())
		mat.set_shader_parameter(&"crack_tex", load(CRACKS))
		mat.set_shader_parameter(&"blood", FluidProfile.get_profile(&"blood").venous)
		mats.append(mat)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		for kind: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
			var none := PackedVector3Array()
			none.resize(wide)
			arrays[kind] = none
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mat)
		out.append(mesh)
	var sheet := Texture2DArray.new()
	sheet.create_from_images(skins)
	for mat: ShaderMaterial in mats:
		mat.set_shader_parameter(&"skins", sheet)
	return out


## `cars` with the lamps' light as a second surface (car_lights.gdshader).
static func _with_lights(cars: ArrayMesh) -> ArrayMesh:
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	for which: int in 5:
		for c: Vector2 in [Vector2(-1.0, -1.0), Vector2(1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, -1.0), Vector2(-1.0, 1.0), Vector2(1.0, 1.0)]:
			verts.append(Vector3(c.x, c.y, which))
	a[Mesh.ARRAY_VERTEX] = verts
	var out := cars.duplicate() as ArrayMesh
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/car_lights.gdshader") as Shader
	var widths := PackedFloat32Array()
	for model: int in Prop.CAR_VARIANTS:
		widths.append(Prop._mesh(PropStats.Kind.CAR, model).get_aabb().size.x * 0.36)
	mat.set_shader_parameter(&"widths", widths)
	out.surface_set_material(1, mat)
	return out


static func _skin(tex: Texture2D) -> Image:
	var img: Image = tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGB8)
	img.resize(SKIN_SIZE, SKIN_SIZE)
	img.generate_mipmaps()
	return img


## The civilian's first pose (`far`: "far_" for the coarse one), its material
## the crowd shader with every pose baked into a texture (a column per vertex:
## UV2.x is its index + 0.5).
static func _people_mesh(cfg: AmbientConfig, far: String) -> ArrayMesh:
	var st: SceneState = (load(CIVILIAN) as PackedScene).get_state()
	var meshes: Dictionary = {}
	for i: int in st.get_node_count():
		for p: int in st.get_node_property_count(i):
			if st.get_node_property_name(i, p) == &"mesh":
				meshes[String(st.get_node_name(i))] = st.get_node_property_value(i, p)
	var base: ArrayMesh = meshes[far + POSES[0]]
	var verts: int = 0
	for v: Vector2 in base.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array:
		verts = maxi(verts, floori(v.x) + 1)
	# Beside the vertices, for what a blast tears off: where each of the ten parts of the body joins on, and its middle.
	var img := Image.create_empty(verts + 20, POSES.size(), false, Image.FORMAT_RGBF)
	for r: int in POSES.size():
		var a: Array = (meshes[far + POSES[r]] as Mesh).surface_get_arrays(0)
		var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		for k: int in pos.size():
			var p: Vector3 = pos[k]
			img.set_pixel(floori(uv2[k].x), r, Color(p.x, p.y, p.z))
		var sums := PackedVector3Array()
		var counts := PackedInt32Array()
		sums.resize(20)
		counts.resize(20)
		var tris: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for t: int in range(0, tris.size(), 3):
			var low: int = 9
			var high: int = 0
			for k: int in 3:
				var part: int = floori(1.0 - uv2[tris[t + k]].y)
				low = mini(low, part)
				high = maxi(high, part)
				for whole: int in [part, part & ~1] if part > 1 and part % 2 == 1 else [part]:  # an arm's middle is its hand's too
					sums[10 + whole] += pos[tris[t + k]]
					counts[10 + whole] += 1
			if high > low:
				sums[high] += pos[tris[t]] + pos[tris[t + 1]] + pos[tris[t + 2]]
				counts[high] += 3
		for k: int in 20:
			var p: Vector3 = sums[k] / maxi(counts[k], 1) if counts[k] > 0 else sums[10 + k % 10] / maxi(counts[10 + k % 10], 1)
			img.set_pixel(verts + k, r, Color(p.x, p.y, p.z))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/crowd.gdshader") as Shader
	mat.set_shader_parameter(&"poses", ImageTexture.create_from_image(img))
	mat.set_shader_parameter(&"walk_rate", cfg.walk_rate)
	mat.set_shader_parameter(&"run_rate", cfg.run_rate)
	mat.set_shader_parameter(&"styles", styles())
	mat.set_shader_parameter(&"gore", VfxManager.gore_scale())
	mat.set_shader_parameter(&"blood", FluidProfile.get_profile(&"blood").venous)
	var mesh := base.duplicate() as ArrayMesh
	mesh.surface_set_material(0, mat)
	return mesh


## A row per look: the colours of skin, shoes, hair, top and trousers.
static func styles() -> ImageTexture:
	if _styles:
		return _styles
	var cfg := load("res://data/city/ambient.tres") as AmbientConfig
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var img := Image.create_empty(5, AmbientSim.STYLES, false, Image.FORMAT_RGB8)
	for y: int in AmbientSim.STYLES:
		var parts: Array[PackedColorArray] = [cfg.skin_tones, PackedColorArray([Color(0.09, 0.08, 0.08)]), cfg.hair_colors, cfg.tops, cfg.trousers]
		for x: int in parts.size():
			img.set_pixel(x, y, parts[x][rng.randi() % parts[x].size()])
	_styles = ImageTexture.create_from_image(img)
	return _styles


## `mesh` in about `triangles` triangles at most: every surface's first level
## of detail with no more than its share.
static func _coarse(mesh: ArrayMesh, triangles: int) -> ArrayMesh:
	var all: int = 0
	for s: int in mesh.get_surface_count():
		all += mesh.surface_get_array_index_len(s)
	var out := ArrayMesh.new()
	for s: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var most: float = triangles * 3.0 * mesh.surface_get_array_index_len(s) / maxf(all, 1.0)
		if all > triangles * 3:
			var im := ImporterMesh.new()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
			im.generate_lods(60.0, 25.0, [])
			for l: int in im.get_surface_lod_count(0):
				arrays[Mesh.ARRAY_INDEX] = im.get_surface_lod_indices(0, l)
				if (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() <= most:
					break
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, mesh.surface_get_material(s))
	return out
