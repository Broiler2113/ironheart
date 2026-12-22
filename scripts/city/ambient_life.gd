class_name AmbientLife
extends Node3D
## Spec v2.3 4.4: the fight core's traffic and crowds (AmbientSim) drawn as
## two MultiMeshes the GPU moves between crossings (`ambient_motion`): the
## cars in their paint, the people in the crowd shader, which animates their
## walk, run and fall from poses baked off the civilian model. An instance is
## rewritten only when its agent's leg changes. Feet, blasts and landing
## sections crush them like the dressing; wrecks and the fallen stay. The
## share shown scales with the quality tier and `density` (the governor's
## AMBIENT knob, set by the arena); wrecks and the fallen always show.

const CIVILIAN: String = "res://assets/models/ambient/civilian.glb"
const POSES: PackedStringArray = ["walk_0", "walk_1", "walk_2", "walk_3", "run_0", "run_1", "run_2", "run_3", "down"]
const SKINS: int = 3
const WAKE_EVERY: int = 6  ## each agent is checked every this many frames
const MAX_STEP: float = 0.1  ## a long frame (loading, a hitch) slows the traffic, not teleports it past its wake
const PLATE: String = "res://assets/textures/materials/metal_plate_02_%s.jpg"

var sim := AmbientSim.new()
var density: float = 1.0  ## the governor's share of `tier` (0 to 1)
var tier: float = 1.0  ## QualityPreset.ambient_life
var cars_mm: MultiMesh = null
var people_mm: MultiMesh = null

var _share: float = -1.0  ## the share last drawn
var _frame: int = 0


func setup(blocks: Array[Rect2], street: float, cfg: AmbientConfig, p_seed: int, p_tier: float) -> void:
	tier = p_tier
	sim.setup(blocks, street, cfg, p_seed, cfg.cars, cfg.people)
	cars_mm = _multimesh(_car_mesh(), cfg.cars, true)
	people_mm = _multimesh(_people_mesh(cfg), cfg.people, false)
	for i: int in cfg.cars:
		cars_mm.set_instance_color(i, cfg.car_colors[int(sim.look[i])] if not cfg.car_colors.is_empty() else Color.GRAY)
	_redraw_all()


func _ready() -> void:
	Events.explosion.connect(func(pos: Vector3, radius: float, _damage: float) -> void: crush(pos, radius))
	Events.mech_footstep.connect(func(pos: Vector3, _side: int) -> void: crush(pos, 3.0))
	Events.monster_footstep.connect(func(pos: Vector3, strength: float) -> void: crush(pos, 5.0 + 6.0 * strength))
	Events.monster_landed.connect(func(pos: Vector3) -> void: crush(pos, 30.0))


func _process(delta: float) -> void:
	var probe_t0: int = PerfProbe.start()
	_probed_process(delta)
	PerfProbe.stop(&"ambient_life.process", probe_t0)


func _probed_process(delta: float) -> void:
	if sim.count() == 0:
		return
	var m: Node3D = GameState.monster
	var has: bool = is_instance_valid(m)
	var threat: Vector3 = to_local(m.global_position) if has else Vector3.ZERO
	_frame += 1
	for i: int in sim.step(minf(delta, MAX_STEP), threat, has, _frame % WAKE_EVERY, WAKE_EVERY):
		_draw_agent(i)
	RenderingServer.global_shader_parameter_set(&"ambient_now", sim.clock)
	if not is_equal_approx(_share, tier * density):
		_redraw_all()


## Wrecks and knocks down what is within `radius` of `at` (global).
func crush(at: Vector3, radius: float) -> int:
	var hit: PackedInt32Array = sim.crush(to_local(at), radius)
	for i: int in hit:
		_draw_agent(i)
	return hit.size()


## Wrecked cars and fallen people.
func casualties() -> Vector2i:
	var n := Vector2i.ZERO
	for i: int in sim.count():
		if sim.state[i] == AmbientSim.State.DOWN:
			if i < sim.cars:
				n.x += 1
			else:
				n.y += 1
	return n


func _redraw_all() -> void:
	_share = tier * density
	for i: int in sim.count():
		_draw_agent(i)


## Drawn: wrecks, the fallen and the abandoned always; the others up to the
## share.
func shown(i: int) -> bool:
	var s: int = sim.state[i]
	var person: bool = i >= sim.cars
	var k: int = i - sim.cars if person else i
	return s == AmbientSim.State.DOWN or s == AmbientSim.State.STOPPED \
			or (s != AmbientSim.State.GONE and k < roundi((sim.count() - sim.cars if person else sim.cars) * _share))


func _draw_agent(i: int) -> void:
	var s: int = sim.state[i]
	var person: bool = i >= sim.cars
	var k: int = i - sim.cars if person else i
	var mm: MultiMesh = people_mm if person else cars_mm
	if not shown(i):
		mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		return
	var h: Vector3 = sim.heading(i)
	var v: Vector3 = h * sim.speed[i]
	var xf := Transform3D(Basis(Vector3.UP, atan2(h.x, h.z) if person else atan2(-h.x, -h.z)), sim.anchor(i))
	var pack: float = 0.0  # people: cycle x 10 + palette + phase x 0.9 (crowd.gdshader)
	var down: bool = s == AmbientSim.State.DOWN
	if person:
		pack = (20.0 if down else (10.0 if s == AmbientSim.State.FLEEING else 0.0)) + float(k % SKINS) + (0.0 if down else sim.look[i] * 0.9)
		if down:
			xf.basis = Basis(Vector3.UP, sim.look[i])
	elif down:
		xf.basis = xf.basis.scaled(Vector3(1.08, 0.4, 1.04))  # a wreck
	mm.set_instance_transform(k, xf)
	mm.set_instance_custom_data(k, Color(v.x, v.z, sim.since[i], pack))


func _multimesh(mesh: Mesh, n: int, colors: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = n
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if colors else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lo := Vector2(sim.xs[0], sim.zs[0])
	var hi := Vector2(sim.xs[sim.xs.size() - 1], sim.zs[sim.zs.size() - 1])
	mmi.custom_aabb = AABB(Vector3(lo.x - 20.0, -5.0, lo.y - 20.0), Vector3(hi.x - lo.x + 40.0, 15.0, hi.y - lo.y + 40.0))  # they move off their anchors
	add_child(mmi)
	return mm


## The props' car model, both surfaces in the moving car shader.
static func _car_mesh() -> ArrayMesh:
	var am := Prop._mesh(PropStats.Kind.CAR).duplicate() as ArrayMesh
	var shader: Shader = load("res://shaders/ambient_car.gdshader")
	for surf: int in am.get_surface_count():
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter(&"albedo_tex", load(PLATE % "albedo"))
		mat.set_shader_parameter(&"orm_tex", load(PLATE % "orm"))
		if surf > 0:  # glass, tyres and trim
			mat.set_shader_parameter(&"painted", false)
			mat.set_shader_parameter(&"tint", Color(0.22, 0.24, 0.26))
			mat.set_shader_parameter(&"roughness", 0.55)
			mat.set_shader_parameter(&"metallic", 0.55)
		am.surface_set_material(surf, mat)
	return am


## The civilian's first pose, its material the crowd shader with every pose
## baked into a texture (a column per vertex: UV2.x is its index + 0.5).
static func _people_mesh(cfg: AmbientConfig) -> Mesh:
	var st: SceneState = (load(CIVILIAN) as PackedScene).get_state()
	var meshes: Dictionary = {}
	for i: int in st.get_node_count():
		for p: int in st.get_node_property_count(i):
			if st.get_node_property_name(i, p) == &"mesh":
				meshes[String(st.get_node_name(i))] = st.get_node_property_value(i, p)
	var base: Mesh = meshes[POSES[0]]
	var verts: int = 0
	for v: Vector2 in base.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array:
		verts = maxi(verts, floori(v.x) + 1)
	var img := Image.create_empty(verts, POSES.size(), false, Image.FORMAT_RGBF)
	for r: int in POSES.size():
		var a: Array = (meshes[POSES[r]] as Mesh).surface_get_arrays(0)
		var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		for k: int in pos.size():
			var p: Vector3 = pos[k]
			img.set_pixel(floori(uv2[k].x), r, Color(p.x, p.y, p.z))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/crowd.gdshader") as Shader
	mat.set_shader_parameter(&"poses", ImageTexture.create_from_image(img))
	mat.set_shader_parameter(&"walk_rate", cfg.walk_rate)
	mat.set_shader_parameter(&"run_rate", cfg.run_rate)
	for s: int in SKINS:
		mat.set_shader_parameter(&"skin%d" % s, load("res://assets/models/ambient/civilian_skin_%d.png" % s))
	var mesh := base.duplicate() as Mesh
	mesh.surface_set_material(0, mat)
	return mesh
